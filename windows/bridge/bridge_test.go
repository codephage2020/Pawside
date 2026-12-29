package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func fixture(t *testing.T) (*server, client) {
	s := newServer()
	h := httptest.NewUnstartedServer(nil)
	token := random(32)
	h.Config.Handler = s.handler(token, h.Listener.Addr().String())
	h.Start()
	t.Cleanup(h.Close)
	s.parent(M{"type": "settings", "interactive": true, "codex": true})
	return s, client{h.URL + "/v1/", token}
}
func must(t *testing.T, c client, cmd string, m M) M {
	t.Helper()
	out, e := c.invoke(cmd, m)
	if e != nil {
		t.Fatal(cmd, e)
	}
	return out
}
func TestBoundary(t *testing.T) {
	_, c := fixture(t)
	bad := c
	bad.token = "wrong"
	if _, e := bad.invoke("state", nil); e == nil {
		t.Fatal("unauthenticated")
	}
	r, _ := http.NewRequest("GET", c.base+"state", nil)
	r.Header.Set("Origin", "https://example.org")
	r.Header.Set("Authorization", "Bearer "+c.token)
	resp, e := http.DefaultClient.Do(r)
	if e != nil {
		t.Fatal(e)
	}
	resp.Body.Close()
	if resp.StatusCode != 403 {
		t.Fatal(resp.StatusCode)
	}
	if _, e := c.invoke("act", M{"action": "hide"}); e == nil {
		t.Fatal("desktop controls default")
	}
	if _, e := c.invoke("ask", M{"prompt": "test", "actions": []any{"A", "A"}, "wait": false}); e == nil {
		t.Fatal("duplicate choices")
	}
}
func TestPrivateAnswer(t *testing.T) {
	s, c := fixture(t)
	q := must(t, c, "ask", M{"source": "Tool", "prompt": "private prompt", "allowInput": true, "wait": false})
	ticket := q.str("ticket")
	if len(ticket) != 64 || q.str("status") != "pending" {
		t.Fatal("receipt")
	}
	s.parent(M{"id": q["id"], "text": "private reply", "type": "reply"})
	state := encode(must(t, c, "state", nil))
	if strings.Contains(state+encode(s.history), "private") || strings.Contains(state, ticket) {
		t.Fatal("leaked private data")
	}
	if a := must(t, c, "result", M{"ticket": ticket}); a.str("text") != "private reply" || a.str("status") != "answered" {
		t.Fatal(a)
	}
	q = must(t, c, "ask", M{"prompt": "pick", "actions": []any{"one", "two"}, "wait": false})
	s.parent(M{"id": q["id"], "choice": "three"})
	if a := must(t, c, "result", q); a.str("status") != "pending" {
		t.Fatal("invalid option")
	}
	s.parent(M{"id": q["id"], "choice": "two"})
	if a := must(t, c, "result", q); a.str("actionId") != "two" {
		t.Fatal(a)
	}
	q = must(t, c, "ask", M{"prompt": "cancel", "wait": false})
	if a := must(t, c, "cancel", q); a.str("status") != "cancelled" {
		t.Fatal(a)
	}
}
func TestTaskIsolation(t *testing.T) {
	s, c := fixture(t)
	a := must(t, c, "task", M{"action": "start", "label": "A"})
	b := must(t, c, "task", M{"action": "start", "label": "B"})
	s.Lock()
	id := s.find(a.str("ticket")).display.str("id")
	s.Unlock()
	s.parent(M{"id": id, "type": "reply", "text": "private update"})
	if strings.Contains(encode(must(t, c, "state", nil)), "private") {
		t.Fatal("leak")
	}
	if out := must(t, c, "task", M{"action": "check", "ticket": b["ticket"]}); encode(out["updates"]) != "[]" {
		t.Fatal("cross-task")
	}
	out := must(t, c, "task", M{"action": "finish", "ticket": a["ticket"]})
	if !out.flag("active") || encode(out["updates"]) != "[\"private update\"]" {
		t.Fatal(out)
	}
	if must(t, c, "task", M{"action": "finish", "ticket": a["ticket"]}).flag("active") {
		t.Fatal("receipt not acknowledged")
	}
	s.parent(M{"type": "settings", "interactive": false})
	if _, e := c.invoke("task", M{"action": "check", "ticket": b["ticket"]}); e == nil {
		t.Fatal("permission revoked")
	}
}
func TestDesktopWatch(t *testing.T) {
	s, c := fixture(t)
	ticket := c.binding("thread", "0123456789abcdef")
	must(t, c, "task", M{"action": "start", "binding": ticket})
	done := make(chan M, 1)
	go func() { out, _ := c.call("POST", "codex/watch", M{"ticket": ticket}); done <- out }()
	s.Lock()
	id := s.find(ticket).display.str("id")
	s.Unlock()
	s.parent(M{"id": id, "text": "follow up"})
	select {
	case result := <-done:
		if encode(result["updates"]) != "[\"follow up\"]" {
			t.Fatal(result)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("watch stuck")
	}
	if out := must(t, c, "task", M{"action": "check", "ticket": ticket}); encode(out["updates"]) != "[]" {
		t.Fatal("duplicate")
	}
}
func TestMCP(t *testing.T) {
	_, c := fixture(t)
	dir := t.TempDir()
	t.Setenv("PAW_BRIDGE_DIR", dir)
	if e := os.WriteFile(filepath.Join(dir, "runtime.json"), []byte(encode(M{"httpUrl": strings.TrimSuffix(c.base, "/v1/"), "token": c.token})), 0600); e != nil {
		t.Fatal(e)
	}
	var req M
	json.Unmarshal([]byte("{\"method\":\"tools/call\",\"params\":{\"name\":\"paw_say\",\"arguments\":{\"text\":\"ok\"}}}"), &req)
	if out := rpc(req); out.flag("isError") {
		t.Fatal(out)
	}
	if !strings.Contains(encode(must(t, c, "state", nil)), "activeBubble") {
		t.Fatal("missing bubble")
	}
}

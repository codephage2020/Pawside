package main

import (
	"bufio"
	"crypto/subtle"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

var profile = "Pawside"

func directory() string {
	if p := os.Getenv("PAW_BRIDGE_DIR"); p != "" {
		return p
	}
	base, err := os.UserCacheDir()
	if err != nil {
		panic(err)
	}
	// Match the GUI's choice of data directory on upgrades.
	legacy := filepath.Join(base, strings.Replace(profile, "Pawside", "PawTrio", 1))
	if info, err := os.Stat(legacy); err == nil && info.IsDir() {
		return filepath.Join(legacy, "Bridge")
	}
	return filepath.Join(base, profile, "Bridge")
}
func (s *server) task(r *http.Request, op string, m M) (M, int) {
	if !s.codexEnabled() {
		return failure("desktop_disabled"), 403
	}
	if event := m.str("hookEvent"); event != "" {
		plugin := s.market.Installed["studio.codex"]
		for _, v := range plugin.manifest.Rules {
			if strings.EqualFold(v.Event, event) {
				if plugin.effective(v).Event == "" {
					return M{"active": false}, 200
				}
				if m.str("action") == "check" {
					m["label"] = v.Label
				}
				break
			}
		}
	}
	action := m.str("action")
	label := m.str("label")
	if len([]rune(label)) > 48 || len([]rune(m.str("source"))) > 48 {
		return failure("invalid_label"), 400
	}
	var target *steerTarget
	if op == "task" && action == "start" && (len(m.str("binding")) == 64 || len(m.str("hookBinding")) == 64) && m.str("threadId") != "" {
		s.Unlock()
		bound, err := bindTurn(r.Context(), m.str("threadId"), m.str("turnId"))
		s.Lock()
		if r.Context().Err() != nil || err == ended || !s.codexEnabled() {
			return failure("turn_unavailable"), 409
		}
		target = bound
	}
	// A hook binds the local thread, while MCP receives a fresh ticket for each turn.
	if hook := m.str("hookBinding"); len(hook) == 64 {
		for _, existing := range s.cards {
			if existing.kind == "task" && existing.key == hook && existing.result == nil {
				turn := strings.ToLower(m.str("turnId"))
				if target != nil {
					turn = target.turn
				}
				if action == "start" && turn != "" && existing.hookTurn == turn {
					if existing.target == nil && len(existing.updates) == 0 && !existing.sending {
						existing.target = target
					}
					return M{"active": true, "ticket": existing.ticket, "source": existing.display["source"], "updates": []string{}}, 200
				}
				if action != "start" && turn != "" && existing.hookTurn != "" && turn != existing.hookTurn {
					return M{"active": false}, 200
				}
				if action == "start" {
					existing.finish(M{"status": "cancelled"})
					continue
				}
				m["ticket"] = existing.ticket
			}
		}
	}
	if op == "task" && action == "start" {
		if s.count("task") >= 4 {
			return failure("busy"), 409
		}
		c := s.add("task", m.str("hookBinding"), M{"source": first(m.str("source"), "Codex"), "label": first(label, "准备中")}, 2700)
		c.target = target
		c.hookTurn = strings.ToLower(m.str("turnId"))
		if target != nil {
			c.hookTurn = target.turn
		}
		if key := m.str("binding"); len(key) == 64 {
			if prev := s.find(key); prev != nil {
				c.finish(M{})
				return failure("already_linked"), 409
			}
			c.ticket = key
			c.key = "desktop"
		}
		return M{"active": true, "ticket": c.ticket, "source": c.display["source"], "updates": []string{}}, 200
	}
	c := s.find(m.str("ticket"))
	if c == nil || c.kind != "task" || c.result != nil {
		return M{"active": false, "reason": "unavailable"}, 200
	}
	if m.str("hookEvent") == "SessionStart" {
		return M{"active": true}, 200
	}
	if op == "ack" {
		if c.delivery == "" || c.delivery != m.str("delivery") {
			return failure("invalid_delivery"), 409
		}
		c.updates = c.updates[c.count:]
		c.delivery = ""
		c.count = 0
		c.display["queued"] = len(c.updates)
		c.receipt = "助手已领取"
		s.event("task.collected")
		return M{"ok": true}, 200
	}
	if op == "watch" {
		if c.key != "desktop" || c.watching {
			return failure("unavailable"), 409
		}
		c.watching = true
		defer func() { c.watching = false }()
		timer := time.NewTimer(23 * time.Second)
		defer timer.Stop()
		for (len(c.updates) == 0 || c.delivery != "" && time.Since(c.sentAt) < 30*time.Second) && c.result == nil {
			changed := s.changed
			s.Unlock()
			select {
			case <-timer.C:
				s.Lock()
				return M{"active": c.result == nil, "updates": []string{}}, 200
			case <-r.Context().Done():
				s.Lock()
				return failure("closed"), 409
			case <-changed:
				s.Lock()
			}
		}
		if c.result != nil {
			return M{"active": false}, 200
		}
	} else {
		if action != "finish" && action != "check" && action != "cancel" {
			return failure("invalid_action"), 400
		}
		if action == "cancel" || action == "finish" && !c.sending && len(c.updates) == 0 {
			c.finish(M{})
			s.event("task.closed")
			return M{"active": false}, 200
		}
		if label != "" {
			c.display["label"] = label
		}
		if p := m.num("progress", -1); p >= 0 && p <= 1 {
			c.display["progress"] = p
		}
		c.expires = deadline(2700)
		if max := c.created.Add(8 * time.Hour); c.expires.After(max) {
			c.expires = max
		}
	}
	out := M{"active": true, "source": c.display["source"], "updates": []string{}}
	if m.flag("peek") {
		if len(m.str("hookBinding")) == 64 {
			out["ticket"] = c.ticket
		}
		out["pending"] = len(c.updates) > 0
		return out, 200
	}
	if len(c.updates) > 0 && (c.delivery == "" || time.Since(c.sentAt) >= 30*time.Second) {
		c.sentAt = time.Now()
		c.delivery = random(16)
		c.count = len(c.updates)
		out["delivery"] = c.delivery
		out["updates"] = c.updates
	}
	return out, 200
}
func (s *server) request(r *http.Request, m M) (M, int) {
	s.Lock()
	defer s.Unlock()
	s.purge()
	path := strings.TrimPrefix(r.URL.Path, "/v1/")
	switch r.Method {
	case "GET":
		switch path {
		case "health":
			return s.health(), 200
		case "state":
			return s.snapshot(false), 200
		case "plugins":
			return M{"plugins": s.external(), "codex": s.settings.flag("codex"), "input": s.settings.flag("input")}, 200
		}
	case "POST":
		switch path {
		case "say", "status", "ime", "dismiss":
			return s.activity(path, r.Method, m)
		case "plugins/emit":
			return s.emit(m)
		case "act":
			return s.act(m)
		case "codex/task", "codex/watch", "codex/ack":
			return s.task(r, strings.TrimPrefix(path, "codex/"), m)
		case "listen", "ask":
			c, code := s.submit(path, m)
			if c == nil {
				return failure("unavailable"), code
			}
			if path == "ask" && m["wait"] == false {
				state := "pending"
				if s.count("ask") > 1 {
					state = "queued"
				}
				return M{"ticket": c.ticket, "id": c.display["id"], "status": state, "request": c.display}, 202
			}
			s.Unlock()
			select {
			case <-r.Context().Done():
			case <-c.done:
			case <-time.After(time.Until(c.expires)):
			}
			s.Lock()
			if c.result == nil {
				status := "timeout"
				if r.Context().Err() != nil {
					status = "cancelled"
				}
				c.finish(M{"status": status})
				s.event(path + ".closed")
			}
			return c.result, 200
		}
	case "DELETE":
		if path == "status" || path == "say" {
			return s.activity(path, r.Method, M{"id": r.URL.Query().Get("id"), "source": r.URL.Query().Get("source")})
		}
	}
	if (r.Method == "DELETE" || r.Method == "GET") && strings.HasPrefix(path, "ask/") {
		if c := s.find(strings.TrimPrefix(path, "ask/")); c != nil && c.kind == "ask" {
			if r.Method == "DELETE" {
				c.finish(M{"status": "cancelled"})
				s.event("ask.cancelled")
			}
			if c.result != nil {
				return c.result, 200
			}
			return M{"id": c.display["id"], "status": "pending", "request": c.display}, 202
		}
	}
	return failure("not_found"), 404
}
func (s *server) events(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "text/event-stream")
	since := 0
	fmt.Sscan(first(r.URL.Query().Get("since"), r.Header.Get("Last-Event-ID")), &since)
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	for {
		s.Lock()
		changes := s.changed
		events := append([]M{}, s.history...)
		s.Unlock()
		for _, ev := range events {
			if id := ev["sequence"].(int); id > since {
				fmt.Fprintf(w, "id: %d\ndata: %s\n\n", id, encode(ev))
				since = id
			}
		}
		w.(http.Flusher).Flush()
		select {
		case <-r.Context().Done():
			return
		case <-changes:
		case <-ticker.C:
			fmt.Fprint(w, ": ping\n\n")
		}
	}
}
func (s *server) handler(token, addr string) http.Handler {
	slots := make(chan struct{}, 40)
	streams := make(chan struct{}, 8)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case slots <- struct{}{}:
			defer func() { <-slots }()
		default:
			w.WriteHeader(429)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		if r.Host != addr || !strings.HasPrefix(r.URL.Path, "/v1/") || r.Header.Get("Origin") != "" || r.Header.Get("Referer") != "" || r.Header.Get("Sec-Fetch-Site") != "" || len(r.TransferEncoding) > 0 {
			w.WriteHeader(403)
			return
		}
		for _, v := range r.Header {
			if len(v) > 1 {
				w.WriteHeader(400)
				return
			}
		}
		if r.Method != "GET" || r.URL.Path != "/v1/health" {
			if subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), []byte("Bearer "+token)) != 1 && subtle.ConstantTimeCompare([]byte(r.Header.Get("X-Paw-Token")), []byte(token)) != 1 {
				w.WriteHeader(401)
				return
			}
		}
		if r.Method == "GET" && r.URL.Path == "/v1/events" {
			select {
			case streams <- struct{}{}:
				defer func() { <-streams }()
			default:
				w.WriteHeader(429)
				return
			}
			s.events(w, r)
			return
		}
		m := M{}
		if r.Method == "POST" {
			b, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 256<<10))
			if err != nil || json.Unmarshal(b, &m) != nil || m == nil {
				w.WriteHeader(400)
				return
			}
		}
		result, code := s.request(r, m)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(code)
		json.NewEncoder(w).Encode(result)
	})
}
func serve() error {
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return err
	}
	defer listener.Close()
	addr := listener.Addr().String()
	token := random(32)
	s := newServer()
	s.market.load()
	h := &http.Server{Handler: s.handler(token, addr), ReadTimeout: 5 * time.Second, ReadHeaderTimeout: 3 * time.Second, MaxHeaderBytes: 16384}
	h.SetKeepAlivesEnabled(false)
	go h.Serve(listener)
	defer h.Close()
	dir := directory()
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	path := filepath.Join(dir, "runtime.json")
	exe, _ := os.Executable()
	data := encode(M{"pid": os.Getpid(), "token": token, "httpUrl": "http://" + addr, "protocolVersion": 1, "cliPath": exe, "startedAt": time.Now().UTC()})
	tmp := path + "." + random(8)
	defer os.Remove(tmp)
	if err = os.WriteFile(tmp, []byte(data), 0600); err != nil {
		return err
	}
	if err = os.Rename(tmp, path); err != nil {
		return err
	}
	defer func() {
		if b, _ := os.ReadFile(path); string(b) == data {
			os.Remove(path)
		}
	}()
	return s.serveParent()
}
func (s *server) serveParent() error {
	scanner := bufio.NewScanner(os.Stdin)
	for scanner.Scan() {
		var cmd M
		if json.Unmarshal(scanner.Bytes(), &cmd) != nil {
			continue
		}
		if cmd.str("type") != "poll" {
			s.parent(cmd)
			continue
		}
		s.Lock()
		snapshot := s.snapshot(true)
		cards := []M{}
		for _, d := range snapshot["bridgeCards"].([]M) {
			if d.str("kind") != "draft" {
				cards = append(cards, d)
			}
		}
		action := "0 -1 0"
		if len(s.actions) > 0 {
			action = s.actions[0]
			s.actions = s.actions[1:]
		}
		bubble := ""
		if time.Now().Before(s.market.badgeUntil) {
			bubble = s.market.badge
		}
		if len(cards) > 0 && (bubble == "" || s.count("ask") > 0) {
			d := cards[int(time.Since(s.started).Seconds()/3.2)%len(cards)]
			for _, c := range cards {
				if c.str("kind") == "ask" {
					d = c
					break
				}
			}
			bubble = first(d.str("prompt"), d.str("label"), "等你留言")
			bubble = strings.Join(strings.Fields(d.str("source")+" · "+bubble), " ")
			if text := []rune(bubble); len(text) > 28 {
				bubble = string(text[:27]) + "…"
			}
		}
		line := action + fmt.Sprintf(" %d", s.localFlags()) + "\t" + bubble + "\t" + encode(snapshot)
		s.Unlock()
		if _, err := fmt.Println(line); err != nil {
			return err
		}
	}
	return scanner.Err()
}

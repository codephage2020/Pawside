package main

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

type peer struct {
	pid     uint32
	started int64
}
type steerTarget struct {
	path, thread, turn string
	file               os.FileInfo
	owner              peer
}

var uuidPattern = regexp.MustCompile("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")
var ended = errors.New("active turn changed")
var unavailable = errors.New("direct delivery unavailable")

func messageID() string {
	var b [16]byte
	rand.Read(b[:])
	b[6] = b[6]&15 | 64
	b[8] = b[8]&63 | 128
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[:4], b[4:6], b[6:8], b[8:10], b[10:])
}

func callSocket(ws *websocket.Conn, method string, params M) (M, error) {
	id := messageID()
	if err := ws.WriteJSON(M{"method": method, "params": params, "id": id}); err != nil {
		return nil, err
	}
	for {
		var reply M
		if err := ws.ReadJSON(&reply); err != nil {
			return nil, err
		}
		if reply.str("id") != id || reply["method"] != nil {
			continue
		}
		result, ok := reply["result"].(map[string]any)
		if reply["error"] != nil || !ok || result == nil {
			return nil, unavailable
		}
		return result, nil
	}
}

func socketFile(path string) (os.FileInfo, error) {
	if runtime.GOOS == "windows" {
		return os.Lstat(path)
	}
	// On Unix Codex publishes an alias to its private socket.
	return os.Stat(path)
}

// The only transport is the user's local Codex control socket. No TCP or proxy fallback.
func (t *steerTarget) connect(ctx context.Context) (*websocket.Conn, error) {
	info, err := socketFile(t.path)
	if err != nil || info.Mode()&os.ModeSocket == 0 {
		return nil, unavailable
	}
	if t.file != nil && !os.SameFile(t.file, info) {
		return nil, ended
	}
	var owner peer
	d := websocket.Dialer{NetDialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
		var dial net.Dialer
		c, err := dial.DialContext(ctx, "unix", t.path)
		if err != nil {
			return nil, err
		}
		owner, err = verifyPeer(c.(*net.UnixConn))
		after, e := socketFile(t.path)
		if err != nil || e != nil || !os.SameFile(info, after) || t.file != nil && owner != t.owner {
			c.Close()
			return nil, ended
		}
		return c, nil
	}}
	ws, _, err := d.DialContext(ctx, "ws://localhost/", nil)
	if err != nil {
		return nil, err
	}
	until, _ := ctx.Deadline()
	ws.SetReadDeadline(until)
	ws.SetWriteDeadline(until)
	ws.SetReadLimit(1 << 20)
	if t.file == nil {
		t.owner, t.file = owner, info
	}
	return ws, nil
}

func (t *steerTarget) active(ws *websocket.Conn, bound bool) (string, error) {
	_, err := callSocket(ws, "initialize", M{"clientInfo": M{"name": "PawTrio", "version": "1.0"}, "capabilities": M{"experimentalApi": false}})
	if err != nil || ws.WriteJSON(M{"method": "initialized"}) != nil {
		return "", unavailable
	}
	loaded, err := callSocket(ws, "thread/loaded/list", M{})
	ids, ok := loaded["data"].([]any)
	if err != nil || !ok {
		return "", unavailable
	}
	if !slices.ContainsFunc(ids, func(id any) bool { v, _ := id.(string); return strings.EqualFold(v, t.thread) }) {
		if bound {
			return "", ended
		}
		return "", unavailable
	}
	result, err := callSocket(ws, "thread/turns/list", M{"threadId": t.thread, "limit": 1, "sortDirection": "desc", "itemsView": "notLoaded"})
	turns, ok := result["data"].([]any)
	if err != nil || !ok {
		return "", unavailable
	}
	if len(turns) != 1 {
		return "", ended
	}
	row, _ := turns[0].(map[string]any)
	turn := M(row)
	items, ok := row["items"].([]any)
	id := strings.ToLower(turn.str("id"))
	if !ok || len(items) != 0 || turn.str("itemsView") != "notLoaded" || !uuidPattern.MatchString(id) {
		return "", unavailable
	}
	if turn.str("status") != "inProgress" || t.turn != "" && t.turn != id {
		return "", ended
	}
	return id, nil
}

func bindTurn(ctx context.Context, thread, expected string) (*steerTarget, error) {
	home := os.Getenv("CODEX_HOME")
	if home == "" {
		dir, err := os.UserHomeDir()
		if err != nil {
			return nil, err
		}
		home = filepath.Join(dir, ".codex")
	}
	t := &steerTarget{thread: strings.ToLower(thread), turn: strings.ToLower(expected), path: filepath.Join(home, "app-server-control", "app-server-control.sock")}
	if !filepath.IsAbs(home) || !uuidPattern.MatchString(t.thread) {
		return nil, unavailable
	}
	ctx, cancel := context.WithTimeout(ctx, 1200*time.Millisecond)
	defer cancel()
	ws, err := t.connect(ctx)
	if err != nil {
		return nil, err
	}
	defer ws.Close()
	t.turn, err = t.active(ws, false)
	if err != nil {
		return nil, err
	}
	return t, nil
}

func (s *server) deliver(c *card, text string) {
	t := c.target
	ctx, cancel := context.WithTimeout(context.Background(), 1200*time.Millisecond)
	defer cancel()
	ws, err := t.connect(ctx)
	if err == nil {
		defer ws.Close()
		_, err = t.active(ws, true)
	}
	s.Lock()
	defer s.Unlock()
	defer func() { c.sending = false; s.event("task.delivery") }()
	if !s.codexEnabled() {
		return
	}
	if c.result != nil || time.Now().After(c.expires) || errors.Is(err, ended) {
		s.keepDraft(c, text, "会话或轮次已变化，未发送")
		return
	}
	if err != nil {
		c.target = nil
		c.queue(text)
		return
	}
	// Once a write starts, any failure is ambiguous. Never enqueue or retry it.
	s.Unlock()
	result, e := callSocket(ws, "turn/steer", M{"threadId": t.thread, "expectedTurnId": t.turn, "clientUserMessageId": messageID(), "input": []M{{"type": "text", "text": text, "text_elements": []string{}}}})
	s.Lock()
	if !s.codexEnabled() {
		return
	}
	if e != nil || !strings.EqualFold(result.str("turnId"), t.turn) {
		s.keepDraft(c, text, "未收到有效回执，请先在 Codex 核对")
		return
	}
	c.receipt = "已直投当前轮次"
}

func (c *card) queue(text string) {
	c.updates = append(c.updates, text)
	c.display["queued"] = len(c.updates)
	c.receipt = "等待助手领取"
}

func (s *server) keepDraft(c *card, text, reason string) {
	d := s.add("draft", "", M{"source": "Codex · " + c.display.str("id")[16:], "label": reason, "draft": text}, 300)
	d.key = c.ticket
	c.receipt = reason
}

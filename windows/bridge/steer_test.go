package main

import (
	"net"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestTurnDelivery(t *testing.T) {
	for _, mode := range []string{"confirmed", "stale", "lost", "wrong", "offline", "revoked"} {
		t.Run(mode, func(t *testing.T) {
			base := ""
			if runtime.GOOS != "windows" {
				base = "/tmp"
			}
			root, err := os.MkdirTemp(base, "pt")
			if err != nil {
				t.Fatal(err)
			}
			defer os.RemoveAll(root)
			t.Setenv("CODEX_HOME", root)
			dir := filepath.Join(root, "app-server-control")
			if err = os.Mkdir(dir, 0700); err != nil {
				t.Fatal(err)
			}
			path := filepath.Join(dir, "app-server-control.sock")
			listener, err := net.Listen("unix", path)
			if err != nil {
				if runtime.GOOS == "windows" && os.Getenv("GITHUB_ACTIONS") != "true" {
					t.Skip("AF_UNIX unavailable", err)
				}
				t.Fatal(err)
			}
			thread, turn := messageID(), messageID()
			var changed atomic.Bool
			var writes atomic.Int32
			h := http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				up := websocket.Upgrader{}
				ws, e := up.Upgrade(w, r, nil)
				if e != nil {
					return
				}
				defer ws.Close()
				for {
					var req M
					if ws.ReadJSON(&req) != nil {
						return
					}
					params, _ := req["params"].(map[string]any)
					result := M{}
					switch req.str("method") {
					case "initialize":
					case "initialized":
						continue
					case "thread/loaded/list":
						result["data"] = []string{thread}
					case "thread/turns/list":
						if params["threadId"] != thread || params["itemsView"] != "notLoaded" || params["limit"] != float64(1) {
							t.Error("unexpected history request")
						}
						active := turn
						if changed.Load() {
							active = messageID()
						}
						result["data"] = []M{{"itemsView": "notLoaded", "items": []any{}, "id": active, "status": "inProgress"}}
					case "turn/steer":
						writes.Add(1)
						if params["expectedTurnId"] != turn || params["threadId"] != thread || !uuidPattern.MatchString(M(params).str("clientUserMessageId")) || encode(params["input"]) != encode([]M{{"type": "text", "text": "private update", "text_elements": []string{}}}) {
							t.Error("incorrect steering request")
						}
						if mode == "lost" {
							return
						}
						result["turnId"] = turn
						if mode == "wrong" {
							result["turnId"] = messageID()
						}
					default:
						t.Error("unexpected RPC")
						return
					}
					ws.WriteJSON(M{"id": req["id"], "result": result})
				}
			})}
			go h.Serve(listener)
			defer h.Close()
			s, c := fixture(t)
			start := must(t, c, "task", M{"action": "start", "hookBinding": c.binding(thread, "hook"), "threadId": thread, "turnId": turn})
			s.Lock()
			card := s.find(start.str("ticket"))
			s.Unlock()
			if card == nil || card.target == nil {
				if runtime.GOOS == "windows" && os.Getenv("GITHUB_ACTIONS") != "true" {
					token, e := currentUserForTest()
					if e != nil || token == "" {
						t.Skip("elevated environment")
					}
				}
				t.Fatal("no bound turn")
			}
			if mode == "confirmed" {
				again := must(t, c, "task", M{"action": "start", "hookBinding": c.binding(thread, "hook"), "threadId": thread, "turnId": turn})
				if again["ticket"] != start["ticket"] {
					t.Fatal("steering replaced task")
				}
				stale := must(t, c, "task", M{"action": "cancel", "hookBinding": c.binding(thread, "hook"), "turnId": messageID()})
				if stale.flag("active") {
					t.Fatal("unexpected stale turn")
				}
			}
			if mode == "offline" {
				h.Close()
				listener.Close()
			}
			if mode == "stale" {
				changed.Store(true)
			}
			if mode == "revoked" {
				s.parent(M{"type": "settings", "codex": false})
			}
			s.parent(M{"type": "reply", "id": card.display["id"], "text": "private update"})
			until := time.Now().Add(3 * time.Second)
			for {
				s.Lock()
				busy := card.sending
				s.Unlock()
				if !busy {
					break
				}
				if time.Now().After(until) {
					t.Fatal("delivery timeout")
				}
				time.Sleep(time.Millisecond)
			}
			state := encode(must(t, c, "state", nil))
			s.Lock()
			defer s.Unlock()
			for _, secret := range []string{"private update", thread, turn, card.ticket} {
				if strings.Contains(state+encode(s.history), secret) {
					t.Error("leaked private intent")
				}
			}
			wantDraft := mode == "lost" || mode == "wrong" || mode == "stale"
			if wantDraft != strings.Contains(encode(s.snapshot(true)), "private update") {
				t.Error("draft mismatch")
			}
			if (mode == "offline") != (len(card.updates) == 1) {
				t.Error("queue mismatch")
			}
			if (mode == "confirmed") != (card.receipt == "已直投当前轮次") {
				t.Error("receipt mismatch")
			}
			want := int32(0)
			if mode == "confirmed" || mode == "wrong" || mode == "lost" {
				want = 1
			}
			if writes.Load() != want {
				t.Error("unexpected steer count", writes.Load())
			}
		})
	}
}

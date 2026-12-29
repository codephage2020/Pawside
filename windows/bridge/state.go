package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"maps"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

type M map[string]any

func (m M) str(k string) string { v, _ := m[k].(string); return strings.TrimSpace(v) }
func (m M) num(k string, d float64) float64 {
	if v, ok := m[k].(float64); ok {
		return v
	}
	return d
}
func (m M) flag(k string) bool { return m[k] == true }
func (m M) pick(keys ...string) M {
	out := M{}
	for _, k := range keys {
		if v, ok := m[k]; ok {
			out[k] = v
		}
	}
	return out
}
func encode(x any) string { data, _ := json.Marshal(x); return string(data) }
func random(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}
func valid(s string, n int) bool { return s != "" && utf8.RuneCountInString(s) <= n }
func first(a ...string) string {
	for _, s := range a {
		if s != "" {
			return s
		}
	}
	return ""
}
func failure(reason string) M { return M{"ok": false, "error": reason} }
func deadline(sec float64) time.Time {
	if sec == 0 {
		sec = 86400 * 30
	}
	return time.Now().Add(time.Duration(sec * 1e9))
}

type card struct {
	kind, key, ticket string
	display, result   M
	expires, created  time.Time
	done              chan struct{}
	updates           []string
	delivery          string
	boundTo           string
	sentAt            time.Time
	count             int
	watching, sending bool
	target            *steerTarget
	receipt           string
	hookTurn          string
	submitted         int
	plugin            string
}

func (c *card) finish(result M) {
	if c.result != nil {
		return
	}
	result["id"] = c.display["id"]
	result["respondedAt"] = time.Now().UTC()
	c.result = result
	c.expires = deadline(300)
	close(c.done)
}

type server struct {
	market      *market
	lastGesture time.Time
	sync.Mutex
	settings M
	cards    []*card
	actions  []string
	history  []M
	sequence int
	changed  chan struct{}
	started  time.Time
}

func newServer() *server {
	return &server{market: bundledMarket(), settings: M{}, changed: make(chan struct{}), started: time.Now()}
}
func (s *server) event(kind string) {
	s.sequence++
	s.history = append(s.history, M{"sequence": s.sequence, "type": kind, "at": time.Now().UTC()})
	if len(s.history) > 60 {
		s.history = s.history[1:]
	}
	close(s.changed)
	s.changed = make(chan struct{})
}
func (s *server) purge() {
	now := time.Now()
	keep := s.cards[:0]
	completed := 0
	for _, c := range s.cards {
		if c.boundTo != "" && c.result == nil {
			task := s.find(c.boundTo)
			if task == nil || task.result != nil {
				c.finish(M{"status": "cancelled"})
			}
		}
		if now.After(c.expires) {
			if c.result != nil {
				continue
			}
			c.finish(M{"status": "timeout"})
			s.event(c.kind + ".timeout")
		}
		if c.result != nil {
			if c.kind != "ask" {
				continue
			}
			completed++
		}
		keep = append(keep, c)
	}
	s.cards = keep
	if completed > 64 {
		for i, c := range keep {
			if c.result != nil {
				s.cards = append(keep[:i], keep[i+1:]...)
				break
			}
		}
	}
}
func (s *server) find(ticket string) *card {
	if len(ticket) != 64 {
		return nil
	}
	for _, c := range s.cards {
		if c.ticket == ticket {
			return c
		}
	}
	return nil
}
func (s *server) count(kind string) int {
	n := 0
	for _, c := range s.cards {
		if c.kind == kind && c.result == nil {
			n++
		}
	}
	return n
}
func (s *server) add(kind, key string, display M, sec float64) *card {
	display["kind"] = kind
	if display.str("id") == "" {
		display["id"] = random(10)
	}
	c := &card{kind: kind, key: key, display: display, ticket: random(32), expires: deadline(sec), created: time.Now(), done: make(chan struct{})}
	s.cards = append(s.cards, c)
	// Coalesce reactions from frequent tool-status updates.
	if !s.settings.flag("quiet") && time.Since(s.lastGesture) > 2*time.Second && len(s.actions) == 0 {
		gesture := ""
		switch kind {
		case "task", "ask", "listen":
			gesture = "7 -1 0"
		case "status":
			switch display.str("state") {
			case "success":
				gesture = "3 -1 0"
			case "waiting", "error":
				gesture = "7 -1 0"
			case "thinking":
				gesture = "1 -1 0"
			}
		}
		if gesture != "" {
			s.actions = append(s.actions, gesture)
			s.lastGesture = time.Now()
		}
	}
	s.event(kind + ".started")
	return c
}
func (s *server) health() M {
	return M{"app": "PawTrio", "ok": true, "protocolVersion": 1, "version": "1.0.0", "uptimeSec": int(time.Since(s.started).Seconds())}
}
func (s *server) snapshot(private bool) M {
	s.purge()
	out := s.health()
	for k, v := range s.settings {
		out[k] = v
	}
	statuses := []M{}
	receivers := []string{}
	cards := []M{}
	for _, c := range s.cards {
		if c.result != nil {
			continue
		}
		d := c.display
		switch c.kind {
		case "ask":
			if out["pendingAsk"] == nil {
				q := d.pick("id", "source")
				q["expiresAt"] = c.expires
				out["pendingAsk"] = q
			}
		case "listen":
			receivers = append(receivers, d.str("source"))
		case "status", "task":
			statuses = append(statuses, maps.Clone(d))
		case "say", "ime":
			out["activeBubble"] = d
		}
		if private {
			row := maps.Clone(d)
			if c.kind == "task" {
				row["direct"] = c.target != nil
				row["sending"] = c.sending
				row["receipt"] = c.receipt
				row["submitted"] = c.submitted
			}
			cards = append(cards, row)
		}
	}
	if private {
		view := M{"bridgeCards": cards}
		if s.market.dirty {
			view["market"] = s.marketView()
			s.market.dirty = false
		}
		return view
	}
	out["pendingAskCount"] = s.count("ask")
	out["receivers"] = receivers
	out["activeStatuses"] = statuses
	out["recentEventsCount"] = len(s.history)
	return out
}

// Only the inherited parent pipe can resolve requests. HTTP and MCP never accept answers.
func (s *server) parent(m M) {
	s.Lock()
	defer s.Unlock()
	s.purge()
	switch m.str("type") {
	case "market":
		s.marketCommand(m)
		return
	case "signal":
		s.localSignal(m)
		return
	}
	if m.str("type") == "settings" {
		if s.settings["codex"] != m["codex"] || s.settings["input"] != m["input"] {
			s.market.dirty = true
		}
		s.settings = m.pick("interactive", "controls", "quiet", "hidden", "focusing", "roster", "corner", "size", "imeLanguage", "codex", "input")
		for _, c := range s.cards {
			if (!s.settings.flag("interactive") && (c.kind == "ask" || c.kind == "listen" || c.kind == "task")) || (!s.codexEnabled() && (c.kind == "task" || c.kind == "draft")) {
				c.finish(M{"status": "cancelled"})
				c.updates = nil
			}
		}
		if !s.settings.flag("interactive") {
			keep := s.cards[:0]
			for _, c := range s.cards {
				if c.kind != "ask" {
					keep = append(keep, c)
				}
			}
			s.cards = keep
		}
		if !s.settings.flag("controls") && len(s.actions) > 0 {
			s.actions = nil
		}
		s.event("settings.changed")
		return
	}
	for _, c := range s.cards {
		if c.display.str("id") != m.str("id") || c.result != nil {
			continue
		}
		text := m.str("text")
		switch {
		case m.str("type") == "dismiss":
			c.finish(M{"status": "dismissed"})
		case c.kind == "task" && valid(text, 240) && len(c.updates) < 5:
			if c.sending {
				return
			}
			if c.target != nil && len(c.updates) == 0 {
				c.submitted++
				c.sending = true
				c.receipt = "正在核对本轮"
				go s.deliver(c, text)
			} else {
				c.queue(text)
			}
		case c.kind == "listen" && valid(text, 240):
			c.finish(M{"status": "received", "text": text})
		case c.kind == "ask":
			if c.display.flag("allowInput") && valid(text, 500) {
				c.finish(M{"status": "answered", "text": text})
			} else {
				for _, a := range c.display["actions"].([]M) {
					if m.str("choice") == a.str("id") {
						c.finish(M{"status": "answered", "actionId": a["id"], "actionLabel": a["label"]})
						break
					}
				}
			}
		default:
			return
		}
		s.event(c.kind + ".updated")
		return
	}
}
func choices(raw any) ([]M, bool) {
	arr, ok := raw.([]any)
	if raw != nil && !ok || len(arr) > 4 {
		return nil, false
	}
	list := []M{}
	for _, v := range arr {
		var a M
		switch x := v.(type) {
		case string:
			a = M{"id": x, "label": x}
		case map[string]any:
			a = M(x).pick("id", "label")
		default:
			return nil, false
		}
		if !valid(a.str("id"), 96) || !valid(a.str("label"), 32) {
			return nil, false
		}
		for _, b := range list {
			if a["id"] == b["id"] || a["label"] == b["label"] {
				return nil, false
			}
		}
		list = append(list, a)
	}
	return list, true
}
func (s *server) submit(kind string, m M) (*card, int) {
	source := first(m.str("source"), "本机助手")
	sec := m.num("timeout", 60)
	if !s.settings.flag("interactive") {
		return nil, 403
	}
	if !valid(source, 48) || sec < 1 || sec > 600 {
		return nil, 400
	}
	d := M{"source": source}
	if kind == "listen" {
		if m.str("source") == "" {
			return nil, 400
		}
		for _, c := range s.cards {
			if c.kind == kind && c.result == nil && strings.EqualFold(c.key, source) {
				return nil, 409
			}
		}
		if s.count(kind) >= 4 {
			return nil, 409
		}
	} else {
		if s.count(kind) >= 8 {
			return nil, 409
		}
		if ticket := m.str("taskTicket"); ticket != "" {
			task := s.find(ticket)
			if task == nil || task.kind != "task" || task.result != nil {
				return nil, 403
			}
			source = task.display.str("source")
			d["source"] = source
		}
		if !valid(m.str("prompt"), 240) || len(m.str("detail")) > 1600 || len(m.str("title")) > 240 {
			return nil, 400
		}
		a, ok := choices(m["actions"])
		if !ok {
			return nil, 400
		}
		if len(a) == 0 && !m.flag("allowInput") {
			a, _ = choices([]any{map[string]any{"id": "ok", "label": "确定"}, map[string]any{"id": "cancel", "label": "取消"}})
		}
		d["actions"] = a
		d["prompt"] = m.str("prompt")
		d["allowInput"] = m.flag("allowInput")
		d["detail"] = m.str("detail")
		d["title"] = m.str("title")
	}
	c := s.add(kind, source, d, sec)
	if kind == "ask" {
		c.boundTo = m.str("taskTicket")
	}
	return c, 200
}
func (s *server) activity(kind, method string, m M) (M, int) {
	source := first(m.str("source"), "本机助手")
	key := encode([]string{source, m.str("sessionId")})
	ttl := m.num("ttl", 5.5)
	label := m.str("text")
	d := M{"source": source}
	clear := method == "DELETE" || kind == "dismiss" || kind == "status" && m.str("state") == "idle"
	if !valid(source, 48) || len(m.str("sessionId")) > 192 || ttl < 0 || ttl > 86400 {
		return failure("invalid_fields"), 400
	}
	if !clear {
		switch kind {
		case "status":
			state := m.str("state")
			label = first(m.str("label"), label)
			switch state {
			case "success", "error":
				ttl = m.num("ttl", 8)
			case "thinking", "working", "waiting":
				ttl = m.num("ttl", 300)
			default:
				return failure("invalid_state"), 400
			}
			if !valid(label, 100) {
				return failure("invalid_label"), 400
			}
			d["state"] = state
		case "ime":
			a, ok := choices(m["suggestions"])
			if !ok {
				return failure("invalid_suggestions"), 400
			}
			label = first(label, m.str("badge"), m.str("language"), m.str("lang"))
			if label == "" && len(a) > 0 {
				label = "输入建议"
			}
			if !valid(label, 140) {
				return failure("invalid_hint"), 400
			}
			d["suggestions"] = a
			d["copyOnPick"] = m["copyOnPick"] != false
		case "say":
			if !valid(label, 400) {
				return failure("invalid_text"), 400
			}
		}
		d["label"] = label
		if p := m.num("progress", -1); p >= 0 && p <= 1 {
			d["progress"] = p
		}
	}
	for _, c := range s.cards {
		if c.result != nil {
			continue
		}
		if kind == "dismiss" && (c.kind == "say" || c.kind == "ime") {
			c.finish(M{})
			continue
		}
		if c.kind != kind {
			continue
		}
		if method == "DELETE" {
			if id := m.str("id"); id != "" && id != c.display.str("id") {
				continue
			}
			if m.str("source") != "" && source != c.display.str("source") {
				continue
			}
		} else if kind == "status" && c.key != key {
			continue
		}
		d["id"] = c.display["id"]
		c.finish(M{})
	}
	if clear {
		s.event("dismissed")
		return M{"ok": true, "status": "cleared"}, 200
	}
	if s.count(kind) >= 8 {
		return failure("busy"), 409
	}
	c := s.add(kind, key, d, ttl)
	return M{"ok": true, "status": "accepted", "id": c.display["id"]}, 200
}

func (s *server) act(m M) (M, int) {
	action := m.str("action")
	pet := -1
	if p := m.str("pet"); p != "" {
		var ok bool
		pet, ok = map[string]int{"bai": 0, "liu": 1, "fan": 2, "小白": 0, "66": 1, "饭团": 2}[p]
		if !ok {
			return failure("invalid_pet"), 400
		}
	}
	code := map[string]int{"lick": 1, "stretch": 2, "jump": 3, "belly": 4, "snack": 5, "petting": 6, "greet": 7, "nap": 8, "chase": 9, "bubbles": 10, "feather": 11, "fetch": 12, "stop_play": 13, "show": 14, "hide": 15, "corner": 16, "focus_start": 17, "focus_stop": 18, "select_pet": 19, "type": 20, "think": 21}[action]
	if code == 0 {
		return failure("unsupported_action"), 400
	}
	if code >= 10 && code <= 19 && !s.settings.flag("controls") {
		return failure("controls_disabled"), 403
	}
	if (code < 10 || code >= 20) && s.settings.flag("quiet") || len(s.actions) >= 8 {
		return M{"ok": false, "status": "skipped"}, 200
	}
	value := 0
	switch code {
	case 16:
		var ok bool
		value, ok = map[string]int{"follow": 0, "left": 1, "right": 2}[m.str("value")]
		if !ok {
			return failure("invalid_corner"), 400
		}
	case 17:
		if _, err := fmt.Sscan(first(m.str("value"), "25"), &value); err != nil || value < 1 || value > 180 {
			return failure("invalid_minutes"), 400
		}
	case 19:
		if pet < 0 {
			return failure("invalid_pet"), 400
		}
	}
	s.actions = append(s.actions, fmt.Sprintf("%d %d %d", code, pet, value))
	s.event("action")
	return M{"ok": true, "status": "accepted"}, 200
}

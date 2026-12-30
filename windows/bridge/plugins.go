package main

import (
	"slices"
	"strings"
	"time"
)

func (s *server) codexEnabled() bool {
	_, ok := s.market.Installed["studio.codex"]
	return ok && s.settings.flag("codex") && s.settings.flag("interactive")
}
func (s *server) cancelPlugin(id string) {
	for _, c := range s.cards {
		if c.plugin == id || id == "studio.codex" && !s.codexEnabled() && (c.kind == "task" || c.kind == "draft") {
			c.finish(M{"status": "cancelled"})
			c.updates = nil
		}
	}
	s.event("plugins.changed")
}
func (p installation) effective(r rule) rule {
	if r.Trigger == "codex" {
		if slices.Contains(mutableProgress, r.Event) && p.Muted[r.Event] {
			return rule{}
		}
		return r
	}
	if p.Muted[r.Event] {
		return rule{}
	}
	if a := p.Actions[r.Event]; slices.Contains(motions, a) && slices.Contains(motions, r.Action) {
		r.Action = a
	}
	return r
}
func (s *server) external() []M {
	rows := []M{}
	for id, p := range s.market.Installed {
		if !s.enabled(p) {
			continue
		}
		events := []M{}
		for _, r := range p.manifest.Rules {
			if r = p.effective(r); r.Trigger == "" && r.Event != "" {
				events = append(events, M{"event": r.Event, "action": r.Action})
			}
		}
		if len(events) > 0 {
			rows = append(rows, M{"id": id, "name": p.manifest.Name, "events": events})
		}
	}
	return rows
}
func (s *server) motion(action string) (M, int) {
	result := M{"action": action, "status": "skipped"}
	if s.settings.flag("quiet") || len(s.actions) != 0 || time.Since(s.lastGesture) < 750*time.Millisecond {
		return result, 200
	}
	if out, code := s.act(M{"action": action}); code == 200 && out.flag("ok") {
		s.lastGesture = time.Now()
		result["status"] = "played"
	}
	return result, 200
}
func (s *server) emit(m M) (M, int) {
	id, event := m.str("plugin"), m.str("event")
	if !keyOK(id, 64) || !keyOK(event, 48) {
		return failure("invalid_event"), 400
	}
	p, ok := s.market.Installed[id]
	if !ok {
		return failure("unknown_plugin"), 404
	}
	if !s.enabled(p) {
		return failure("disabled"), 403
	}
	var r rule
	for _, v := range p.manifest.Rules {
		if v.Event == event && v.Trigger == "" {
			r = p.effective(v)
			if r.Event == "" {
				return failure("disabled"), 403
			}
			break
		}
	}
	if r.Event == "" {
		return failure("unknown_event"), 404
	}
	now := time.Now()
	hits := s.market.bursts[id]
	for len(hits) > 0 && now.Sub(hits[0]) >= time.Second {
		hits = hits[1:]
	}
	if len(hits) >= 24 {
		return failure("throttled"), 429
	}
	s.market.bursts[id] = append(hits, now)
	status := slices.Contains(statuses, r.Action)
	for k, v := range m {
		good := false
		switch k {
		case "plugin", "event":
			good = v == m.str(k)
		case "text":
			good = r.Text != "" && lineOK(m.str(k), 100) && v == m.str(k)
		case "session":
			good = (status || r.Action == "clear") && keyOK(m.str(k), 48) && v == m.str(k)
		case "progress":
			f := m.num(k, -1)
			good = status && f >= 0 && f <= 1
		}
		if !good {
			return failure("invalid_fields"), 400
		}
	}
	if slices.Contains(motions, r.Action) {
		return s.motion(r.Action)
	}
	source := "插件 · " + p.manifest.Name
	session := id + ":" + first(m.str("session"), "main")
	text := first(m.str("text"), r.Text)
	args := M{"source": source, "sessionId": session, "text": text}
	asks, statusCount := 0, 0
	for _, c := range s.cards {
		if c.result != nil || c.plugin == "" {
			continue
		}
		if c.kind == "ask" {
			asks++
			if c.plugin == id && r.Action == "ask" {
				return failure("busy"), 409
			}
		}
		if c.kind == "status" && c.key != encode([]string{source, session}) {
			statusCount++
		}
	}
	if r.Action == "ask" {
		if asks >= 4 {
			return failure("busy"), 409
		}
		options := []any{}
		for _, o := range r.Choices {
			options = append(options, o)
		}
		c, code := s.submit("ask", M{"source": source, "prompt": text, "actions": options})
		if c == nil {
			return failure("unavailable"), code
		}
		c.plugin = id
		state := "pending"
		if s.count("ask") > 1 {
			state = "queued"
		}
		return M{"action": "ask", "id": c.display["id"], "status": state, "ticket": c.ticket}, 202
	}
	kind := "status"
	if r.Action == "say" {
		kind = "say"
	} else if r.Action == "clear" {
		args["state"] = "idle"
	} else {
		if statusCount >= 4 {
			return failure("busy"), 409
		}
		args["state"] = r.Action
		if m["progress"] != nil {
			args["progress"] = m["progress"]
		}
	}
	out, code := s.activity(kind, "POST", args)
	if code == 200 {
		out["action"] = r.Action
		if out["id"] != nil {
			s.cards[len(s.cards)-1].plugin = id
		}
	}
	return out, code
}

// Only the inherited pipe can supply foreground application and keyboard signals.
func (s *server) localFlags() int {
	mask := 0
	for _, p := range s.market.Installed {
		if !s.enabled(p) {
			continue
		}
		for _, v := range p.manifest.Rules {
			switch p.effective(v).Trigger {
			case "inputSource":
				mask |= 1
			case "activate", "typing":
				if p.Executable != "" {
					mask |= 2
				}
			}
		}
	}
	return mask
}
func (s *server) localSignal(cmd M) {
	m := s.market
	app, lang := strings.ToLower(cmd.str("app")), cmd.str("language")
	changed := lang != "" && lang != m.lastLang && m.lastLang != ""
	activated := app != "" && app != m.lastApp
	m.lastApp, m.lastLang = app, lang
	if !activated && !changed && !cmd.flag("typing") {
		return
	}
	for _, p := range m.Installed {
		if !s.enabled(p) {
			continue
		}
		fallback := ""
		for _, v := range p.manifest.Rules {
			r := p.effective(v)
			if changed && v.Trigger == "inputSource" {
				if v.Language == lang {
					fallback = r.Action
					break
				}
				if v.Language == "*" {
					fallback = r.Action
				}
			}
			if app != "" && p.Executable == app && (r.Trigger == "activate" && activated || r.Trigger == "typing" && cmd.flag("typing")) {
				s.motion(r.Action)
			}
		}
		if fallback != "" {
			s.motion(fallback)
			if !p.HideBadge && !s.settings.flag("quiet") {
				m.badge = strings.ToUpper(lang)
				if name := cmd.str("layout"); p.ShowName && lineOK(name, 60) {
					m.badge += " · " + name
				}
				duration := p.Duration
				if duration < 0.5 || duration > 5 {
					duration = 1.8
				}
				m.badgeUntil = deadline(duration)
			}
		}
	}
}

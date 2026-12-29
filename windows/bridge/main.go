package main

import (
	"bufio"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type client struct{ base, token string }

func discover() (client, error) {
	b, e := os.ReadFile(filepath.Join(directory(), "runtime.json"))
	var m M
	if e != nil || json.Unmarshal(b, &m) != nil {
		return client{}, errors.New("请在爪爪中开启本机连接")
	}
	u, e := url.Parse(m.str("httpUrl"))
	if e != nil || u.Scheme != "http" || u.Hostname() != "127.0.0.1" || u.Port() == "" || u.User != nil || u.Path != "" || u.RawQuery != "" || len(m.str("token")) != 64 {
		return client{}, errors.New("invalid runtime")
	}
	return client{u.String() + "/v1/", m.str("token")}, nil
}
func (c client) binding(thread, run string) string {
	h := hmac.New(sha256.New, []byte(c.token))
	fmt.Fprintf(h, "%s:%s", thread, run)
	return hex.EncodeToString(h.Sum(nil))
}
func (c client) call(method, path string, m M) (M, error) {
	request, err := http.NewRequest(method, c.base+path, strings.NewReader(encode(m)))
	if err != nil {
		return nil, err
	}
	if method != "POST" {
		request.Body = nil
		request.ContentLength = 0
	}
	request.Header.Set("Authorization", "Bearer "+c.token)
	request.Header.Set("Content-Type", "application/json")
	timeout := 610 * time.Second
	if path == "events" {
		timeout = 0
	}
	h := http.Client{Transport: &http.Transport{DisableKeepAlives: true}, Timeout: timeout, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := h.Do(request)
	if err != nil {
		return nil, errors.New("本机连接已断开")
	}
	defer resp.Body.Close()
	if path == "events" && resp.StatusCode == 200 {
		sc := bufio.NewScanner(resp.Body)
		for sc.Scan() {
			if strings.HasPrefix(sc.Text(), "data: ") {
				fmt.Println(sc.Text()[6:])
			}
		}
		return nil, sc.Err()
	}
	var out M
	if json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&out) != nil {
		return nil, errors.New(resp.Status)
	}
	if resp.StatusCode >= 400 {
		return nil, errors.New(first(out.str("error"), resp.Status))
	}
	if receipt := out.str("delivery"); receipt != "" {
		_, err = c.call("POST", "codex/ack", M{"ticket": m["ticket"], "delivery": receipt})
		delete(out, "delivery")
		if err != nil {
			out["receiptUnconfirmed"] = true
		}
	}
	return out, nil
}
func (c client) invoke(cmd string, m M) (M, error) {
	switch cmd {
	case "state", "health", "plugins", "events":
		return c.call("GET", cmd, nil)
	case "result", "cancel":
		t := m.str("ticket")
		if b, e := hex.DecodeString(t); e != nil || len(b) != 32 {
			return nil, errors.New("invalid ticket")
		}
		method := "GET"
		if cmd == "cancel" {
			method = "DELETE"
		}
		return c.call(method, "ask/"+t, nil)
	case "task":
		return c.call("POST", "codex/task", m)
	case "say", "status", "ime", "ask", "listen", "act", "dismiss", "plugins/emit":
		return c.call("POST", cmd, m)
	}
	return nil, errors.New("unknown command")
}
func stdin() M { m := M{}; json.NewDecoder(io.LimitReader(os.Stdin, 256<<10)).Decode(&m); return m }
func (c client) hook(kind string, m M) (M, error) {
	event := m.str("hook_event_name")
	if kind == "codex-desktop" {
		thread := first(m.str("session_id"), os.Getenv("CODEX_THREAD_ID"))
		if thread == "" {
			return nil, nil
		}
		ticket := c.binding(thread, "hook")
		body := M{"ticket": ticket, "action": "check", "label": "正在处理"}
		switch event {
		case "UserPromptSubmit":
			body = M{"action": "start", "label": "正在思考"}
		case "Stop":
			body = M{"action": "finish", "ticket": ticket, "peek": true}
		case "SessionEnd", "Interrupt":
			body["action"] = "cancel"
		case "SessionStart", "PreToolUse", "PreModelRequest", "PostModelRequest", "PreCompact", "PostCompact", "SubagentStart", "SubagentStop", "PermissionRequest":
			body["label"] = "正在使用工具"
			body["peek"] = true
		case "PostToolUse":
			body["label"] = "正在检查结果"
			body["peek"] = true
		default:
			return nil, nil
		}
		delete(body, "ticket")
		body["hookBinding"] = ticket
		body["hookEvent"] = event
		if event != "SessionEnd" {
			body["turnId"] = first(m.str("turn_id"), os.Getenv("CODEX_TURN_ID"))
		}
		if event == "UserPromptSubmit" {
			body["threadId"] = first(m.str("thread_id"), thread)
		}
		out, e := c.invoke("task", body)
		ticket = out.str("ticket")
		if e != nil || !out.flag("active") {
			return nil, nil
		}
		if event == "Stop" && out.flag("pending") && !m.flag("stop_hook_active") {
			return M{"decision": "block", "reason": "请调用 paw_task check 领取当前任务补充。"}, nil
		}
		if event == "UserPromptSubmit" || event == "PostToolUse" && out.flag("pending") {
			return M{"hookSpecificOutput": M{"hookEventName": event, "additionalContext": "爪爪已关联本轮。用 paw_task(action=check, ticket=" + ticket + ") 领取补充。用 paw_ask_user 携带同一 taskTicket 提问。仅采纳 answered，权限确认留在原应用。"}}, nil
		}
		return nil, nil
	}
	source := "Codex"
	if kind == "claude" || kind == "claude-code" {
		source = "Claude Code"
	}
	state, label := "working", "正在处理"
	switch event {
	case "UserPromptSubmit":
		state, label = "thinking", "正在思考"
	case "Stop", "SessionEnd", "Interrupt":
		state, label = "success", "已结束"
	case "Notification", "PermissionRequest":
		state, label = "waiting", "请回到原应用查看"
	case "PostToolUseFailure", "StopFailure":
		state, label = "error", "需要检查"
	case "PreToolUse", "PostToolUse", "SessionStart":
	default:
		return nil, nil
	}
	_, _ = c.invoke("status", M{"source": source, "state": state, "label": label, "sessionId": c.binding(m.str("session_id"), "status")[:16]})
	return nil, nil
}
func cli(args []string) (M, error) {
	if len(args) == 0 {
		return nil, errors.New("paw.exe config mcp|codex · ping · state · plugin list|emit · say · status · ask · result · cancel · listen · task · desktop · ime · act · dismiss · watch · mcp")
	}
	cmd := args[0]
	args = args[1:]
	if cmd == "market-host" {
		s := newServer()
		s.market.load()
		return nil, s.serveParent()
	}
	if cmd == "serve" {
		return nil, serve()
	}
	if cmd == "mcp" {
		return nil, mcp()
	}
	if cmd == "config" {
		exe, _ := os.Executable()
		if len(args) > 0 && args[0] == "codex" {
			fmt.Printf("[mcp_servers.pawtrio]\ncommand = %s\nargs = [\"mcp\"]\n", encode(exe))
			return nil, nil
		}
		return M{"mcpServers": M{"pawtrio": M{"command": exe, "args": []string{"mcp"}}}}, nil
	}
	c, e := discover()
	if e != nil {
		if cmd == "hook" {
			return nil, nil
		}
		return nil, e
	}
	if cmd == "hook" && len(args) > 0 {
		return c.hook(args[0], stdin())
	}
	m := M{}
	pos := []string{}
	a := []any{}
	for i := 0; i < len(args); i++ {
		opt := strings.TrimPrefix(args[i], "--")
		if !strings.HasPrefix(args[i], "--") {
			pos = append(pos, args[i])
			continue
		}
		switch opt {
		case "no-wait":
			m["wait"] = false
			continue
		case "input":
			m["allowInput"] = true
			continue
		case "sound":
			m["sound"] = true
			continue
		}
		i++
		if i == len(args) {
			return nil, errors.New("missing option value")
		}
		v := args[i]
		switch opt {
		case "actions", "choice", "suggestion":
			for _, s := range strings.Split(v, ",") {
				a = append(a, strings.TrimSpace(s))
			}
		case "session":
			m["sessionId"] = v
		case "progress", "timeout", "ttl":
			f, e := strconv.ParseFloat(v, 64)
			if e != nil {
				return nil, e
			}
			m[opt] = f
		default:
			m[opt] = v
		}
	}
	pos = append(pos, "", "", "")
	if len(a) > 0 {
		if cmd == "ime" {
			m["suggestions"] = a
		} else {
			m["actions"] = a
		}
	}
	switch cmd {
	case "ping":
		cmd = "health"
	case "watch":
		cmd = "events"
	case "plugin":
		if pos[0] == "emit" {
			cmd = "plugins/emit"
			m["plugin"], m["event"] = pos[1], pos[2]
			if v, ok := m["sessionId"]; ok {
				m["session"] = v
				delete(m, "sessionId")
			}
		}
		if pos[0] == "list" {
			cmd = "plugins"
		}
	case "status":
		if pos[0] == "clear" {
			return c.call("DELETE", "status?source="+url.QueryEscape(m.str("source"))+"&id="+url.QueryEscape(m.str("id")), nil)
		}
		if pos[0] == "set" {
			pos = pos[1:]
		}
		m["state"] = first(m.str("state"), pos[0])
		m["label"] = first(m.str("label"), pos[1])
	case "say", "ime":
		m["text"] = first(m.str("text"), pos[0])
	case "ask":
		m["prompt"] = pos[0]
	case "act":
		m["action"] = pos[0]
	case "result", "cancel":
		if m.str("ticket") == "" {
			m["ticket"] = stdin().str("ticket")
		}
	case "task":
		m["action"] = pos[0]
		if pos[0] != "start" {
			m["ticket"] = stdin().str("ticket")
		}
	case "desktop":
		thread := os.Getenv("CODEX_THREAD_ID")
		if thread == "" {
			return nil, errors.New("missing desktop thread")
		}
		run := pos[1]
		if pos[0] == "start" {
			run = random(8)
		}
		if b, e := hex.DecodeString(run); e != nil || len(b) != 8 {
			return nil, errors.New("invalid run")
		}
		ticket := c.binding(thread, run)
		m["ticket"] = ticket
		m["action"] = pos[0]
		if pos[0] == "start" {
			m["binding"] = ticket
			m["threadId"] = thread
			m["turnId"] = os.Getenv("CODEX_TURN_ID")
		}
		if pos[0] == "ask" {
			m["taskTicket"] = ticket
			m["prompt"] = pos[2]
			return c.invoke("ask", m)
		}
		op := "task"
		if pos[0] == "watch" {
			op = "watch"
		}
		result, err := c.call("POST", "codex/"+op, m)
		if result != nil {
			delete(result, "ticket")
			if result.flag("active") {
				result["run"] = run
			}
		}
		return result, err
	}
	return c.invoke(cmd, m)
}
func main() {
	m, e := cli(os.Args[1:])
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
	if m != nil {
		fmt.Println(encode(m))
		switch m.str("status") {
		case "cancelled", "timeout", "dismissed":
			os.Exit(2)
		}
	}
}

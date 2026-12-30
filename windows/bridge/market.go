package main

import (
	"embed"
	"encoding/json"
	"errors"
	"io"
	"maps"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
)

//go:embed bundled/*
var builtins embed.FS

type installation struct {
	Entry               entry
	Source              string
	Bytes               []byte
	Disabled            bool
	Muted               map[string]bool
	Actions             map[string]string
	Executable          string
	HideBadge, ShowName bool
	Duration            float64
	manifest            manifest
}
type store struct {
	Source    string
	Index     []byte
	Installed map[string]installation
}
type market struct {
	store
	listings          catalog
	preview           *installation
	dirty, busy       bool
	notice            string
	lastLang, lastApp string
	badge             string
	badgeUntil        time.Time
	bursts            map[string][]time.Time
}

var badSource = errors.New("请输入 GitHub 仓库、HTTPS 目录或本机开发地址")
var component = regexp.MustCompile("^[A-Za-z0-9_][A-Za-z0-9_.-]*$")
var hostName = regexp.MustCompile("^[a-z0-9.-]+$")
var safePath = regexp.MustCompile("^[a-zA-Z0-9._~/-]*$")

func marketURL(raw string) (string, error) {
	raw = strings.TrimSuffix(strings.TrimSpace(raw), "/")
	if !lineOK(raw, 230) || strings.ContainsAny(raw, "%\\?#@") {
		return "", badSource
	}
	if strings.Contains(raw, "://") {
		raw = strings.TrimSuffix(raw, "/index.json")
	}
	web := strings.HasPrefix(raw, "https://github.com/")
	if web || !strings.Contains(raw, "://") {
		parts := strings.Split(strings.TrimPrefix(raw, "https://github.com/"), "/")
		if len(parts) < 2 {
			return "", badSource
		}
		for _, v := range parts {
			if !component.MatchString(v) {
				return "", badSource
			}
		}
		path := parts[2:]
		if web && len(path) > 0 {
			if len(path) < 2 || path[0] != "tree" || path[1] != "main" {
				return "", badSource
			}
			path = path[2:]
		}
		raw = strings.TrimSuffix("https://raw.githubusercontent.com/"+strings.Join(parts[:2], "/")+"/main/"+strings.Join(path, "/"), "/")
	}
	if strings.EqualFold(raw, official) {
		return official, nil
	}
	u, err := url.Parse(raw)
	if err != nil || u.User != nil || u.Hostname() == "" || strings.HasSuffix(u.Host, ":") || !safePath.MatchString(u.Path) || strings.Contains(u.Path, "//") {
		return "", badSource
	}
	host := strings.ToLower(u.Hostname())
	if !hostName.MatchString(host) || strings.Contains(host, "..") || strings.Trim(host, ".") != host || host == "github.com" || u.Scheme != "https" && !(u.Scheme == "http" && host == "127.0.0.1" && u.Port() != "") {
		return "", badSource
	}
	for _, part := range strings.Split(u.Path, "/") {
		if part == ".." || part == "." {
			return "", badSource
		}
	}
	if u.Port() != "" {
		n, err := strconv.Atoi(u.Port())
		if err != nil || n < 1 || n > 65535 {
			return "", badSource
		}
		host += ":" + u.Port()
	}
	return u.Scheme + "://" + host + u.Path, nil
}
func fetch(source, path string, limit int) ([]byte, error) {
	client := http.Client{Timeout: 10 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := client.Get(source + "/" + path)
	failed := errors.New("获取失败，请检查目录或网络。已保留原有插件")
	if err != nil {
		return nil, failed
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 || resp.ContentLength > int64(limit) {
		return nil, failed
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, int64(limit+1)))
	if err != nil || len(data) > limit {
		return nil, failed
	}
	return data, nil
}
func packageFor(source string, e entry) (installation, error) {
	var b []byte
	var err error
	if source == official && (e.SHA == inputDigest || e.SHA == codexDigest) {
		b, err = builtins.ReadFile("bundled/" + strings.TrimPrefix(e.ID, "studio.") + ".pawplugin")
	} else {
		b, err = fetch(source, "packages/"+e.ID+"/"+e.Version+".pawplugin", 32768)
	}
	if err != nil {
		return installation{}, err
	}
	p, err := validate(b, e, source)
	return installation{Entry: e, Source: source, Bytes: b, manifest: p, Muted: map[string]bool{}, Actions: map[string]string{}}, err
}
func bundledMarket() *market {
	data, _ := builtins.ReadFile("bundled/index.json")
	cat, err := parseCatalog(data, official)
	if err != nil {
		panic(err)
	}
	m := &market{store: store{official, data, map[string]installation{}}, listings: cat, dirty: true, bursts: map[string][]time.Time{}}
	for _, e := range cat.Plugins {
		if e.SHA != codexDigest && e.SHA != inputDigest {
			continue
		}
		inst, err := packageFor(official, e)
		if err != nil {
			panic(err)
		}
		m.Installed[e.ID] = inst
	}
	return m
}
func marketFile() string { return filepath.Join(directory(), "plugins.json") }
func (m *market) load() {
	data, err := os.ReadFile(marketFile())
	if os.IsNotExist(err) {
		return
	}
	var st store
	if err != nil || len(data) > 3<<20 || json.Unmarshal(data, &st) != nil || st.Installed == nil || len(st.Installed) > 32 {
		m.notice = "插件设置无法读取"
		return
	}
	source, err := marketURL(st.Source)
	cat, e := parseCatalog(st.Index, source)
	if err != nil || e != nil || source != st.Source {
		m.notice = "目录缓存校验失败"
	} else {
		m.Source, m.Index, m.listings = source, st.Index, cat
	}
	m.Installed = map[string]installation{}
	for id, item := range st.Installed {
		u, err := marketURL(item.Source)
		item.Entry.updatePublisher(item.Source)
		p, e := validate(item.Bytes, item.Entry, item.Source)
		if err != nil || u != item.Source || e != nil || id != p.ID {
			m.notice = "已跳过校验失败的插件"
			continue
		}
		item.manifest = p
		if item.Muted == nil {
			item.Muted = map[string]bool{}
		}
		if item.Actions == nil {
			item.Actions = map[string]string{}
		}
		m.Installed[id] = item
	}
}
func (m *market) save(next store) bool {
	path := marketFile()
	tmp := path + "." + random(6)
	defer os.Remove(tmp)
	if os.MkdirAll(directory(), 0700) != nil || os.WriteFile(tmp, []byte(encode(next)), 0600) != nil || os.Rename(tmp, path) != nil {
		m.notice = "保存失败，已保留原设置"
		return false
	}
	m.store = next
	return true
}
func (m *market) state(e entry) string {
	if e.ID == "studio.codex" && (m.Source != official || e != codexRelease) || e.ID == "studio.input" && m.Source != official {
		return "conflict"
	}
	old, ok := m.Installed[e.ID]
	if !ok {
		return "available"
	}
	if old.Source != m.Source || old.Entry.Author != e.Author {
		return "conflict"
	}
	if old.Entry == e {
		return "installed"
	}
	prior := strings.Split(old.Entry.Version, ".")
	for i, v := range strings.Split(e.Version, ".") {
		a, _ := strconv.Atoi(prior[i])
		b, _ := strconv.Atoi(v)
		if b > a {
			return "update"
		}
		if b < a {
			return "newer"
		}
	}
	return "conflict"
}
func (s *server) enabled(item installation) bool {
	switch item.Entry.ID {
	case "studio.codex":
		return s.settings.flag("codex")
	case "studio.input":
		return s.settings.flag("input")
	}
	return !item.Disabled
}
func (s *server) marketView() M {
	m := s.market
	states := M{}
	list := make([]entry, 0, len(m.listings.Plugins))
	for _, e := range m.listings.Plugins {
		state := m.state(e)
		if e.ID == "studio.codex" && state == "conflict" {
			continue
		}
		states[e.ID] = state
		list = append(list, e.display())
	}
	entries := M{}
	for id, item := range m.Installed {
		entries[id] = M{"entry": item.Entry.display(), "source": item.Source, "plugin": item.manifest, "enabled": s.enabled(item), "muted": item.Muted, "actions": item.Actions, "exe": item.Executable, "badge": !item.HideBadge, "showName": item.ShowName, "duration": item.Duration}
	}
	view := M{"source": m.Source, "list": list, "states": states, "installed": entries, "busy": m.busy, "notice": m.notice, "motions": motions, "mutable": mutableProgress}
	if p := m.preview; p != nil {
		view["preview"] = M{"plugin": p.manifest, "entry": p.Entry.display(), "source": p.Source}
	}
	return view
}
func (s *server) marketCommand(cmd M) {
	m := s.market
	m.dirty = true
	op, id := cmd.str("op"), cmd.str("id")
	if op == "show" || m.busy {
		return
	}
	m.notice = ""
	next := m.store
	next.Installed = maps.Clone(m.Installed)
	item, installed := m.Installed[id]
	switch op {
	case "refresh":
		source, err := marketURL(cmd.str("source"))
		if err != nil {
			m.notice = err.Error()
			return
		}
		m.busy = true
		m.preview = nil
		go func() {
			data, err := fetch(source, "index.json", 256<<10)
			var cat catalog
			if err == nil {
				cat, err = parseCatalog(data, source)
			}
			s.Lock()
			defer s.Unlock()
			m.busy = false
			m.dirty = true
			if err != nil {
				m.notice = err.Error()
				return
			}
			next.Source, next.Index = source, data
			if m.save(next) {
				m.listings = cat
				m.notice = "目录已刷新"
			}
		}()
		return
	case "review":
		for _, e := range m.listings.Plugins {
			if e.ID != id || e.SHA != cmd.str("sha256") || !slices.Contains([]string{"available", "update"}, m.state(e)) {
				continue
			}
			m.busy = true
			m.preview = nil
			go func(source string) {
				p, err := packageFor(source, e)
				s.Lock()
				defer s.Unlock()
				m.busy = false
				m.dirty = true
				if err != nil {
					m.notice = err.Error()
					return
				}
				m.preview = &p
			}(m.Source)
			return
		}
		m.notice = "版本或来源冲突，请刷新"
		return
	case "cancel":
		m.preview = nil
		return
	case "install":
		p := m.preview
		if p == nil || p.Entry.ID != id || p.Entry.SHA != cmd.str("sha256") || p.Source != m.Source {
			return
		}
		if !installed && len(m.Installed) >= 32 {
			m.notice = "最多安装 32 个插件"
			return
		}
		if installed {
			p.Disabled = item.Disabled
			p.Muted = item.Muted
			p.Actions = item.Actions
			p.Executable = item.Executable
			p.HideBadge, p.ShowName, p.Duration = item.HideBadge, item.ShowName, item.Duration
		}
		next.Installed[id] = *p
	case "remove":
		if !installed {
			return
		}
		delete(next.Installed, id)
	case "enable", "rule", "bind", "badge":
		if !installed {
			return
		}
		switch op {
		case "badge":
			if !slices.ContainsFunc(item.manifest.Rules, func(r rule) bool { return r.Trigger == "inputSource" }) {
				return
			}
			duration := cmd.num("duration", 1.8)
			if duration < 0.5 || duration > 5 {
				return
			}
			item.HideBadge, item.ShowName, item.Duration = !cmd.flag("badge"), cmd.flag("showName"), duration
		case "enable":
			if id == "studio.codex" || id == "studio.input" {
				return
			}
			item.Disabled = !cmd.flag("enabled")
		case "bind":
			exe := strings.ToLower(cmd.str("exe"))
			if item.manifest.Bundle == "" || exe != "" && (!lineOK(exe, 180) || strings.ContainsAny(exe, "/\\:*?\"<>|") || !strings.HasSuffix(exe, ".exe")) {
				m.notice = "请填写应用文件名，例如 Code.exe"
				return
			}
			item.Executable = exe
		case "rule":
			ev, action := cmd.str("event"), cmd.str("action")
			i := slices.IndexFunc(item.manifest.Rules, func(r rule) bool { return r.Event == ev })
			if i < 0 || id == "studio.codex" && !slices.Contains(mutableProgress, ev) {
				return
			}
			item.Muted = maps.Clone(item.Muted)
			item.Actions = maps.Clone(item.Actions)
			if action != "" {
				if !slices.Contains(motions, action) || !slices.Contains(motions, item.manifest.Rules[i].Action) {
					return
				}
				item.Actions[ev] = action
			} else {
				item.Muted[ev] = !cmd.flag("enabled")
			}
		}
		next.Installed[id] = item
	default:
		return
	}
	if m.save(next) {
		if op == "remove" {
			delete(m.bursts, id)
		}
		if op == "remove" || op == "enable" || op == "bind" {
			m.lastApp, m.lastLang = "", ""
		}
		m.preview = nil
		m.notice = "已保存"
		s.cancelPlugin(id)
	}
}

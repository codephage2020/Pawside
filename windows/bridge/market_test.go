package main

import (
	"crypto/sha256"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func marketAction(t *testing.T, s *server, m M) {
	t.Helper()
	m["type"] = "market"
	s.parent(m)
	until := time.Now().Add(3 * time.Second)
	for {
		s.Lock()
		busy := s.market.busy
		s.Unlock()
		if !busy {
			return
		}
		if time.Now().After(until) {
			t.Fatal("market timeout")
		}
		time.Sleep(time.Millisecond)
	}
}

func TestMarketLifecycle(t *testing.T) {
	t.Setenv("PAW_BRIDGE_DIR", t.TempDir())
	s, c := fixture(t)
	const id = "demo.editor"
	p := manifest{ID: id, Name: "编辑器", Version: "1.0.0", Summary: "演示", Schema: 1, Bundle: "com.example.editor", Rules: []rule{
		{Event: "open", Trigger: "activate", Action: "jump"},
		{Event: "build", Action: "working", Text: "编译中"},
		{Event: "clear", Action: "clear"},
		{Event: "question", Action: "ask", Text: "继续？", Choices: []string{"是", "否"}},
	}}
	root := t.TempDir()
	repo := httptest.NewServer(http.FileServer(http.Dir(root)))
	defer repo.Close()
	publish := func() {
		payload := encode(p)
		e := entry{id, p.Name, p.Version, p.Summary, "Studio", "开发", fmt.Sprintf("%x", sha256.Sum256([]byte(payload)))}
		path := filepath.Join(root, "packages", id)
		if os.MkdirAll(path, 0700) != nil || os.WriteFile(filepath.Join(path, p.Version+".pawplugin"), []byte(payload), 0600) != nil || os.WriteFile(filepath.Join(root, "index.json"), []byte(encode(catalog{1, []entry{e}})), 0600) != nil {
			t.Fatal("fixture")
		}
		marketAction(t, s, M{"op": "refresh", "source": repo.URL})
		if s.market.Source != repo.URL {
			t.Fatal(s.market.notice)
		}
		if p.Version == "1.1.0" && s.market.state(e) != "update" {
			t.Fatal("missing update")
		}
		marketAction(t, s, M{"op": "review", "id": id, "sha256": e.SHA})
		if s.market.preview == nil {
			t.Fatal(s.market.notice)
		}
		if s.market.Installed[id].Entry.Version == p.Version {
			t.Fatal("installed before review")
		}
		marketAction(t, s, M{"op": "install", "id": id, "sha256": e.SHA})
		if s.market.state(e) != "installed" {
			t.Fatal(s.market.notice)
		}
	}
	publish()
	marketAction(t, s, M{"op": "bind", "id": id, "exe": "Code.exe"})
	s.parent(M{"type": "signal", "app": "code.exe"})
	if len(s.actions) != 1 || s.actions[0] != "3 -1 0" {
		t.Fatal("activation")
	}
	for _, op := range []string{"state", "plugins"} {
		out := encode(must(t, c, op, nil))
		if strings.Contains(out, "code.exe") || strings.Contains(out, "com.example") || strings.Contains(out, "open") {
			t.Fatal("local rules exposed")
		}
	}
	emit := func(event string) M { return M{"plugin": id, "event": event} }
	if _, e := c.invoke("plugins/emit", emit("open")); e == nil {
		t.Fatal("local event accepted")
	}
	if _, e := c.invoke("plugins/emit", M{"plugin": "studio.codex", "event": "stop"}); e == nil {
		t.Fatal("spoofed hook")
	}
	if out := must(t, c, "plugins/emit", emit("build")); out.str("status") != "accepted" {
		t.Fatal(out)
	}
	if out := must(t, c, "plugins/emit", emit("clear")); out.str("status") != "cleared" {
		t.Fatal(out)
	}
	q := must(t, c, "plugins/emit", emit("question"))
	if _, e := c.invoke("plugins/emit", emit("question")); e == nil {
		t.Fatal("duplicate question")
	}
	s.parent(M{"type": "reply", "id": q["id"], "choice": "否"})
	if answer := must(t, c, "result", M{"ticket": q["ticket"]}); answer.str("actionLabel") != "否" {
		t.Fatal("lost answer")
	}
	marketAction(t, s, M{"op": "rule", "event": "build", "id": id, "enabled": false})
	p.Version = "1.1.0"
	publish()
	restored := newServer()
	restored.market.load()
	if item := restored.market.Installed[id]; item.Executable != "code.exe" || !item.Muted["build"] || item.Entry.Version != "1.1.0" {
		t.Fatal("lost preferences")
	}
	if _, e := c.invoke("plugins/emit", emit("build")); e == nil {
		t.Fatal("muted event")
	}
	marketAction(t, s, M{"op": "enable", "id": id, "enabled": false})
	if len(s.external()) != 0 {
		t.Fatal("disabled plugin visible")
	}
	marketAction(t, s, M{"op": "remove", "id": id})
	restored.market.load()
	if _, ok := restored.market.Installed[id]; ok {
		t.Fatal("uninstall failed")
	}
}
func TestCatalogSafety(t *testing.T) {
	for _, src := range []string{"http://example.com", "http://127.0.0.1", "https://user:secret@host", "https://host/../dir", "a/b/../x", "https://host?secret=1", "file:///foo", "https://host:99999"} {
		if _, err := marketURL(src); err == nil {
			t.Error("unsafe source", src)
		}
	}
	for _, src := range []string{"codephage2020/pawside/plugin", official, "https://github.com/codephage2020/Pawside/tree/main/plugin"} {
		if got, e := marketURL(src); got != official || e != nil {
			t.Error(src)
		}
	}
	for _, p := range bundledMarket().Installed {
		if _, err := validate(append(p.Bytes, ' '), p.Entry, official); err == nil {
			t.Fatal("modified contents")
		}
		if p.Entry.ID == "studio.codex" {
			if _, err := validate(p.Bytes, p.Entry, "https://mirror.local"); err == nil {
				t.Fatal("unverified origin")
			}
		}
	}
	for _, v := range []string{`{"schema":1,"schema":1,"plugins":[]}`, `{"schema":1,"plugins":[],"script":""}`, `{"schema":1,"plugins":null}`} {
		if _, err := parseCatalog([]byte(v), official); err == nil {
			t.Error("bad index")
		}
	}
}

func TestLegacyPublisher(t *testing.T) {
	t.Setenv("PAW_BRIDGE_DIR", t.TempDir())
	m := bundledMarket()
	for id, item := range m.Installed {
		item.Entry.Author = "PawTrio Lab"
		item.Entry.updatePublisher("https://mirror.local")
		if item.Entry.Author != "PawTrio Lab" {
			t.Fatal("unexpected publisher change on mirror")
		}
		m.Installed[id] = item
	}
	m.Index = []byte(strings.ReplaceAll(string(m.Index), "Pawside Lab", "PawTrio Lab"))
	if !m.save(m.store) {
		t.Fatal("save old profile")
	}
	m.load()
	for _, e := range m.listings.Plugins {
		if e.Author != "Pawside Lab" || m.state(e) != "installed" {
			t.Fatal("lost official plugin after rename", e.ID)
		}
	}
}

func TestCodexDisplayName(t *testing.T) {
	t.Setenv("PAW_BRIDGE_DIR", t.TempDir())
	const id = "studio.codex"
	s := newServer()
	published := s.market.Installed[id].Entry
	check := func(info M) {
		t.Helper()
		if info["entry"].(entry).Name != "Codex" || info["plugin"].(manifest).Name != "Codex" {
			t.Fatal("unexpected plugin name", info)
		}
	}
	view := s.marketView()
	check(view["installed"].(M)[id].(M))
	list := view["list"].([]entry)
	if len(list) != len(s.market.listings.Plugins) {
		t.Fatal("missing catalog entries")
	}
	for i, want := range s.market.listings.Plugins {
		if want.ID == id {
			want.Name = "Codex"
		}
		if list[i] != want {
			t.Fatal("unexpected catalog entry", list[i])
		}
	}
	marketAction(t, s, M{"op": "rule", "id": id, "event": "preModelRequest", "enabled": false})
	restored := newServer()
	restored.market.load()
	item := restored.market.Installed[id]
	if item.Entry != published || !item.Muted["preModelRequest"] || restored.market.state(published) != "installed" {
		t.Fatal("lost release metadata or preferences")
	}
	check(restored.marketView()["installed"].(M)[id].(M))
	marketAction(t, restored, M{"op": "remove", "id": id})
	marketAction(t, restored, M{"op": "review", "id": id, "sha256": published.SHA})
	check(restored.marketView()["preview"].(M))
}

func TestCodexNameReservation(t *testing.T) {
	s := newServer()
	item := s.market.Installed["studio.codex"]
	e := item.Entry
	e.ID = "demo.editor"
	for _, name := range []string{"Codex", "cOdEx", codexLegacyName, strings.ToUpper(codexLegacyName)} {
		e.Name = name
		if e.valid() {
			t.Fatal("accepted reserved name", name)
		}
	}
	e = item.Entry
	e.Name = codexLegacyName
	if _, err := validate(item.Bytes, e, official); err == nil {
		t.Fatal("legacy name bypassed release metadata validation")
	}
	s.market.Source = "https://mirror.local"
	for _, row := range s.marketView()["list"].([]entry) {
		if row.ID == item.Entry.ID {
			t.Fatal("untrusted catalog shadows Codex")
		}
	}
}

func TestLocalLanguage(t *testing.T) {
	t.Setenv("PAW_BRIDGE_DIR", t.TempDir())
	s := newServer()
	s.parent(M{"type": "settings", "input": true})
	marketAction(t, s, M{"op": "rule", "id": "studio.input", "event": "english", "action": "jump"})
	s.parent(M{"type": "signal", "language": "zh"})
	s.parent(M{"type": "signal", "language": "en"})
	if s.localFlags() != 1 || len(s.actions) != 1 || s.actions[0] != "3 -1 0" {
		t.Fatal("input override")
	}
	if _, err := os.Stat(filepath.Join(directory(), "runtime.json")); !os.IsNotExist(err) {
		t.Fatal("unexpected bridge")
	}
	if strings.Contains(encode(s.snapshot(false)), "imeLanguage") {
		t.Error("language disclosure")
	}
}

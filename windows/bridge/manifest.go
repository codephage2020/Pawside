package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

type entry struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Version  string `json:"version"`
	Summary  string `json:"summary"`
	Author   string `json:"author"`
	Category string `json:"category"`
	SHA      string `json:"sha256"`
}
type catalog struct {
	Schema  int     `json:"schema"`
	Plugins []entry `json:"plugins"`
}
type rule struct {
	Event    string   `json:"event"`
	Trigger  string   `json:"trigger,omitempty"`
	Language string   `json:"language,omitempty"`
	Action   string   `json:"action"`
	Label    string   `json:"label,omitempty"`
	Text     string   `json:"text,omitempty"`
	Choices  []string `json:"choices,omitempty"`
}
type manifest struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Version string `json:"version"`
	Summary string `json:"summary"`
	Schema  int    `json:"schema"`
	Bundle  string `json:"bundleID,omitempty"`
	Rules   []rule `json:"rules"`
}

const official = "https://raw.githubusercontent.com/codephage2020/Pawside/main/plugin"
const codexLegacyDigest = "21430032ead3d821283f9363af3d24f94443c92cbf097c82b31a72277ed2e903"
const codexDigest = "edcc899fd3a204e7097d610a5f3c22643cc6076747c6df24fc246496d5cca556"
const codexName = "Codex"
const codexLegacyName = "Codex 搭子"
const inputLegacyDigest = "be458a59c07a464842f9a07118321cefaa264d71079078a265e889244f7e5684"
const inputDigest = "34cdfa0f9491b06d77f1946e42d2e71369fefee8eb193261693df1e5a5bb99fe"

var invalidPackage = errors.New("插件格式、来源或校验值不匹配")
var keyPattern = regexp.MustCompile("^[a-z0-9][a-z0-9._-]*$")
var semver = regexp.MustCompile(`^(0|[1-9][0-9]{0,5})(\.(0|[1-9][0-9]{0,5})){2}$`)
var languageCode = regexp.MustCompile("^[a-z]{2,3}$")
var motions = strings.Fields("type greet jump stretch lick belly snack petting nap chase think")
var statuses = strings.Fields("thinking working waiting success error")
var mutableProgress = strings.Fields("preModelRequest postModelRequest preCompact postCompact subagentStart subagentStop")

// Keep the published name for package checks, cached preferences and name reservation.
var codexRelease = func() entry {
	data, err := builtins.ReadFile("bundled/codex.pawplugin")
	sum := sha256.Sum256(data)
	var p manifest
	if err != nil || hex.EncodeToString(sum[:]) != codexDigest || !strict(data, &p) || p.ID != "studio.codex" {
		panic(invalidPackage)
	}
	return entry{p.ID, p.Name, p.Version, p.Summary, "Pawside Lab", "开发", codexDigest}
}()

// Preserve the original publisher identity for the pinned official releases.
func (e *entry) updatePublisher(source string) {
	if source == official && e.Author == "PawTrio Lab" &&
		((e.ID == "studio.codex" && (e.SHA == codexLegacyDigest || e.SHA == codexDigest)) ||
			(e.ID == "studio.input" && (e.SHA == inputLegacyDigest || e.SHA == inputDigest))) {
		e.Author = codexRelease.Author
	}
}

func (e entry) display() entry {
	if e == codexRelease {
		e.Name = codexName
	}
	return e
}

func keyOK(v string, n int) bool {
	return len(v) <= n && keyPattern.MatchString(v) && !strings.Contains(v, "..")
}
func lineOK(v string, n int) bool {
	return valid(v, n) && strings.TrimSpace(v) == v && !strings.ContainsFunc(v, func(c rune) bool {
		return unicode.IsControl(c) || unicode.Is(unicode.Cf, c) || c == 0x2028 || c == 0x2029
	})
}
func (e entry) valid() bool {
	digest, err := hex.DecodeString(e.SHA)
	if err != nil || len(digest) != 32 || !keyOK(e.ID, 64) || !strings.Contains(e.ID, ".") || strings.HasSuffix(e.ID, ".") || strings.HasPrefix(e.ID, "paw.") || !semver.MatchString(e.Version) || !lineOK(e.Name, 28) || e.Name == "应用搭档" || !lineOK(e.Author, 40) || !lineOK(e.Summary, 96) || !slices.Contains(strings.Fields("输入法 效率 开发 创作 生活 其他"), e.Category) {
		return false
	}
	if e.ID == "studio.codex" {
		return true
	}
	return !strings.EqualFold(e.Name, codexName) && !strings.EqualFold(e.Name, codexRelease.Name) && !strings.EqualFold(e.Name, codexLegacyName)
}

// Decode only the published, case-sensitive fields. Reject duplicate keys and nulls.
func strict(data []byte, out any) bool {
	if !utf8.Valid(data) || !json.Valid(data) {
		return false
	}
	d := json.NewDecoder(bytes.NewReader(data))
	var read func() bool
	read = func() bool {
		v, err := d.Token()
		if err != nil || v == nil {
			return false
		}
		if _, ok := v.(json.Delim); !ok {
			return true
		}
		seen := map[string]bool{}
		for d.More() {
			if v == json.Delim('{') {
				k, e := d.Token()
				name, ok := k.(string)
				if e != nil || !ok || seen[name] || name == "" || name == "bundleid" || strings.ToLower(name) != name && name != "bundleID" {
					return false
				}
				seen[name] = true
			}
			if !read() {
				return false
			}
		}
		_, err = d.Token()
		return err == nil
	}
	if !read() {
		return false
	}
	d = json.NewDecoder(bytes.NewReader(data))
	d.DisallowUnknownFields()
	return d.Decode(out) == nil
}
func parseCatalog(data []byte, source string) (catalog, error) {
	var cat catalog
	if len(data) > 256<<10 || !strict(data, &cat) || cat.Schema != 1 || cat.Plugins == nil || len(cat.Plugins) > 200 {
		return catalog{}, invalidPackage
	}
	seen := map[string]bool{}
	for i, e := range cat.Plugins {
		cat.Plugins[i].updatePublisher(source)
		if !e.valid() || seen[e.ID] {
			return catalog{}, invalidPackage
		}
		seen[e.ID] = true
	}
	return cat, nil
}

func validate(data []byte, e entry, source string) (manifest, error) {
	var p manifest
	sum := sha256.Sum256(data)
	if len(data) > 32768 || !e.valid() || hex.EncodeToString(sum[:]) != e.SHA || !strict(data, &p) || p.ID != e.ID || p.Version != e.Version || p.Name != e.Name || p.Summary != e.Summary || len(p.Rules) < 1 || len(p.Rules) > 16 {
		return manifest{}, invalidPackage
	}
	if p.ID == "studio.codex" {
		if source != official || e != codexRelease {
			return manifest{}, invalidPackage
		}
		p.Name = codexName
		return p, nil
	} // exact packaged bytes pinned above
	if p.Schema != 1 && p.Schema != 2 || p.Bundle != "" && !keyOK(strings.ToLower(p.Bundle), 180) {
		return manifest{}, invalidPackage
	}
	seen := map[string]bool{}
	app := false
	var raw struct {
		Bundle *string          `json:"bundleID"`
		Rules  []map[string]any `json:"rules"`
	}
	if json.Unmarshal(data, &raw) != nil || raw.Bundle != nil && *raw.Bundle == "" {
		return manifest{}, invalidPackage
	}
	for i, r := range p.Rules {
		fields := raw.Rules[i]
		for _, k := range []string{"trigger", "language", "label", "text"} {
			if fields[k] == "" {
				return manifest{}, invalidPackage
			}
		}
		if !keyOK(r.Event, 48) || seen[r.Event] || r.Label != "" && (!lineOK(r.Label, 18) || r.Trigger != "") {
			return manifest{}, invalidPackage
		}
		seen[r.Event] = true
		motion := slices.Contains(motions, r.Action)
		if r.Trigger != "" && !motion || r.Trigger != "inputSource" && r.Language != "" {
			return manifest{}, invalidPackage
		}
		switch r.Trigger {
		case "":
		case "activate", "typing":
			if seen["#"+r.Trigger] {
				return manifest{}, invalidPackage
			}
			app = true
			seen["#"+r.Trigger] = true
		case "inputSource":
			if p.Schema != 2 || p.Bundle != "" || r.Language != "*" && !languageCode.MatchString(r.Language) || seen["#"+r.Language] {
				return manifest{}, invalidPackage
			}
			seen["#"+r.Language] = true
		default:
			return manifest{}, invalidPackage
		}
		text := r.Action == "say" || r.Action == "ask" || slices.Contains(statuses, r.Action)
		if !text && !motion && r.Action != "clear" || text != (r.Text != "") || text && !lineOK(r.Text, 100) {
			return manifest{}, invalidPackage
		}
		if r.Action == "ask" {
			if len(r.Choices) < 2 || len(r.Choices) > 4 {
				return manifest{}, invalidPackage
			}
			for i, c := range r.Choices {
				if !lineOK(c, 32) || slices.Contains(r.Choices[:i], c) {
					return manifest{}, invalidPackage
				}
			}
		} else if r.Choices != nil {
			return manifest{}, invalidPackage
		}
	}
	if app != (p.Bundle != "") {
		return manifest{}, invalidPackage
	}
	return p, nil
}

package main

import (
	"bytes"
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Cross-platform host plugin contract parity for Windows (mirrors plugin/pawkit.py
// and macOS/Sources/PawHostPluginContract.swift).

const (
	hostMaxPackageBytes  = 16 * 1024 * 1024
	hostMaxFiles         = 256
	hostMaxCatalogBytes  = 1024 * 1024
)

var (
	hostNameRe        = regexp.MustCompile(`^[a-z0-9][a-z0-9_-]{1,31}$`)
	hostPublisherIDRe = regexp.MustCompile(`^[a-z0-9][a-z0-9._-]{0,62}[a-z0-9]$`)
	hostKeyIDRe       = regexp.MustCompile(`^[a-f0-9]{16,64}$`)
	hostCapRe         = regexp.MustCompile(`^paw\.bridge\.[a-z0-9]+(?:\.[a-z0-9]+)*\.v[1-9][0-9]*$`)
	hostPkgNameRe     = regexp.MustCompile(`^(?:@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*$`)
	hostSafeRelRe     = regexp.MustCompile(`^[A-Za-z0-9._/-]+$`)
	hostHex64Re       = regexp.MustCompile(`^[0-9a-f]{64}$`)
	hostAllowedPlat   = []string{"macos-arm64", "macos-x64", "windows-x64", "linux-x64"}
	hostAllowedTrust  = []string{"official", "verified", "community"}
	hostAllowedCat    = []string{"输入法", "效率", "开发", "创作", "生活", "其他"}
	hostAllowedAct    = strings.Fields("type greet jump stretch lick belly snack petting nap chase think say thinking working waiting success error clear ask")
)

type hostPublisherInfo struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	KeyID string `json:"keyId"`
}

type hostBridgePermissions struct {
	Events             []string `json:"events"`
	Ask                bool     `json:"ask"`
	Session            bool     `json:"session"`
	MCP                bool     `json:"mcp"`
	RateLimitPerMinute *int     `json:"rateLimitPerMinute,omitempty"`
}

type hostEntrySpec struct {
	PackageName         string   `json:"packageName"`
	SupportsRestartless *bool    `json:"supportsRestartless,omitempty"`
	PersistentDataPaths []string `json:"persistentDataPaths,omitempty"`
}

type hostEventRule struct {
	Event         string `json:"event"`
	Label         string `json:"label"`
	DefaultAction string `json:"defaultAction"`
	Mutable       *bool  `json:"mutable,omitempty"`
}

type hostPayloadDigest struct {
	Algorithm  string            `json:"algorithm"`
	TreeSHA256 string            `json:"treeSha256"`
	FileCount  int               `json:"fileCount"`
	TotalBytes int               `json:"totalBytes"`
	Files      map[string]string `json:"files"`
}

type hostManifest struct {
	Schema             int                   `json:"schema"`
	Kind               string                `json:"kind"`
	ID                 string                `json:"id"`
	Version            string                `json:"version"`
	Host               string                `json:"host"`
	Publisher          hostPublisherInfo     `json:"publisher"`
	Name               string                `json:"name"`
	Summary            string                `json:"summary"`
	Category           string                `json:"category,omitempty"`
	Homepage           string                `json:"homepage,omitempty"`
	Platforms          []string              `json:"platforms"`
	MinAdapterVersion  *int                  `json:"minAdapterVersion,omitempty"`
	BridgeCapabilities []string              `json:"bridgeCapabilities"`
	BridgePermissions  hostBridgePermissions `json:"bridgePermissions"`
	HostEntry          hostEntrySpec         `json:"hostEntry"`
	Events             []hostEventRule       `json:"events,omitempty"`
	PayloadDigest      hostPayloadDigest     `json:"payloadDigest"`
}

type hostCatalogPublisher struct {
	ID               string `json:"id"`
	Name             string `json:"name"`
	KeyID            string `json:"keyId"`
	PublicKey        string `json:"publicKey"`
	RotatedFromKeyID string `json:"rotatedFromKeyId,omitempty"`
	RotationProof    string `json:"rotationProof,omitempty"`
}

type hostCatalogConstraints struct {
	Engines          map[string]string `json:"engines,omitempty"`
	PeerDependencies map[string]string `json:"peerDependencies,omitempty"`
}

type hostCatalogEntry struct {
	ID                 string                  `json:"id"`
	Host               string                  `json:"host"`
	Version            string                  `json:"version"`
	Name               string                  `json:"name"`
	Summary            string                  `json:"summary"`
	Category           string                  `json:"category,omitempty"`
	PublisherID        string                  `json:"publisherId"`
	PublisherKeyID     string                  `json:"publisherKeyId"`
	Platforms          []string                `json:"platforms"`
	MinAdapterVersion  *int                    `json:"minAdapterVersion,omitempty"`
	BridgeCapabilities []string                `json:"bridgeCapabilities"`
	BridgePermissions  hostBridgePermissions   `json:"bridgePermissions"`
	HostPackageName    string                  `json:"hostPackageName"`
	HostConstraints    *hostCatalogConstraints `json:"hostConstraints,omitempty"`
	PackagePath        string                  `json:"packagePath"`
	DownloadURL        string                  `json:"downloadUrl,omitempty"`
	SHA256             string                  `json:"sha256"`
	Size               int                     `json:"size"`
	ManifestSHA256     string                  `json:"manifestSha256"`
	TrustLevel         string                  `json:"trustLevel,omitempty"`
}

type hostRevocation struct {
	PluginID       string `json:"pluginId,omitempty"`
	Host           string `json:"host,omitempty"`
	Version        string `json:"version,omitempty"`
	PublisherKeyID string `json:"publisherKeyId,omitempty"`
	Reason         string `json:"reason"`
	RevokedAt      string `json:"revokedAt"`
}

type hostCatalogSignature struct {
	Algorithm string `json:"algorithm"`
	KeyID     string `json:"keyId"`
	PublicKey string `json:"publicKey"`
	Signature string `json:"signature"`
}

type hostCatalog struct {
	Schema      int                    `json:"schema"`
	CatalogID   string                 `json:"catalogId"`
	Revision    int                    `json:"revision"`
	PublishedAt string                 `json:"publishedAt"`
	ExpiresAt   string                 `json:"expiresAt"`
	TrustLevel  string                 `json:"trustLevel,omitempty"`
	Publishers  []hostCatalogPublisher `json:"publishers"`
	Plugins     []hostCatalogEntry     `json:"plugins"`
	Revoked     []hostRevocation       `json:"revoked"`
	Signature   *hostCatalogSignature  `json:"signature,omitempty"`
}

type hostCompatEnv struct {
	Platform                    string         `json:"platform"`
	AdapterVersions             map[string]int `json:"adapterVersions"`
	SupportedBridgeCapabilities []string       `json:"supportedBridgeCapabilities"`
	HostNodeVersion             string         `json:"hostNodeVersion,omitempty"`
}

type hostCompatResult struct {
	Compatible      bool
	MissingProvider string
	Reasons         []string
}

type hostPermSnapshot struct {
	MinAdapterVersion  int                   `json:"minAdapterVersion"`
	BridgeCapabilities []string              `json:"bridgeCapabilities"`
	BridgePermissions  hostBridgePermissions `json:"bridgePermissions"`
}

type hostPermissionDiff struct {
	AddedCapabilities      []string
	RemovedCapabilities    []string
	AddedEvents            []string
	RemovedEvents          []string
	AskExpanded            bool
	SessionExpanded        bool
	MCPExpanded            bool
	RateLimitExpanded      bool
	AdapterVersionExpanded bool
	RequiresReapproval     bool
	AutoUpdateAllowed      bool
}

func hostSHA256Hex(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

func hostKeyIDForPublicKey(pubB64 string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(pubB64)
	if err != nil || len(raw) != ed25519.PublicKeySize {
		return "", errors.New("invalid ed25519 public key")
	}
	return hostSHA256Hex(raw)[:32], nil
}

func hostVerifyEd25519(pubB64 string, msg []byte, sigB64 string) bool {
	pub, err := base64.StdEncoding.DecodeString(pubB64)
	if err != nil || len(pub) != ed25519.PublicKeySize {
		return false
	}
	sig, err := base64.StdEncoding.DecodeString(sigB64)
	if err != nil || len(sig) != ed25519.SignatureSize {
		return false
	}
	return ed25519.Verify(ed25519.PublicKey(pub), msg, sig)
}

func hostPayloadTreeSHA256(files map[string]string) string {
	keys := make([]string, 0, len(files))
	for k := range files {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var buf bytes.Buffer
	for _, k := range keys {
		buf.WriteString(k)
		buf.WriteByte(0)
		buf.WriteString(files[k])
		buf.WriteByte('\n')
	}
	return hostSHA256Hex(buf.Bytes())
}

func hostCanonicalJSON(v any) ([]byte, error) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(v); err != nil {
		return nil, err
	}
	out := buf.Bytes()
	if len(out) > 0 && out[len(out)-1] == '\n' {
		out = out[:len(out)-1]
	}
	return out, nil
}

func hostCatalogSigningMessage(rawObj map[string]any) ([]byte, error) {
	unsigned := make(map[string]any, len(rawObj))
	for k, v := range rawObj {
		if k == "signature" {
			continue
		}
		unsigned[k] = v
	}
	canon, err := hostCanonicalJSON(unsigned)
	if err != nil {
		return nil, err
	}
	return []byte("pawside-host-catalog-v1\n" + hostSHA256Hex(canon)), nil
}

func hostRotationSigningMessage(publisherID, oldKeyID, newKeyID, newPubB64 string) []byte {
	return []byte(fmt.Sprintf("pawside-key-rotation-v1\n%s\n%s\n%s\n%s", publisherID, oldKeyID, newKeyID, newPubB64))
}

func hostSafeRelPath(p string) bool {
	return p != "" && !strings.HasPrefix(p, "/") && !strings.Contains(p, "..") &&
		!strings.Contains(p, "\\") && hostSafeRelRe.MatchString(p)
}

func validateHostManifest(m hostManifest) error {
	if m.Schema != 1 || m.Kind != "host" {
		return errors.New("invalid host manifest schema/kind")
	}
	if len(m.ID) > 64 || strings.HasPrefix(m.ID, "paw.") || strings.Contains(m.ID, "..") ||
		!strings.Contains(m.ID, ".") || strings.HasSuffix(m.ID, ".") || m.ID == "studio.codex" ||
		!keyPattern.MatchString(m.ID) {
		return errors.New("invalid host plugin id")
	}
	if !semver.MatchString(m.Version) || !hostNameRe.MatchString(m.Host) {
		return errors.New("invalid version or host")
	}
	if !hostPublisherIDRe.MatchString(m.Publisher.ID) || !lineOK(m.Publisher.Name, 40) || !hostKeyIDRe.MatchString(m.Publisher.KeyID) {
		return errors.New("invalid publisher")
	}
	if !lineOK(m.Name, 36) || strings.EqualFold(m.Name, "codex") || strings.EqualFold(m.Name, "codex 搭子") || !lineOK(m.Summary, 140) {
		return errors.New("invalid name or summary")
	}
	if m.Category != "" && !slices.Contains(hostAllowedCat, m.Category) {
		return errors.New("invalid category")
	}
	if m.Homepage != "" && (!strings.HasPrefix(m.Homepage, "https://") || len(m.Homepage) > 240) {
		return errors.New("invalid homepage")
	}
	if len(m.Platforms) == 0 || len(m.Platforms) > 4 {
		return errors.New("invalid platforms")
	}
	seenPlat := map[string]bool{}
	for _, p := range m.Platforms {
		if !slices.Contains(hostAllowedPlat, p) || seenPlat[p] {
			return errors.New("invalid or duplicate platform")
		}
		seenPlat[p] = true
	}
	if m.MinAdapterVersion != nil && (*m.MinAdapterVersion < 1 || *m.MinAdapterVersion > 999) {
		return errors.New("invalid minAdapterVersion")
	}
	if len(m.BridgeCapabilities) > 16 {
		return errors.New("too many bridgeCapabilities")
	}
	capSet := map[string]bool{}
	hasCapPrefix := func(prefix string) bool {
		for c := range capSet {
			if strings.HasPrefix(c, prefix) {
				return true
			}
		}
		return false
	}
	for _, c := range m.BridgeCapabilities {
		if !hostCapRe.MatchString(c) || capSet[c] {
			return errors.New("invalid or duplicate capability")
		}
		capSet[c] = true
	}

	perms := m.BridgePermissions
	if len(perms.Events) > 32 {
		return errors.New("too many events")
	}
	allowedEv := map[string]bool{}
	for _, ev := range perms.Events {
		if len(ev) > 48 || strings.Contains(ev, "..") || !keyPattern.MatchString(ev) || allowedEv[ev] {
			return errors.New("invalid or duplicate permission event")
		}
		allowedEv[ev] = true
	}
	if perms.RateLimitPerMinute != nil && (*perms.RateLimitPerMinute < 1 || *perms.RateLimitPerMinute > 600) {
		return errors.New("invalid rateLimitPerMinute")
	}
	if len(perms.Events) > 0 && !hasCapPrefix("paw.bridge.events.v") {
		return errors.New("missing events capability")
	}
	if perms.Ask && !hasCapPrefix("paw.bridge.ask.v") {
		return errors.New("missing ask capability")
	}
	if perms.Session && !hasCapPrefix("paw.bridge.session.v") {
		return errors.New("missing session capability")
	}
	if perms.MCP && !hasCapPrefix("paw.bridge.mcp.v") {
		return errors.New("missing mcp capability")
	}

	if len(m.HostEntry.PackageName) == 0 || len(m.HostEntry.PackageName) > 120 || !hostPkgNameRe.MatchString(m.HostEntry.PackageName) {
		return errors.New("invalid hostEntry.packageName")
	}
	if len(m.HostEntry.PersistentDataPaths) > 16 {
		return errors.New("too many persistentDataPaths")
	}
	seenPaths := map[string]bool{}
	for _, p := range m.HostEntry.PersistentDataPaths {
		if len(p) > 120 || !hostSafeRelPath(p) || seenPaths[p] {
			return errors.New("invalid persistentDataPath")
		}
		seenPaths[p] = true
	}

	if len(m.Events) > 32 {
		return errors.New("too many event rules")
	}
	seenEv := map[string]bool{}
	for _, r := range m.Events {
		if seenEv[r.Event] || !allowedEv[r.Event] || !lineOK(r.Label, 24) || !slices.Contains(hostAllowedAct, r.DefaultAction) {
			return errors.New("invalid event rule")
		}
		seenEv[r.Event] = true
	}

	pd := m.PayloadDigest
	if pd.Algorithm != "sha256" || !hostHex64Re.MatchString(pd.TreeSHA256) ||
		pd.FileCount < 1 || pd.FileCount > hostMaxFiles ||
		pd.TotalBytes < 1 || pd.TotalBytes > hostMaxPackageBytes ||
		len(pd.Files) != pd.FileCount {
		return errors.New("invalid payloadDigest")
	}
	for rel, digest := range pd.Files {
		if !hostSafeRelPath(rel) || !hostHex64Re.MatchString(digest) {
			return errors.New("invalid payloadDigest file entry")
		}
	}
	if hostPayloadTreeSHA256(pd.Files) != pd.TreeSHA256 {
		return errors.New("payloadDigest treeSha256 mismatch")
	}
	return nil
}

func diffHostPermissions(oldSnap, newSnap hostPermSnapshot) hostPermissionDiff {
	setOf := func(items []string) map[string]bool {
		m := make(map[string]bool, len(items))
		for _, s := range items {
			m[s] = true
		}
		return m
	}
	diffSet := func(a, b map[string]bool) []string {
		var out []string
		for k := range a {
			if !b[k] {
				out = append(out, k)
			}
		}
		sort.Strings(out)
		return out
	}
	oldCaps, newCaps := setOf(oldSnap.BridgeCapabilities), setOf(newSnap.BridgeCapabilities)
	oldEv, newEv := setOf(oldSnap.BridgePermissions.Events), setOf(newSnap.BridgePermissions.Events)
	addedCaps := diffSet(newCaps, oldCaps)
	removedCaps := diffSet(oldCaps, newCaps)
	addedEv := diffSet(newEv, oldEv)
	removedEv := diffSet(oldEv, newEv)

	askExp := newSnap.BridgePermissions.Ask && !oldSnap.BridgePermissions.Ask
	sessExp := newSnap.BridgePermissions.Session && !oldSnap.BridgePermissions.Session
	mcpExp := newSnap.BridgePermissions.MCP && !oldSnap.BridgePermissions.MCP

	oldRL := 60
	if oldSnap.BridgePermissions.RateLimitPerMinute != nil {
		oldRL = *oldSnap.BridgePermissions.RateLimitPerMinute
	}
	newRL := 60
	if newSnap.BridgePermissions.RateLimitPerMinute != nil {
		newRL = *newSnap.BridgePermissions.RateLimitPerMinute
	}
	rlExp := newRL > oldRL

	oldMin := oldSnap.MinAdapterVersion
	if oldMin == 0 {
		oldMin = 1
	}
	newMin := newSnap.MinAdapterVersion
	if newMin == 0 {
		newMin = 1
	}
	adapterExp := newMin > oldMin

	reapprove := len(addedCaps) > 0 || len(addedEv) > 0 || askExp || sessExp || mcpExp || rlExp || adapterExp
	return hostPermissionDiff{
		AddedCapabilities:      addedCaps,
		RemovedCapabilities:    removedCaps,
		AddedEvents:            addedEv,
		RemovedEvents:          removedEv,
		AskExpanded:            askExp,
		SessionExpanded:        sessExp,
		MCPExpanded:            mcpExp,
		RateLimitExpanded:      rlExp,
		AdapterVersionExpanded: adapterExp,
		RequiresReapproval:     reapprove,
		AutoUpdateAllowed:      !reapprove,
	}
}

func parseSemverTuple(raw string) ([3]int, bool) {
	raw = strings.TrimPrefix(strings.TrimSpace(raw), "v")
	if !semver.MatchString(raw) {
		return [3]int{}, false
	}
	parts := strings.Split(raw, ".")
	var out [3]int
	for i := 0; i < 3; i++ {
		n, err := strconv.Atoi(parts[i])
		if err != nil {
			return [3]int{}, false
		}
		out[i] = n
	}
	return out, true
}

func parseSimpleMinConstraint(raw string) ([3]int, bool) {
	s := strings.TrimSpace(raw)
	if !strings.HasPrefix(s, ">=") {
		return [3]int{}, false
	}
	rest := strings.TrimSpace(strings.TrimPrefix(s, ">="))
	parts := strings.Split(rest, ".")
	if len(parts) < 1 || len(parts) > 3 {
		return [3]int{}, false
	}
	var out [3]int
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil {
			return [3]int{}, false
		}
		out[i] = n
	}
	return out, true
}

func semverLess(a, b [3]int) bool {
	for i := 0; i < 3; i++ {
		if a[i] != b[i] {
			return a[i] < b[i]
		}
	}
	return false
}

func evaluateHostStage1Compat(e hostCatalogEntry, env hostCompatEnv) hostCompatResult {
	var provider string
	var reasons []string
	fail := func(who, msg string) {
		if provider == "" {
			provider = who
		}
		reasons = append(reasons, msg)
	}
	if !slices.Contains(e.Platforms, env.Platform) {
		fail("installer", "unsupported platform "+env.Platform)
	}
	minAdapter := 1
	if e.MinAdapterVersion != nil {
		minAdapter = *e.MinAdapterVersion
	}
	if avail, ok := env.AdapterVersions[e.Host]; !ok || avail < minAdapter {
		fail("installer", fmt.Sprintf("missing or outdated %s adapter", e.Host))
	}
	for _, c := range e.BridgeCapabilities {
		if !slices.Contains(env.SupportedBridgeCapabilities, c) {
			fail("paw", "missing capability "+c)
		}
	}
	if e.HostConstraints != nil && e.HostConstraints.Engines != nil && env.HostNodeVersion != "" {
		if reqStr, ok := e.HostConstraints.Engines["node"]; ok {
			reqT, ok1 := parseSimpleMinConstraint(reqStr)
			curT, ok2 := parseSemverTuple(env.HostNodeVersion)
			if ok1 && ok2 && semverLess(curT, reqT) {
				fail("host", "host node version too old")
			}
		}
	}
	return hostCompatResult{
		Compatible:      len(reasons) == 0,
		MissingProvider: provider,
		Reasons:         reasons,
	}
}

func validateHostCatalog(data []byte, pinnedPublicKey string, minRevision int, now *time.Time) (hostCatalog, error) {
	if len(data) == 0 || len(data) > hostMaxCatalogBytes {
		return hostCatalog{}, errors.New("catalog size out of bounds")
	}
	var rawObj map[string]any
	if err := json.Unmarshal(data, &rawObj); err != nil {
		return hostCatalog{}, err
	}
	var cat hostCatalog
	if err := json.Unmarshal(data, &cat); err != nil {
		return hostCatalog{}, err
	}
	if cat.Schema != 1 || !hostPublisherIDRe.MatchString(cat.CatalogID) || cat.Revision < 1 {
		return hostCatalog{}, errors.New("invalid catalog header")
	}
	if cat.Revision < minRevision {
		return hostCatalog{}, errors.New("catalog revision downgrade rejected")
	}
	pubAt, err := time.Parse(time.RFC3339, cat.PublishedAt)
	if err != nil {
		return hostCatalog{}, err
	}
	expAt, err := time.Parse(time.RFC3339, cat.ExpiresAt)
	if err != nil || !expAt.After(pubAt) {
		return hostCatalog{}, errors.New("invalid catalog expiration window")
	}
	if now != nil && !expAt.After(*now) {
		return hostCatalog{}, errors.New("catalog snapshot expired")
	}
	if cat.TrustLevel != "" && !slices.Contains(hostAllowedTrust, cat.TrustLevel) {
		return hostCatalog{}, errors.New("invalid trustLevel")
	}
	if cat.Signature != nil {
		sig := cat.Signature
		if sig.Algorithm != "ed25519" {
			return hostCatalog{}, errors.New("unsupported catalog signature algorithm")
		}
		kid, err := hostKeyIDForPublicKey(sig.PublicKey)
		if err != nil || kid != sig.KeyID {
			return hostCatalog{}, errors.New("catalog signature keyId mismatch")
		}
		if pinnedPublicKey != "" && sig.PublicKey != pinnedPublicKey {
			return hostCatalog{}, errors.New("catalog public key does not match pinned root")
		}
		msg, err := hostCatalogSigningMessage(rawObj)
		if err != nil || !hostVerifyEd25519(sig.PublicKey, msg, sig.Signature) {
			return hostCatalog{}, errors.New("catalog ed25519 verification failed")
		}
	} else if pinnedPublicKey != "" {
		return hostCatalog{}, errors.New("pinned catalog requires signature")
	}

	pubByKey := map[string]hostCatalogPublisher{}
	for _, p := range cat.Publishers {
		kid, err := hostKeyIDForPublicKey(p.PublicKey)
		if err != nil || kid != p.KeyID || !hostPublisherIDRe.MatchString(p.ID) || !lineOK(p.Name, 40) {
			return hostCatalog{}, errors.New("invalid publisher record")
		}
		if _, dup := pubByKey[p.KeyID]; dup {
			return hostCatalog{}, errors.New("duplicate publisher keyId")
		}
		pubByKey[p.KeyID] = p
	}
	for _, p := range cat.Publishers {
		if p.RotatedFromKeyID != "" || p.RotationProof != "" {
			oldP, ok := pubByKey[p.RotatedFromKeyID]
			if !ok || oldP.ID != p.ID || p.RotationProof == "" {
				return hostCatalog{}, errors.New("invalid key rotation link")
			}
			msg := hostRotationSigningMessage(p.ID, oldP.KeyID, p.KeyID, p.PublicKey)
			if !hostVerifyEd25519(oldP.PublicKey, msg, p.RotationProof) {
				return hostCatalog{}, errors.New("invalid key rotation proof signature")
			}
		}
	}
	seen := map[string]bool{}
	for _, item := range cat.Plugins {
		k := item.Host + "/" + item.ID
		if seen[k] {
			return hostCatalog{}, errors.New("duplicate host plugin entry")
		}
		seen[k] = true
		pub, ok := pubByKey[item.PublisherKeyID]
		if !ok || pub.ID != item.PublisherID {
			return hostCatalog{}, errors.New("unknown publisherKeyId")
		}
		expectedPath := fmt.Sprintf("host-packages/%s/%s/%s.pawpkg", item.Host, item.ID, item.Version)
		if item.PackagePath != expectedPath || !semver.MatchString(item.Version) ||
			!hostHex64Re.MatchString(item.SHA256) || !hostHex64Re.MatchString(item.ManifestSHA256) ||
			item.Size < 1 || item.Size > hostMaxPackageBytes {
			return hostCatalog{}, errors.New("invalid catalog plugin entry")
		}
	}
	for _, rev := range cat.Revoked {
		if !lineOK(rev.Reason, 160) {
			return hostCatalog{}, errors.New("invalid revocation reason")
		}
		if _, err := time.Parse(time.RFC3339, rev.RevokedAt); err != nil {
			return hostCatalog{}, errors.New("invalid revocation timestamp")
		}
		if rev.PublisherKeyID == "" && (rev.PluginID == "" || rev.Host == "") {
			return hostCatalog{}, errors.New("incomplete revocation target")
		}
	}
	return cat, nil
}

func hostRevocationReason(cat hostCatalog, pluginID, host, version, publisherKeyID string) string {
	for _, rev := range cat.Revoked {
		if rev.PublisherKeyID != "" && rev.PublisherKeyID == publisherKeyID {
			return rev.Reason
		}
		if rev.PluginID == pluginID && rev.Host == host {
			if rev.Version == "" || rev.Version == version {
				return rev.Reason
			}
		}
	}
	return ""
}

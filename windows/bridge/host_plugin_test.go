package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestHostContractGoldenVectors(t *testing.T) {
	vectorPath := filepath.Join("..", "..", "plugin", "vectors", "host-contract.json")
	raw, err := os.ReadFile(vectorPath)
	if err != nil {
		t.Fatalf("read golden vectors: %v", err)
	}

	var doc struct {
		Schema  int `json:"schema"`
		Ed25519 []struct {
			Name          string `json:"name"`
			PublicKey     string `json:"publicKey"`
			ExpectedKeyID string `json:"expectedKeyId"`
			Message       string `json:"message"`
			Signature     string `json:"signature"`
			ExpectValid   bool   `json:"expectValid"`
		} `json:"ed25519"`
		Manifests []struct {
			Name        string       `json:"name"`
			Manifest    hostManifest `json:"manifest"`
			ExpectValid bool         `json:"expectValid"`
		} `json:"manifests"`
		PermissionDiffs []struct {
			Name                     string           `json:"name"`
			Old                      hostPermSnapshot `json:"old"`
			New                      hostPermSnapshot `json:"new"`
			ExpectRequiresReapproval bool             `json:"expectRequiresReapproval"`
			ExpectAutoUpdateAllowed  bool             `json:"expectAutoUpdateAllowed"`
		} `json:"permissionDiffs"`
		CompatStage1 []struct {
			Name                  string           `json:"name"`
			Entry                 hostCatalogEntry `json:"entry"`
			Env                   hostCompatEnv    `json:"env"`
			ExpectCompatible      bool             `json:"expectCompatible"`
			ExpectMissingProvider string           `json:"expectMissingProvider"`
		} `json:"compatStage1"`
		Catalogs []struct {
			Name            string          `json:"name"`
			Catalog         json.RawMessage `json:"catalog"`
			PinnedPublicKey string          `json:"pinnedPublicKey"`
			MinRevision     int             `json:"minRevision"`
			Now             string          `json:"now"`
			ExpectValid     bool            `json:"expectValid"`
			CheckRevoked    *struct {
				PluginID       string `json:"pluginId"`
				Host           string `json:"host"`
				Version        string `json:"version"`
				PublisherKeyID string `json:"publisherKeyId"`
				ExpectRevoked  bool   `json:"expectRevoked"`
			} `json:"checkRevoked"`
		} `json:"catalogs"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatalf("decode golden vectors: %v", err)
	}
	if doc.Schema != 1 {
		t.Fatalf("unexpected vector schema %d", doc.Schema)
	}

	for _, tc := range doc.Ed25519 {
		ok := hostVerifyEd25519(tc.PublicKey, []byte(tc.Message), tc.Signature)
		if ok != tc.ExpectValid {
			t.Errorf("ed25519 %s: got %v, want %v", tc.Name, ok, tc.ExpectValid)
		}
		if tc.ExpectedKeyID != "" {
			kid, err := hostKeyIDForPublicKey(tc.PublicKey)
			if err != nil || kid != tc.ExpectedKeyID {
				t.Errorf("keyId %s: got %q (%v), want %q", tc.Name, kid, err, tc.ExpectedKeyID)
			}
		}
	}

	for _, tc := range doc.Manifests {
		ok := validateHostManifest(tc.Manifest) == nil
		if ok != tc.ExpectValid {
			t.Errorf("manifest %s: got %v, want %v", tc.Name, ok, tc.ExpectValid)
		}
	}

	for _, tc := range doc.PermissionDiffs {
		diff := diffHostPermissions(tc.Old, tc.New)
		if diff.RequiresReapproval != tc.ExpectRequiresReapproval || diff.AutoUpdateAllowed != tc.ExpectAutoUpdateAllowed {
			t.Errorf("permDiff %s: got reapprove=%v auto=%v, want reapprove=%v auto=%v",
				tc.Name, diff.RequiresReapproval, diff.AutoUpdateAllowed,
				tc.ExpectRequiresReapproval, tc.ExpectAutoUpdateAllowed)
		}
	}

	for _, tc := range doc.CompatStage1 {
		res := evaluateHostStage1Compat(tc.Entry, tc.Env)
		if res.Compatible != tc.ExpectCompatible || res.MissingProvider != tc.ExpectMissingProvider {
			t.Errorf("compat %s: got (%v,%q), want (%v,%q)",
				tc.Name, res.Compatible, res.MissingProvider,
				tc.ExpectCompatible, tc.ExpectMissingProvider)
		}
	}

	for _, tc := range doc.Catalogs {
		var nowPtr *time.Time
		if tc.Now != "" {
			parsed, err := time.Parse(time.RFC3339, tc.Now)
			if err != nil {
				t.Fatalf("parse now %s: %v", tc.Now, err)
			}
			nowPtr = &parsed
		}
		cat, err := validateHostCatalog(tc.Catalog, tc.PinnedPublicKey, tc.MinRevision, nowPtr)
		ok := err == nil
		if ok != tc.ExpectValid {
			t.Errorf("catalog %s: got %v (%v), want %v", tc.Name, ok, err, tc.ExpectValid)
			continue
		}
		if ok && tc.CheckRevoked != nil {
			chk := tc.CheckRevoked
			rev := hostRevocationReason(cat, chk.PluginID, chk.Host, chk.Version, chk.PublisherKeyID) != ""
			if rev != chk.ExpectRevoked {
				t.Errorf("revoked %s: got %v, want %v", tc.Name, rev, chk.ExpectRevoked)
			}
		}
	}
}

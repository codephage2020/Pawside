#!/bin/bash
# Exercise the distribution gates without accessing a keychain or Apple.
set -euo pipefail
cd "$(dirname "$0")/.."
source macOS/package.sh
stage=$(mktemp -d "${TMPDIR:-/tmp}/paw-sign.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
trace="$stage/steps"
fingerprint=0123456789012345678901234567890123456789
name="Developer ID Application: Fixture (EXAMPLE000)"
PAW_DEVELOPER_ID=$name
PAW_NOTARY_PROFILE=fixture
PAW_LITE_STAGE_ONLY=0
response=Accepted
ambiguous=false
security() {
    echo "  1) $fingerprint \"$name\""
    echo "  2) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA \"Apple Development: Fixture\""
    if [[ "$ambiguous" == true ]]; then echo "  3) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB \"$name\""; fi
}
codesign() {
    echo "codesign $*" >> "$trace"
    if [[ "$1" == --display ]]; then
        printf 'flags=0x10000(runtime)\nAuthority=%s\nTimestamp=fixture\n' "$name"
    fi
}
hdiutil() { echo "hdiutil $*" >> "$trace"; }
xcrun() {
    echo "xcrun $*" >> "$trace"
    if [[ "$1" == notarytool ]]; then printf '{"id":"fixture","status":"%s"}\n' "$response"; fi
}

# A normal preview must remain local even when distribution variables exist.
paw_sign_code app
paw_sign_image disk
[[ "$(cat "$trace")" == "codesign --force --sign - app" ]]
if (PAW_DEVELOPER_ID="Apple Development: Fixture" paw_distribution_setup --developer-id) 2>/dev/null; then exit 1; fi
if (ambiguous=true paw_distribution_setup --developer-id) 2>/dev/null; then exit 1; fi
if (PAW_NOTARY_PROFILE="" paw_distribution_setup --notarize) 2>/dev/null; then exit 1; fi
if (PAW_LITE_STAGE_ONLY=1 paw_distribution_setup --notarize) 2>/dev/null; then exit 1; fi

paw_distribution_setup --developer-id
[[ "$paw_sign_id" == "$fingerprint" ]]
paw_sign_code cli
paw_sign_code app
paw_sign_image disk
grep -q -- "--options runtime --timestamp --sign $fingerprint cli" "$trace"
grep -q -- "--options runtime --timestamp --sign $fingerprint app" "$trace"
grep -q -- "--timestamp --sign $fingerprint disk" "$trace"
! grep -q notarytool "$trace" || exit 1

PAW_DEVELOPER_ID=$fingerprint
paw_distribution_setup --notarize
if (response=Invalid paw_sign_image disk) 2>/dev/null; then exit 1; fi
! grep -q 'xcrun stapler' "$trace" || exit 1
: > "$trace"
paw_sign_image disk
grep -q 'notarytool submit disk --keychain-profile fixture --wait' "$trace"
[[ "$(tail -3 "$trace")" == "$(printf '%s\n' 'xcrun stapler staple disk' 'xcrun stapler validate disk' 'codesign --verify --strict --verbose disk')" ]]
echo 'Signing gates OK · default ad hoc, unique Developer ID, hardened app + CLI, simulated rejection, acceptance and stapling'

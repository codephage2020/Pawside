#!/bin/bash
# Run from the repository root. Only unpack the x64 runtime and SDK headers.
set -euo pipefail
source windows/build/tools.sh
version=1.0.4443.33
digest=a570cb0767db31c525040c4f889aa32cedbd71ff92d5fc2e0e98b85f9530d44b
cache=.desktop-build/webview2
icons=.desktop-build/win-icons
mkdir -p "$cache" "$icons"
archive="$cache/microsoft.web.webview2.$version.nupkg"
if [[ -n ${PAWSIDE_SDK_CACHE:-} && -f "$PAWSIDE_SDK_CACHE/${archive##*/}" ]]; then
    cp "$PAWSIDE_SDK_CACHE/${archive##*/}" "$archive"
fi
if [[ ! -f "$archive" ]]; then
    temporary=$(mktemp "$cache/download.XXXXXXXX")
    trap 'rm -f "$temporary"' EXIT
    curl -fLsS --proto '=https' --retry 3 --max-time 180 \
        "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$version/microsoft.web.webview2.$version.nupkg" \
        -o "$temporary"
    printf '%s  %s\n' "$digest" "$temporary" | "${sha_cmd[@]}" -c -
    mv "$temporary" "$archive"
fi
printf '%s  %s\n' "$digest" "$archive" | "${sha_cmd[@]}" -c -
unzip -qo "$archive" 'build/native/include/*' 'build/native/x64/WebView2Loader.dll' -d "$cache/sdk"
if [[ ${OS:-} == Windows_NT ]]; then
    "${python_cmd[@]}" -IB windows/build/assets.py
    exit 0
fi
for i in 16 32 64 128 256; do
    name="icon_${i}x${i}.png"
    if [[ "$i" == 64 ]]; then name='icon_32x32@2x.png'; fi
    sips -z "$i" "$i" work/icon.png --out "$icons/$name" >/dev/null
done

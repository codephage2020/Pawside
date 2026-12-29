#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source windows/build/tools.sh
export ZIG_LOCAL_CACHE_DIR="${ZIG_LOCAL_CACHE_DIR:-$PWD/.desktop-build/zig-cache}"
if [[ ${OS:-} == Windows_NT ]]; then
    ZIG_LOCAL_CACHE_DIR=$(cygpath -m "$ZIG_LOCAL_CACHE_DIR")
fi
ZIG="${ZIG:-zig}"
bash windows/build/prepare.sh
D=windows/build
if [[ ${OS:-} == Windows_NT ]] && { [[ ${GITHUB_ACTIONS:-} == true ]] || ! command -v go >/dev/null; }; then
    archive=.desktop-build/go1.27.5.windows-amd64.zip
    if [[ ! -f "$archive" ]]; then
        [[ ${GITHUB_ACTIONS:-} != true ]] || { echo "Missing verified Go SDK artifact" >&2; exit 1; }
        curl -fLsS --proto '=https' --retry 3 --max-time 240 \
            "https://go.dev/dl/go1.27.5.windows-amd64.zip" -o "$archive"
    fi
    printf '%s  %s\n' d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847 "$archive" | "${sha_cmd[@]}" -c -
    unzip -qo "$archive" -d .desktop-build/toolchain
    export PATH="$PWD/.desktop-build/toolchain/go/bin:$PATH"
fi
(
    cd windows/bridge
    go test -count=1 -v ./...
    export GOOS=windows GOARCH=amd64 CGO_ENABLED=0
    go build -trimpath -ldflags '-s -w' -o ../build/paw.exe .
    if [[ -n "${PAW_PORTABLE_EXE:-}" ]]; then
        go build -trimpath -ldflags '-s -w -X main.profile=PawTrioGlass' -o ../build/paw-glass.exe .
    fi
)
WV2_INC=.desktop-build/webview2/sdk/build/native/include
WV2_SHIM=.desktop-build/webview2/shim
WV2_DLL=.desktop-build/webview2/sdk/build/native/x64/WebView2Loader.dll

if [[ ! -f "$WV2_INC/WebView2.h" || ! -f "$WV2_DLL" ]]; then
    echo "缺少 WebView2 SDK ($WV2_INC / $WV2_DLL)" >&2
    exit 1
fi

mkdir -p "$WV2_SHIM"
cat > "$WV2_SHIM/EventToken.h" <<'H'
#pragma once
typedef struct EventRegistrationToken { long long value; } EventRegistrationToken;
H

cp -f "$WV2_DLL" "$D/WebView2Loader.dll"

"$ZIG" c++ -target x86_64-windows-gnu -O2 -std=c++17 -c work/Fetch.cpp -o "$D/Fetch.o"
if [[ ${OS:-} != Windows_NT ]]; then
    "${python_cmd[@]}" -I "$D/assets.py"
fi
"${python_cmd[@]}" -I "$D/resources.py"
compile_windows_app() {
    local output="$1"
    shift
    "$ZIG" c++ -target x86_64-windows-gnu -std=c++17 -O2 -s -municode -Wl,--subsystem,windows \
      -I"$WV2_SHIM" -I"$WV2_INC" "$@" \
      windows/src/main.cpp voice/Voice.cpp "$D/Fetch.o" "$D/trio.res" \
      -lgdi32 -luser32 -lshell32 -lwinmm -ladvapi32 -lole32 -lwindowscodecs -luuid -lcomdlg32 -lcomctl32 -lshlwapi -lcrypt32 \
      -o "$output"
    file "$output"
}

compile_windows_app "$D/PawTrio.exe"
if [[ -n "${PAW_PORTABLE_EXE:-}" ]]; then
    if [[ "$PAW_PORTABLE_EXE" -ef "$D/PawTrio.exe" ]]; then
        echo "安装版和便携版需要各自的输出路径。" >&2
        exit 1
    fi
    compile_windows_app "$PAW_PORTABLE_EXE" -DPAW_GLASS_PORTABLE=1
fi
ls -lh "$D/PawTrio.exe" "$D/WebView2Loader.dll"

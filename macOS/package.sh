#!/bin/bash
set -euo pipefail

# Resolve resources relative to the script, and user-supplied output paths
# relative to the caller. Keep every intermediate inside one disposable folder.
paw_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)

paw_fail() {
    printf '爪爪构建失败 · %s\n' "$*" >&2
    exit 1
}

paw_lite_prepare() {
    mkdir -p "$1"
    output=$(cd "$1" && pwd -P)
    stage=$(mktemp -d "$output/.paw-lite-build.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    app="$stage/爪爪.app"
    base="$app/Contents"
    mkdir -p "$base/MacOS" "$base/Resources/Voices" "$base/Resources/Portraits"
}

paw_lite_compile() {
    local target="arm64-apple-macosx14.0" icons="$stage/PawTrio.iconset" i
    local flags=(-target "$target" -O -file-prefix-map "$paw_root=." -import-objc-header voice/Voice.h)
    cd "$paw_root"
    cp -X macOS/Info.plist "$base/Info.plist"
    plutil -lint "$base/Info.plist"

    cp -X voice/Sounds/{bai,liu,fan}.wav "$base/Resources/Voices/"
    cp -X work/Portraits/{bai,fan,liu}{,-between,-flow,-hunt,-motion,-paw}.png \
          work/Portraits/bai-{back,side}-sleep.png "$base/Resources/Portraits/"
    cp -X work/Meadow/{Day,Night}.png "$base/Resources/"

    clang++ -target "$target" -O3 -std=c++17 -c work/Fetch.cpp -o "$stage/Fetch.o"
    clang++ -target "$target" -O3 -std=c++17 -c voice/Voice.cpp -o "$stage/Voice.o"
    swiftc "${flags[@]}" macOS/Sources/*.swift voice/VoicePanel.swift voice/Voices.swift "$stage/Voice.o" "$stage/Fetch.o" -lc++ -o "$base/MacOS/PawTrio"

    mkdir "$icons"
    for i in 16 32 128 256 512; do
        sips -z "$i" "$i" work/icon.png --out "$icons/icon_${i}x${i}.png" >/dev/null
        sips -z "$((2*i))" "$((2*i))" work/icon.png --out "$icons/icon_${i}x${i}@2x.png" >/dev/null
    done
    iconutil -c icns "$icons" -o "$base/Resources/PawTrio.icns"

    codesign --force --sign - "$app"
}

paw_lite_verify() {
    codesign --verify --deep --strict --verbose "$app"
    [[ $(lipo -archs "$base/MacOS/PawTrio") == arm64 ]] || paw_fail "主程序需要 arm64 架构"
    [[ "$(xcrun vtool -show-build "$base/MacOS/PawTrio" | awk '$1 == "minos" {print $2}')" == 14.0 ]] ||
        paw_fail "主程序最低系统版本应为 macOS 14.0"

    # 资源只允许三只内置伙伴、草坪与图标。
    local actual expected
    actual=$(cd "$base/Resources" && find . -type f | LC_ALL=C sort)
    expected=$(printf '%s\n' \
        ./PawTrio.icns ./Day.png ./Night.png \
        ./Voices/bai.wav ./Voices/fan.wav ./Voices/liu.wav \
        ./Portraits/bai-paw.png ./Portraits/liu-paw.png ./Portraits/fan-paw.png \
        ./Portraits/bai.png ./Portraits/bai-flow.png ./Portraits/bai-hunt.png ./Portraits/bai-motion.png \
        ./Portraits/bai-back-sleep.png ./Portraits/bai-side-sleep.png \
        ./Portraits/fan.png ./Portraits/fan-flow.png ./Portraits/fan-hunt.png ./Portraits/fan-motion.png \
        ./Portraits/liu.png ./Portraits/liu-flow.png ./Portraits/liu-hunt.png ./Portraits/liu-motion.png \
        ./Portraits/bai-between.png ./Portraits/liu-between.png ./Portraits/fan-between.png | LC_ALL=C sort)
    [[ "$actual" == "$expected" ]] || { printf '实际资源：\n%s\n' "$actual" >&2; paw_fail "精简版资源不符合预期"; }

    # Info.plist 不得含 AI 服务、URL Scheme、回放、联网或更新配置。
    for key in NSServices CFBundleURLTypes PawReplay PawServiceURL PawPrivacyURL PawModelNotice PawSupportEmail SUFeedURL SUPublicEDKey; do
        if plutil -extract "$key" raw "$base/Info.plist" >/dev/null 2>&1; then
            paw_fail "Info.plist 不应包含 $key"
        fi
    done
    [[ $(plutil -extract CFBundleIdentifier raw "$base/Info.plist") == local.pawtrio.bai66fantuan ]] ||
        paw_fail "应用标识不符合预期"

    # 主程序不得含 AI、订单、支付、自定义伙伴等对外功能标记。
    local forbidden='PawBridge|PawServiceURL|pawSendSelection|pawtrio://|PawCreatorWizard|PawAIHub|WeChatPayment|PawTextService|PawPetOverlay|OrderEngine|OrderService|PawArchive|PawInbox|Sparkle|PawReplay'
    if LC_ALL=C grep -aEq "$forbidden" "$base/MacOS/PawTrio"; then
        LC_ALL=C grep -aoE "$forbidden" "$base/MacOS/PawTrio" | sort -u >&2
        paw_fail "主程序含已移除功能标记"
    fi

    mkdir "$stage/smoke"
    CFFIXED_USER_HOME="$stage/smoke" TMPDIR="$stage/smoke/" python3 - "$base/MacOS/PawTrio" <<'PYTHON'
import os, subprocess, sys
from pathlib import Path

# Check the final signed bundle, including the native executable and artwork.
contents = Path(sys.argv[1]).parents[1]
local_paths = (os.fsencode(Path.home()) + b"/", os.fsencode(Path.cwd()) + b"/")
for path in contents.rglob("*"):
    if path.is_symlink():
        sys.exit("Unexpected link in app bundle: " + str(path.relative_to(contents)))
    if path.is_file():
        data = path.read_bytes()
        if any(prefix in data for prefix in local_paths):
            sys.exit("Local build path in " + str(path.relative_to(contents)))
print("App bundle contains no local build paths or symlinks", flush=True)

run = subprocess.run([sys.argv[1], "--check"], check=True, timeout=120, stdout=subprocess.PIPE, text=True)
print(run.stdout, end="")
for milestone in ("144 portrait frames + 36 extra poses for all three", "48/60 artwork and menu sync OK",
                  "Trio roster", "mouse passthrough, greeting and pause/resume OK"):
    if milestone not in run.stdout:
        sys.exit("Incomplete app check: " + milestone)
PYTHON
}

paw_lite_package() {
    local name="Pawside-macOS-arm64.dmg" volume="$stage/volume"
    mkdir "$volume"
    ditto "$app" "$volume/爪爪.app"
    ln -s /Applications "$volume/Applications"
    if diskutil image create from --help 2>&1 | grep -q -- '--volumeName'; then
        diskutil image create from --format UDZO --volumeName 爪爪 "$volume" "$stage/$name"
    else
        hdiutil create -format UDZO -fs APFS -volname 爪爪 -srcfolder "$volume" "$stage/$name"
    fi
    hdiutil verify "$stage/$name"
    local target="$output/$name"
    if [[ -e "$target" || -L "$target" ]]; then
        paw_fail "安装包已存在：$target"
    fi
    mv "$stage/$name" "$target"
    printf '精简版安装包已生成 · %s\n' "$target"
    shasum -a 256 "$target"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    paw_lite_prepare "${1:-$paw_root/.desktop-build/macOS}"
    paw_lite_compile
    paw_lite_verify
    if [[ "${PAW_LITE_STAGE_ONLY:-0}" == 0 ]]; then
        paw_lite_package
    fi
fi

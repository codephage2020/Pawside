#!/bin/bash
set -euo pipefail

# Resolve resources relative to the script, and user-supplied output paths
# relative to the caller. Keep every intermediate inside one disposable folder.
paw_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)

paw_fail() {
    printf '爪爪构建失败 · %s\n' "$*" >&2
    exit 1
}

paw_preview_prepare() {
    mkdir -p "$1"
    output=$(cd "$1" && pwd -P)
    stage=$(mktemp -d "$output/.paw-lite-build.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    app="$stage/爪爪.app"
    base="$app/Contents"
    mkdir -p "$base/MacOS" "$base/Resources/Voices" "$base/Resources/Portraits"
}

# Fixed list, shared by the copy step and the final bundle check.
bridge_files=(
    integrations/portable/{paw.js,index.html,pet.html,README.md}
    integrations/{README.md,PROTOCOL.md,SKILL.md,claude-code-hooks.json,codex-hooks.json,codex-desktop.json,mcp-config.json,hammerspoon-paw.lua}
    integrations/plugins/{README.md,writer.pawplugin,notes.pawplugin,terminal.pawplugin,preview.pawplugin,finder.pawplugin,reminders.pawplugin}
    plugin/{pawkit.py,schema.json,README.md,CONTRIBUTING.md}
    plugin/packages/studio.codex/1.0.0.pawplugin
)
bridge_resource() {
    case "$1" in
        integrations/*) echo "Integrations/${1#integrations/}" ;;
        plugin/packages/*) echo "studio.codex.pawplugin" ;;
        plugin/*) echo "Integrations/developer/${1#plugin/}" ;;
    esac
}

paw_preview_compile() {
    local target="arm64-apple-macosx14.0" icons="$stage/Pawside.iconset" i
    local flags=(-j 4 -target "$target" -O -file-prefix-map "$paw_root=." -import-objc-header voice/Voice.h)
    cd "$paw_root"
    cp -X macOS/Info.plist "$base/Info.plist"
    plutil -lint "$base/Info.plist"

    cp -X voice/Sounds/{bai,liu,fan}.wav "$base/Resources/Voices/"
    cp -X work/Portraits/{bai,fan,liu}{,-between,-flow,-hunt,-motion,-paw}.png \
          work/Portraits/bai-{back,side}-sleep.png "$base/Resources/Portraits/"
    cp -X work/Meadow/{Day,Night}.png "$base/Resources/"

    clang++ -target "$target" -O3 -std=c++17 -c work/Fetch.cpp -o "$stage/Fetch.o"
    clang++ -target "$target" -O3 -std=c++17 -c voice/Voice.cpp -o "$stage/Voice.o"
    swiftc "${flags[@]}" macOS/Sources/*.swift work/PawCursorArt.swift work/PawCursorSystem.swift \
        voice/VoicePanel.swift voice/Voices.swift "$stage/Voice.o" "$stage/Fetch.o" -lc++ -o "$base/MacOS/Pawside"

    local file
    mkdir -p "$base/Resources/Integrations/"{plugins,developer,portable}
    for file in "${bridge_files[@]}"; do
        cp -X "$file" "$base/Resources/$(bridge_resource "$file")"
    done
    swiftc -target "$target" -O -file-prefix-map "$paw_root=." tools/paw-cli/main.swift -o "$base/MacOS/paw"
    codesign --force --sign - "$base/MacOS/paw"

    mkdir "$icons"
    for i in 16 32 128 256 512; do
        sips -z "$i" "$i" work/icon.png --out "$icons/icon_${i}x${i}.png" >/dev/null
        sips -z "$((2*i))" "$((2*i))" work/icon.png --out "$icons/icon_${i}x${i}@2x.png" >/dev/null
    done
    iconutil -c icns "$icons" -o "$base/Resources/Pawside.icns"

    codesign --force --sign - "$app"
}

paw_preview_verify() {
    codesign --verify --deep --strict --verbose "$app"
    [[ $(lipo -archs "$base/MacOS/Pawside") == arm64 ]] || paw_fail "主程序需要 arm64 架构"
    [[ "$(xcrun vtool -show-build "$base/MacOS/Pawside" | awk '$1 == "minos" {print $2}')" == 14.0 ]] ||
        paw_fail "主程序最低系统版本应为 macOS 14.0"

    codesign --verify --strict "$base/MacOS/paw"
    [[ $(lipo -archs "$base/MacOS/paw") == arm64 ]] || paw_fail "互联工具架构错误"
    "$base/MacOS/paw" --version | grep -q '^paw ' || paw_fail "互联工具自检失败"
    # 仅随附三只伙伴、草坪、图标和上述互联文件。
    local actual expected
    actual=$(cd "$base/Resources" && find . -type f | LC_ALL=C sort)
    expected=$({
        local file
        for file in "${bridge_files[@]}"; do
            echo "./$(bridge_resource "$file")"
        done
        printf '%s\n' \
        ./Pawside.icns ./Day.png ./Night.png \
        ./Voices/bai.wav ./Voices/fan.wav ./Voices/liu.wav \
        ./Portraits/bai-paw.png ./Portraits/liu-paw.png ./Portraits/fan-paw.png \
        ./Portraits/bai.png ./Portraits/bai-flow.png ./Portraits/bai-hunt.png ./Portraits/bai-motion.png \
        ./Portraits/bai-back-sleep.png ./Portraits/bai-side-sleep.png \
        ./Portraits/fan.png ./Portraits/fan-flow.png ./Portraits/fan-hunt.png ./Portraits/fan-motion.png \
        ./Portraits/liu.png ./Portraits/liu-flow.png ./Portraits/liu-hunt.png ./Portraits/liu-motion.png \
        ./Portraits/bai-between.png ./Portraits/liu-between.png ./Portraits/fan-between.png
    } | LC_ALL=C sort)
    [[ "$actual" == "$expected" ]] || { printf '实际资源：\n%s\n' "$actual" >&2; paw_fail "免费预览版资源不符合预期"; }

    [[ $(plutil -extract NSServices.0.NSMessage raw "$base/Info.plist") == pawSendSelection &&
       $(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$base/Info.plist") == pawside &&
       $(plutil -extract CFBundleDocumentTypes.0.LSItemContentTypes.0 raw "$base/Info.plist") == local.pawtrio.plugin ]] ||
        paw_fail "互联入口缺失"
    for key in PawReplay PawServiceURL PawPrivacyURL PawModelNotice PawSupportEmail SUFeedURL SUPublicEDKey; do
        if plutil -extract "$key" xml1 -o - "$base/Info.plist" >/dev/null 2>&1; then
            paw_fail "Info.plist 不应包含 $key"
        fi
    done
    [[ $(plutil -extract CFBundleIdentifier raw "$base/Info.plist") == local.pawtrio.bai66fantuan ]] ||
        paw_fail "应用标识不符合预期"

    # 照片制作使用本机工作区，排除旧版订单、支付和在线制作流程。
    local forbidden='PawServiceURL|PawCreatorWizard|WeChatPayment|OrderEngine|OrderService|PetArchive|PawArchive|Sparkle|PawReplay'
    if LC_ALL=C grep -aEq "$forbidden" "$base/MacOS/Pawside"; then
        LC_ALL=C grep -aoE "$forbidden" "$base/MacOS/Pawside" | sort -u >&2
        paw_fail "主程序含已移除功能标记"
    fi

    mkdir "$stage/smoke"
    PAW_BRIDGE_DIR="$stage/smoke/bridge" CFFIXED_USER_HOME="$stage/smoke" TMPDIR="$stage/smoke/" python3 - "$base/MacOS/Pawside" <<'PYTHON'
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
                  "Free AI hub, plugins and opt-in connection OK",
                  "Offline reply, settings pages and 7 bundled plugins OK", "Trio roster", "mouse passthrough, greeting and pause/resume OK"):
    if milestone not in run.stdout:
        sys.exit("Incomplete app check: " + milestone)
PYTHON
}

paw_preview_package() {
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
    printf '免费预览版安装包已生成 · %s\n' "$target"
    shasum -a 256 "$target"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    paw_preview_prepare "${1:-$paw_root/.desktop-build/macOS}"
    paw_preview_compile
    paw_preview_verify
    if [[ "${PAW_LITE_STAGE_ONLY:-0}" == 0 ]]; then
        paw_preview_package
    fi
fi

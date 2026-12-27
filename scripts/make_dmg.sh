#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/dist/Murmur.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
DMG="$ROOT/dist/Murmur-${VERSION}-universal.dmg"
STAGE="$ROOT/build/dmg"
VOLUME="Murmur"

if [[ ! -d "$APP" ]]; then
  echo "dist/Murmur.app 不存在，请先运行 ./scripts/build.sh" >&2
  exit 1
fi

echo "==> Verifying app signature and self-test"
codesign --verify --deep --strict --verbose=2 "$APP"
"$APP/Contents/MacOS/Murmur" --self-test

echo "==> Staging disk image"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Murmur.app"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Read Me.txt" <<'TXT'
Murmur — local voice input for macOS

1. Drag Murmur into the Applications folder.
2. Open Murmur and follow the four-step guide to allow Microphone and Accessibility.
3. Choose and download a local model (internet needed once; works offline afterwards).
4. In any text field, hold either Option key and speak; release to finish.
   Press ⌃⇧ Space once to start hands-free dictation and again to finish.

Esc cancels. The Murmur menu-bar icon can also start dictation, open history, or settings.
Voice and history stay on this Mac. Audio is never written to disk.

---

Murmur · 本地语音输入

1. 把 Murmur 拖到右侧的「应用程序」文件夹。
2. 打开 Murmur，按照四步向导允许「麦克风」与「辅助功能」。
3. 选择并下载一个本地模型（首次需要联网，之后离线可用）。
4. 在任意输入框按住任意一侧 Option 说话，松开后文字会自动出现；
   按一次 ⌃⇧ Space 开始免按住听写，再按一次结束。

Esc 取消；菜单栏图标里也能开始听写、看历史和改设置。
语音与历史只留在这台 Mac 上，音频不会写入磁盘。
TXT

rm -f "$DMG"
for attempt in 1 2 3 4 5; do
  rm -f "$DMG"
  if hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null; then
    break
  fi
  if (( attempt == 5 )); then
    echo "hdiutil create failed after 5 attempts" >&2
    exit 1
  fi
  echo "hdiutil create was busy; retrying (attempt $attempt of 5)"
  sleep $((attempt * 2))
done

echo "==> Mount-checking disk image"
MOUNT_DIR="$(mktemp -d /tmp/murmur-dmg.XXXXXX)"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$DMG" >/dev/null
cleanup() {
  hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true
  rmdir "$MOUNT_DIR" >/dev/null 2>&1 || true
}
trap cleanup EXIT
test -x "$MOUNT_DIR/Murmur.app/Contents/MacOS/Murmur"
codesign --verify --deep --strict "$MOUNT_DIR/Murmur.app"
[[ -L "$MOUNT_DIR/Applications" ]]
echo "Disk image verified: $(du -h "$DMG" | cut -f1)  $DMG"

echo
echo "Built $DMG"

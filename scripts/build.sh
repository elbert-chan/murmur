#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="Murmur"
BUILD_DIR="$ROOT/build"
APP="$ROOT/dist/$APP_NAME.app"
STAGE="$BUILD_DIR/app"
SWIFT_BIN="$BUILD_DIR/manual/Murmur"
NODE_BIN="${NODE_BINARY:-$(command -v node || true)}"

if [[ -z "$NODE_BIN" || ! -x "$NODE_BIN" ]]; then
  echo "Node.js 22+ is required to stage the bundled transcription helper." >&2
  exit 1
fi
NODE_MAJOR="$("$NODE_BIN" -p 'process.versions.node.split(".")[0]')"
if (( NODE_MAJOR < 22 )); then
  echo "Node.js 22+ is required (found $("$NODE_BIN" --version))." >&2
  exit 1
fi

echo "==> Compiling native Swift app"
mkdir -p "$BUILD_DIR/manual"
SWIFT_SOURCES=()
while IFS= read -r -d '' file; do SWIFT_SOURCES+=("$file"); done < <(find Sources/Murmur -name '*.swift' -print0 | sort -z)
xcrun swiftc -O -whole-module-optimization -target arm64-apple-macos14.0 \
  -o "$SWIFT_BIN" "${SWIFT_SOURCES[@]}"

echo "==> Staging helper"
HELPER_STAGE="$BUILD_DIR/Helper"
rm -rf "$HELPER_STAGE"
mkdir -p "$HELPER_STAGE/runtime"
cp Resources/Helper/helper.mjs Resources/Helper/package.json "$HELPER_STAGE/"
if [[ -f Resources/Helper/package-lock.json ]]; then
  cp Resources/Helper/package-lock.json "$HELPER_STAGE/"
fi
(cd "$HELPER_STAGE" && npm ci --ignore-scripts --omit=dev --no-audit --no-fund --silent)
cp "$NODE_BIN" "$HELPER_STAGE/runtime/node"
chmod +x "$HELPER_STAGE/runtime/node"

echo "==> Generating app icon"
if [[ ! -f Resources/AppIcon.icns ]]; then
  if python3 -c 'import PIL' >/dev/null 2>&1; then
    python3 scripts/generate_icon.py
  else
    echo "Pillow is needed to generate the icon. Install it or supply Resources/AppIcon.icns." >&2
    exit 1
  fi
fi

echo "==> Assembling $APP"
rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources/Helper" "$STAGE/Contents/Resources/Licenses"
cp "$SWIFT_BIN" "$STAGE/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"
cp Resources/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
for loc in en.lproj zh-Hans.lproj; do
  if [[ -d "Resources/$loc" ]]; then
    cp -R "Resources/$loc" "$STAGE/Contents/Resources/$loc"
  fi
done
cp -R "$HELPER_STAGE/." "$STAGE/Contents/Resources/Helper/"
cp LICENSE "$STAGE/Contents/Resources/Licenses/Murmur-LICENSE.txt"
cp docs/THIRD_PARTY_NOTICES.md "$STAGE/Contents/Resources/Licenses/THIRD_PARTY_NOTICES.md"
if [[ -d "$HELPER_STAGE/node_modules/@transcribe-cpp/darwin-arm64-metal/licenses" ]]; then
  cp "$HELPER_STAGE/node_modules/@transcribe-cpp/darwin-arm64-metal/licenses/"* \
     "$STAGE/Contents/Resources/Licenses/"
fi
cp "$HELPER_STAGE/node_modules/transcribe-cpp/LICENSE" "$STAGE/Contents/Resources/Licenses/transcribe-cpp-LICENSE.txt"
cp "$HELPER_STAGE/node_modules/koffi/LICENSE.txt" "$STAGE/Contents/Resources/Licenses/koffi-LICENSE.txt" 2>/dev/null || true

rm -rf "$APP"
mkdir -p "$ROOT/dist"
cp -R "$STAGE" "$APP"

echo "==> Signing (ad-hoc, local development)"
codesign --force --deep --sign - --identifier "com.cyy.murmur" "$APP" >/dev/null

echo "==> Smoke test"
"$APP/Contents/MacOS/$APP_NAME" --self-test

echo
echo "Built $APP"
echo "  Bundle size: $(du -sh "$APP" | cut -f1)"

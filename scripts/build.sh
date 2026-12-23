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

echo "==> Compiling native Swift app (arm64 + x86_64)"
mkdir -p "$BUILD_DIR/manual"
SWIFT_SOURCES=()
while IFS= read -r -d '' file; do SWIFT_SOURCES+=("$file"); done < <(find Sources/Murmur -name '*.swift' -print0 | sort -z)
xcrun swiftc -O -whole-module-optimization -target arm64-apple-macos14.0 \
  -o "$BUILD_DIR/manual/Murmur-arm64" "${SWIFT_SOURCES[@]}"
xcrun swiftc -O -whole-module-optimization -target x86_64-apple-macos14.0 \
  -o "$BUILD_DIR/manual/Murmur-x86_64" "${SWIFT_SOURCES[@]}"
lipo -create "$BUILD_DIR/manual/Murmur-arm64" "$BUILD_DIR/manual/Murmur-x86_64" \
  -output "$SWIFT_BIN"
chmod +x "$SWIFT_BIN"
if ! lipo -archs "$SWIFT_BIN" | grep -q arm64 || ! lipo -archs "$SWIFT_BIN" | grep -q x86_64; then
  echo "Universal Swift binary is missing a required architecture: $(lipo -archs "$SWIFT_BIN")" >&2
  exit 1
fi
echo "  Swift architectures: $(lipo -archs "$SWIFT_BIN")"

echo "==> Staging helper"
HELPER_STAGE="$BUILD_DIR/Helper"
rm -rf "$HELPER_STAGE"
mkdir -p "$HELPER_STAGE/runtime"
cp Resources/Helper/helper.mjs Resources/Helper/package.json "$HELPER_STAGE/"
if [[ -f Resources/Helper/package-lock.json ]]; then
  cp Resources/Helper/package-lock.json "$HELPER_STAGE/"
fi
(cd "$HELPER_STAGE" && npm ci --ignore-scripts --omit=dev --no-audit --no-fund --silent)

# The helper must work natively on both Apple silicon and Intel. Node only
# ships single-architecture builds, so combine matching official builds and
# install the other architecture's optional native modules beside the host's.
HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
  arm64)
    OTHER_ARCH="x86_64"
    OTHER_NODE_ARCH="x64"
    OTHER_DIST_ARCH="x64"
    ;;
  x86_64)
    OTHER_ARCH="arm64"
    OTHER_NODE_ARCH="arm64"
    OTHER_DIST_ARCH="arm64"
    ;;
  *)
    echo "Unsupported build architecture: $HOST_ARCH" >&2
    exit 1
    ;;
esac

NODE_VERSION="$("$NODE_BIN" --version)"
NODE_VERSION_NUM="${NODE_VERSION#v}"
NODE_CACHE="$BUILD_DIR/node-cache"
NODE_DIR_NAME="node-v${NODE_VERSION_NUM}-darwin-${OTHER_DIST_ARCH}"
OTHER_NODE="${MURMUR_OTHER_NODE:-}"
if [[ -z "$OTHER_NODE" ]]; then
  OTHER_NODE="$NODE_CACHE/$NODE_DIR_NAME/bin/node"
  if [[ ! -x "$OTHER_NODE" ]]; then
    mkdir -p "$NODE_CACHE"
    TARBALL="$NODE_CACHE/$NODE_DIR_NAME.tar.gz"
    if [[ ! -f "$TARBALL" ]]; then
      echo "  downloading matching ${OTHER_ARCH} Node runtime (${NODE_VERSION})"
      curl -fL --retry 3 --silent --show-error \
        -o "$TARBALL.part" \
        "https://nodejs.org/dist/${NODE_VERSION}/${NODE_DIR_NAME}.tar.gz"
      mv "$TARBALL.part" "$TARBALL"
    fi
    tar -xzf "$TARBALL" -C "$NODE_CACHE"
  fi
fi
if [[ ! -x "$OTHER_NODE" ]]; then
  echo "Could not find a ${OTHER_ARCH} Node runtime at $OTHER_NODE" >&2
  exit 1
fi

echo "  installing ${OTHER_ARCH} helper native modules"
OTHER_STAGE="$BUILD_DIR/Helper-${OTHER_ARCH}"
rm -rf "$OTHER_STAGE"
mkdir -p "$OTHER_STAGE"
cp Resources/Helper/helper.mjs Resources/Helper/package.json "$OTHER_STAGE/"
if [[ -f Resources/Helper/package-lock.json ]]; then
  cp Resources/Helper/package-lock.json "$OTHER_STAGE/"
fi
(cd "$OTHER_STAGE" && \
  npm_config_cpu="$OTHER_NODE_ARCH" \
  npm_config_os=darwin \
  npm_config_arch="$OTHER_NODE_ARCH" \
  npm_config_platform=darwin \
  npm ci --ignore-scripts --omit=dev --no-audit --no-fund --silent)
for scope in @transcribe-cpp @koromix; do
  if [[ -d "$OTHER_STAGE/node_modules/$scope" ]]; then
    mkdir -p "$HELPER_STAGE/node_modules/$scope"
    cp -R "$OTHER_STAGE/node_modules/$scope/." "$HELPER_STAGE/node_modules/$scope/"
  fi
done
for native_pkg in \
  "@transcribe-cpp/darwin-arm64-metal" \
  "@transcribe-cpp/darwin-x64-cpu" \
  "@koromix/koffi-darwin-arm64" \
  "@koromix/koffi-darwin-x64"; do
  if [[ ! -d "$HELPER_STAGE/node_modules/$native_pkg" ]]; then
    echo "Missing helper native package for a required architecture: $native_pkg" >&2
    exit 1
  fi
done

lipo -create "$NODE_BIN" "$OTHER_NODE" -output "$HELPER_STAGE/runtime/node"
chmod +x "$HELPER_STAGE/runtime/node"
codesign --force --sign - --identifier "com.cyy.murmur.node" "$HELPER_STAGE/runtime/node" >/dev/null
if ! lipo -archs "$HELPER_STAGE/runtime/node" | grep -q arm64 || ! lipo -archs "$HELPER_STAGE/runtime/node" | grep -q x86_64; then
  echo "Universal Node runtime is missing a required architecture: $(lipo -archs "$HELPER_STAGE/runtime/node")" >&2
  exit 1
fi
echo "  Node architectures: $(lipo -archs "$HELPER_STAGE/runtime/node")"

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
for transcribe_pkg in darwin-arm64-metal darwin-x64-cpu; do
  licenses="$HELPER_STAGE/node_modules/@transcribe-cpp/$transcribe_pkg/licenses"
  if [[ -d "$licenses" ]]; then
    cp "$licenses/"* "$STAGE/Contents/Resources/Licenses/"
  fi
done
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
echo "  App architectures: $(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"

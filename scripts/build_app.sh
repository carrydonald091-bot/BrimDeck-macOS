#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/BrimDeck.app"
INSTALL_APP="/Applications/BrimDeck.app"

ARCH_MODE="universal"
DO_INSTALL=0
VERSION="$(cat "$PROJECT_DIR/VERSION" 2>/dev/null | tr -d '[:space:]')"
if [ -z "$VERSION" ]; then
  VERSION="1.5.0"
fi

while [ $# -gt 0 ]; do
  case "$1" in
    --native)
      ARCH_MODE="native"
      shift
      ;;
    --universal)
      ARCH_MODE="universal"
      shift
      ;;
    --install)
      DO_INSTALL=1
      shift
      ;;
    --version)
      VERSION="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--universal|--native] [--install] [--version X.Y.Z]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources/Themes"
mkdir -p "$APP_BUNDLE/Contents/Resources/Agents"

FRAMEWORKS=(
  -framework AppKit
  -framework SwiftUI
  -framework Foundation
  -framework CoreGraphics
  -framework QuartzCore
  -framework IOKit
  -framework UniformTypeIdentifiers
)

SRC_FILES=("$PROJECT_DIR"/Sources/*.swift)
BIN_OUT="$APP_BUNDLE/Contents/MacOS/BrimDeck"

if [ "$ARCH_MODE" = "universal" ]; then
  echo "[1/4] Compiling Universal Swift binary (x86_64 + arm64) for macOS 13.0+..."
  TMP_X64="$BUILD_DIR/BrimDeck-x86_64"
  TMP_ARM="$BUILD_DIR/BrimDeck-arm64"
  swiftc -target x86_64-apple-macosx13.0 -O -whole-module-optimization \
    "${SRC_FILES[@]}" "${FRAMEWORKS[@]}" -o "$TMP_X64"
  swiftc -target arm64-apple-macosx13.0 -O -whole-module-optimization \
    "${SRC_FILES[@]}" "${FRAMEWORKS[@]}" -o "$TMP_ARM"
  lipo -create -output "$BIN_OUT" "$TMP_X64" "$TMP_ARM"
  rm -f "$TMP_X64" "$TMP_ARM"
else
  HOST_ARCH="$(uname -m)"
  echo "[1/4] Compiling native Swift binary ($HOST_ARCH) for macOS 13.0+..."
  swiftc -target "${HOST_ARCH}-apple-macosx13.0" -O -whole-module-optimization \
    "${SRC_FILES[@]}" "${FRAMEWORKS[@]}" -o "$BIN_OUT"
fi

# Lightweight stripping (remove non-global local debug symbols)
strip -x "$BIN_OUT" 2>/dev/null || true
chmod +x "$BIN_OUT"

echo "[2/4] Bundling themes, agent icons, AppIcon.icns, and collector.py..."
cp "$PROJECT_DIR"/Resources/Themes/*.json "$APP_BUNDLE/Contents/Resources/Themes/"
cp "$PROJECT_DIR"/Resources/Agents/*.png "$APP_BUNDLE/Contents/Resources/Agents/"
cp "$PROJECT_DIR/Resources/collector.py" "$APP_BUNDLE/Contents/Resources/collector.py"
chmod +x "$APP_BUNDLE/Contents/Resources/collector.py"
if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
  cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

echo "[3/4] Writing Info.plist (version $VERSION)..."
cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>BrimDeck</string>
    <key>CFBundleExecutable</key>
    <string>BrimDeck</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.mofeng.brimdeck.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>BrimDeck</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "[4/4] Signing app bundle..."
xattr -cr "$APP_BUNDLE" 2>/dev/null || true
codesign --force --deep --sign - "$APP_BUNDLE"
echo "BUILT: $APP_BUNDLE ($(du -sh "$APP_BUNDLE" | awk '{print $1}'), arch: $(lipo -archs "$BIN_OUT"))"

if [ "$DO_INSTALL" -eq 1 ]; then
  echo "Installing to $INSTALL_APP..."
  pkill -f "$INSTALL_APP/Contents/MacOS/BrimDeck" 2>/dev/null || true
  sleep 0.3
  rm -rf "$INSTALL_APP"
  cp -R "$APP_BUNDLE" "$INSTALL_APP"
  xattr -cr "$INSTALL_APP" 2>/dev/null || true
  codesign --force --deep --sign - "$INSTALL_APP"
  echo "INSTALLED: $INSTALL_APP"
fi

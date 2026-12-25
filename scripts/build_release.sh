#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$PROJECT_DIR/build/BrimDeck.app"

VERSION="${1:-$(cat "$PROJECT_DIR/VERSION" 2>/dev/null | tr -d '[:space:]')}"
VERSION="${VERSION#v}"
if [ -z "$VERSION" ]; then
  VERSION="1.5.0"
fi

echo "Building BrimDeck-macOS v${VERSION} Universal release..."
bash "$SCRIPT_DIR/build_app.sh" --universal --version "$VERSION"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

ZIP_NAME="BrimDeck-macOS-v${VERSION}-Universal.zip"
DMG_NAME="BrimDeck-macOS-v${VERSION}-Universal.dmg"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
DMG_PATH="$DIST_DIR/$DMG_NAME"

echo "Creating $ZIP_NAME (for in-app Restart to update)..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "Creating $DMG_NAME..."
DMG_STAGE="$PROJECT_DIR/build/dmg-stage"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/BrimDeck.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
  -volname "BrimDeck ${VERSION}" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH" >/dev/null

rm -rf "$DMG_STAGE"

echo "Generating SHA256SUMS.txt..."
(
  cd "$DIST_DIR"
  shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > SHA256SUMS.txt
)

echo "=== RELEASE ARTIFACTS ==="
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"

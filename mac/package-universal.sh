#!/usr/bin/env bash
set -euo pipefail

# Builds a true macOS Universal2 (arm64 + x86_64) hybrid bundle:
#   dist/Olympium.app
#   dist/Olympium-Universal.dmg
#   dist/Olympium-Universal.pkg
# Must be run on macOS with Xcode / Command Line Tools installed.

if [ "$(uname -s)" != "Darwin" ]; then
  echo "ERROR: macOS Universal2 packaging requires macOS (Xcode Command Line Tools: swift, lipo, iconutil, hdiutil, pkgbuild)." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="${OLYMPIUM_VERSION:-1.0.0}"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
DIST_DIR="$SCRIPT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Olympium.app"
DMG_OUT="$DIST_DIR/Olympium-Universal-${VERSION}.dmg"
PKG_OUT="$DIST_DIR/Olympium-Universal-${VERSION}.pkg"

cd "$SCRIPT_DIR"
rm -rf "$DIST_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

echo "==> [1/6] Building Apple Silicon (arm64) slice..."
swift build -c release --arch arm64
ARM64_BIN="$(swift build -c release --arch arm64 --show-bin-path)/OlympiumMac"

echo "==> [2/6] Building Intel (x86_64) slice..."
swift build -c release --arch x86_64
X64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/OlympiumMac"

echo "==> [3/6] Merging arm64 + x86_64 into Universal2 hybrid binary via lipo..."
lipo -create -output "$APP_BUNDLE/Contents/MacOS/OlympiumMac" "$ARM64_BIN" "$X64_BIN"
chmod 0755 "$APP_BUNDLE/Contents/MacOS/OlympiumMac"
lipo -info "$APP_BUNDLE/Contents/MacOS/OlympiumMac"

echo "==> [4/6] Generating AppIcon.icns from latest golden dragon icon..."
ICONSET="$DIST_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
SRC_ICON="$SCRIPT_DIR/Assets/olympium-1024.png"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$SRC_ICON" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  dbl=$((sz * 2))
  sips -z "$dbl" "$dbl" "$SRC_ICON" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cp "$SCRIPT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$SCRIPT_DIR/Assets/olympium-1024.png" "$APP_BUNDLE/Contents/Resources/"
cp "$SCRIPT_DIR/Assets/olympium-transparent-1024.png" "$APP_BUNDLE/Contents/Resources/"
mkdir -p "$APP_BUNDLE/Contents/Resources/Licenses"
cp "$SCRIPT_DIR/LICENSE" "$SCRIPT_DIR/NOTICE" "$SCRIPT_DIR/THIRD_PARTY_NOTICES.md" "$APP_BUNDLE/Contents/Resources/Licenses/"

echo "==> [5/6] Signing Universal2 Olympium.app (identity: $SIGN_IDENTITY)..."
codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE" || \
  codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> [6/6] Packaging Universal2 DMG and Universal2 PKG..."
DMG_STAGE="$DIST_DIR/dmg-stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "Olympium Universal" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT"
rm -rf "$DMG_STAGE"

pkgbuild \
  --component "$APP_BUNDLE" \
  --install-location "/Applications" \
  --identifier "org.olympium.mac" \
  --version "$VERSION" \
  "$PKG_OUT"

echo "Done! Universal2 hybrid macOS packages:"
ls -lh "$APP_BUNDLE" "$DMG_OUT" "$PKG_OUT"

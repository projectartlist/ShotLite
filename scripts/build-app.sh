#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="ShotLite"
OCR_NAME="ShotLiteOCR"
BUNDLE_ID="${SHOTLITE_BUNDLE_ID:-com.mert.ShotLite}"
BUILD_APP="$ROOT_DIR/build/$APP_NAME.app"
INSTALL_APP="/Applications/$APP_NAME.app"

echo "▶ Building $APP_NAME + $OCR_NAME (release, native arm64, CMO + dead_strip)..."
cd "$ROOT_DIR"
swift build -c release -Xswiftc -cross-module-optimization -Xlinker -dead_strip

BIN_PATH="$ROOT_DIR/.build/release/$APP_NAME"
OCR_BIN_PATH="$ROOT_DIR/.build/release/$OCR_NAME"
if [[ ! -x "$BIN_PATH" || ! -x "$OCR_BIN_PATH" ]]; then
  echo "ERROR: Release binaries not found in $ROOT_DIR/.build/release" >&2
  exit 1
fi

echo "▶ Assembling $APP_NAME.app bundle..."
rm -rf "$BUILD_APP"
mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources"

cp "$BIN_PATH" "$BUILD_APP/Contents/MacOS/$APP_NAME"
cp "$OCR_BIN_PATH" "$BUILD_APP/Contents/MacOS/$OCR_NAME"
strip -x "$BUILD_APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true
strip -x "$BUILD_APP/Contents/MacOS/$OCR_NAME" 2>/dev/null || true

echo "▶ Generating native AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate-icon.swift" "$BUILD_APP/Contents/Resources/AppIcon.icns"

cat > "$BUILD_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>tr</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.4.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>ShotLite requires Screen Recording permission to capture screenshots.</string>
</dict>
</plist>
EOF

echo -n "APPL????" > "$BUILD_APP/Contents/PkgInfo"

SIGN_IDENTITY="${SHOTLITE_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -q '"ShotLite Local Dev"'; then
    SIGN_IDENTITY="ShotLite Local Dev"
  elif security find-identity -v -p codesigning 2>/dev/null | grep -q '"Apple Development:'; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1)"
  else
    SIGN_IDENTITY="-"
  fi
fi

echo "▶ Code signing ($BUNDLE_ID, identity: $SIGN_IDENTITY)..."
codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID.ocr" "$BUILD_APP/Contents/MacOS/$OCR_NAME"
codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$BUILD_APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "▶ Installing to $INSTALL_APP..."
  pkill -x "$APP_NAME" 2>/dev/null || true
  rm -rf "$INSTALL_APP"
  cp -R "$BUILD_APP" "$INSTALL_APP"
  if [[ "$SIGN_IDENTITY" == "-" ]]; then
    # Ad-hoc signing produces a new cdhash on rebuild; clear stale TCC entry so System Settings doesn't hold a broken toggle.
    tccutil reset ScreenCapture "$BUNDLE_ID" 2>/dev/null || true
  fi
  echo "✓ Installed: $INSTALL_APP"
else
  echo "✓ Built: $BUILD_APP"
fi

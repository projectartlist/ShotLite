#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="ShotLite"
OCR_NAME="ShotLiteOCR"
BUNDLE_ID="${SHOTLITE_BUNDLE_ID:-com.mert.ShotLite}"
BUILD_APP="$ROOT_DIR/build/$APP_NAME.app"
INSTALL_APP="/Applications/$APP_NAME.app"

UNIVERSAL=0
INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --universal)
      UNIVERSAL=1
      ;;
    --install)
      INSTALL=1
      ;;
    *)
      echo "ERROR: Unknown option '$arg'. Supported flags: --universal, --install" >&2
      exit 1
      ;;
  esac
done

cd "$ROOT_DIR"
if [[ "$UNIVERSAL" -eq 1 ]]; then
  echo "▶ Building $APP_NAME + $OCR_NAME (release, Universal arm64 + x86_64, CMO + dead_strip)..."
  swift build -c release --arch arm64 -Xswiftc -cross-module-optimization -Xlinker -dead_strip
  swift build -c release --arch x86_64 -Xswiftc -cross-module-optimization -Xlinker -dead_strip

  ARM_DIR="$ROOT_DIR/.build/arm64-apple-macosx/release"
  X64_DIR="$ROOT_DIR/.build/x86_64-apple-macosx/release"
  if [[ ! -x "$ARM_DIR/$APP_NAME" || ! -x "$X64_DIR/$APP_NAME" || ! -x "$ARM_DIR/$OCR_NAME" || ! -x "$X64_DIR/$OCR_NAME" ]]; then
    echo "ERROR: Universal release binaries not found in $ARM_DIR / $X64_DIR" >&2
    exit 1
  fi
else
  echo "▶ Building $APP_NAME + $OCR_NAME (release, native $(uname -m), CMO + dead_strip)..."
  swift build -c release -Xswiftc -cross-module-optimization -Xlinker -dead_strip
  BIN_DIR="$ROOT_DIR/.build/release"
  BIN_PATH="$BIN_DIR/$APP_NAME"
  OCR_BIN_PATH="$BIN_DIR/$OCR_NAME"
  if [[ ! -x "$BIN_PATH" || ! -x "$OCR_BIN_PATH" ]]; then
    echo "ERROR: Release binaries not found in $BIN_DIR" >&2
    exit 1
  fi
fi

echo "▶ Assembling $APP_NAME.app bundle..."
rm -rf "$BUILD_APP"
mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources"

if [[ "$UNIVERSAL" -eq 1 ]]; then
  lipo -create "$ARM_DIR/$APP_NAME" "$X64_DIR/$APP_NAME" -output "$BUILD_APP/Contents/MacOS/$APP_NAME"
  lipo -create "$ARM_DIR/$OCR_NAME" "$X64_DIR/$OCR_NAME" -output "$BUILD_APP/Contents/MacOS/$OCR_NAME"
else
  cp "$BIN_PATH" "$BUILD_APP/Contents/MacOS/$APP_NAME"
  cp "$OCR_BIN_PATH" "$BUILD_APP/Contents/MacOS/$OCR_NAME"
fi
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
    <string>1.6.0</string>
    <key>CFBundleVersion</key>
    <string>7</string>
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

if [[ "$UNIVERSAL" -eq 1 ]]; then
  echo "▶ Verifying Universal Mach-O architectures..."
  lipo -info "$BUILD_APP/Contents/MacOS/$APP_NAME"
  lipo -info "$BUILD_APP/Contents/MacOS/$OCR_NAME"
fi

if [[ "$INSTALL" -eq 1 ]]; then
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

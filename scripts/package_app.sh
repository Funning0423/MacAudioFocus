#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MacAudioFocus"
BUNDLE_ID="com.shineanl.mac-audio-focus"
VERSION="${VERSION:-4.2.0}"
BUILD_NUM="${BUILD_NUM:-8}"
GITHUB_REPO="${GITHUB_REPO:-Funning0423/MacAudioFocus}"
ARCH="$(uname -m)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
ZIP_ARTIFACT="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-${ARCH}.zip"
ICONSET_DIR="$DIST_DIR/AppIcon.iconset"
CODESIGN_ID="${CODESIGN_IDENTITY:--}"

cd "$ROOT_DIR"

echo "[1/5] Building release binary (${ARCH})..."
swift build -c release

BIN_PATH="$ROOT_DIR/.build/release/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "[2/5] Creating .app bundle & bilingual localized resources..."
rm -rf "$APP_BUNDLE" "$ICONSET_DIR" "$ZIP_ARTIFACT"
mkdir -p "$APP_BUNDLE/Contents/MacOS" \
         "$APP_BUNDLE/Contents/Resources/en.lproj" \
         "$APP_BUNDLE/Contents/Resources/zh-Hans.lproj" \
         "$APP_BUNDLE/Contents/Resources/zh_CN.lproj"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

echo "[3/5] Generating sculptural monochrome macOS AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$APP_BUNDLE/Contents/Resources/en.lproj/InfoPlist.strings" <<'STRINGS_EN'
"CFBundleDisplayName" = "Audio Focus";
"CFBundleName" = "Audio Focus";
STRINGS_EN

for lproj in "zh-Hans.lproj" "zh_CN.lproj"; do
  cat > "$APP_BUNDLE/Contents/Resources/$lproj/InfoPlist.strings" <<'STRINGS_ZH'
"CFBundleDisplayName" = "音频焦点助手";
"CFBundleName" = "音频焦点助手";
STRINGS_ZH
done

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>音频焦点助手</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Audio Focus</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>GitHubRepository</key>
    <string>${GITHUB_REPO}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "[4/5] Cleaning extended attributes & signing bundle (identity: ${CODESIGN_ID})..."
xattr -cr "$APP_BUNDLE"
if [[ "$CODESIGN_ID" == "-" ]]; then
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_ID" "$APP_BUNDLE"
fi

echo "[5/5] Creating GitHub Release ZIP archive..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_ARTIFACT"

echo "Packaged successfully:"
echo "  App: $APP_BUNDLE"
echo "  Zip: $ZIP_ARTIFACT"

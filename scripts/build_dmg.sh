#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MacAudioFocus"
VERSION="${VERSION:-4.2.0}"
ARCH="$(uname -m)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
STAGING_DIR="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-macOS-${ARCH}.dmg"

if [[ ! -d "$APP_BUNDLE" ]]; then
  "$ROOT_DIR/scripts/package_app.sh"
fi

echo "[1/3] Preparing DMG staging folder..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"

cp -R "$APP_BUNDLE" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/安装说明 (README).txt" <<'TXT'
音频焦点助手 MacAudioFocus

1. 请先用同一版本的 SHA256SUMS.txt 核对下载文件的校验值。
2. 将 MacAudioFocus.app 拖到 Applications 文件夹，从「应用程序」打开。
3. 如果系统提示文件损坏或无法验证开发者，请停止安装并核实来源。

源码与构建说明 https://github.com/Funning0423/MacAudioFocus#build
TXT

echo "[2/3] Building compressed ULFO/UDZO DMG image..."
hdiutil create \
  -volname "音频焦点助手 MacAudioFocus" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGING_DIR"

echo "[3/3] Generating SHA256 checksums..."
(
  cd "$DIST_DIR"
  shasum -a 256 *.dmg *.zip > SHA256SUMS.txt 2>/dev/null || shasum -a 256 *.dmg > SHA256SUMS.txt
)

echo "DMG created successfully: $DMG_PATH"

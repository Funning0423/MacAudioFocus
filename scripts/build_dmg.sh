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

cat > "$STAGING_DIR/首次安装若提示无法打开-点此一键修复.command" <<'HELPER'
#!/bin/bash
set -e
clear
echo "======================================================"
echo "  音频焦点助手 (MacAudioFocus) · 开源版一键安装修复工具"
echo "======================================================"
echo ""

TARGET_APP="/Applications/MacAudioFocus.app"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [[ ! -d "$TARGET_APP" && -d "$SCRIPT_DIR/MacAudioFocus.app" ]]; then
  echo "→ 正在将「音频焦点助手」复制到 /Applications 应用程序目录..."
  ditto "$SCRIPT_DIR/MacAudioFocus.app" "$TARGET_APP"
fi

if [[ ! -d "$TARGET_APP" ]]; then
  echo "⚠️ 未在 /Applications 中找到 MacAudioFocus.app。"
  echo "请先将窗口中的「音频焦点助手」图标拖入右侧 Applications 文件夹后再运行。"
  read -n 1 -s -r -p "按任意键关闭..."
  exit 1
fi

echo "→ 正在移除浏览器下载附加的隔离标记 (com.apple.quarantine)..."
xattr -cr "$TARGET_APP" || sudo xattr -cr "$TARGET_APP"
codesign --force --deep --sign - "$TARGET_APP" 2>/dev/null || true

echo "→ 正在启动「音频焦点助手」主控制台..."
open -a "$TARGET_APP" --args --open-settings

echo ""
echo "✅ 修复并启动成功！你现在可以关闭此终端窗口并弹出磁盘映像。"
sleep 1.5
HELPER
chmod +x "$STAGING_DIR/首次安装若提示无法打开-点此一键修复.command"

cat > "$STAGING_DIR/安装说明 (README).txt" <<'TXT'
【音频焦点助手 MacAudioFocus 安装指南】

1. 将「MacAudioFocus.app（音频焦点助手）」拖入右侧「Applications」文件夹。
2. 由于本软件为免费开源项目（未使用每年 $99 的商业企业签名），通过浏览器下载后首次打开若提示「已损坏」或「无法验证开发者」，任选以下一种方式即可在 3 秒内解决：

   方式 A（最简单）：打开终端（Terminal），粘贴运行这一行命令：
   xattr -cr /Applications/MacAudioFocus.app && open -a /Applications/MacAudioFocus.app --args --open-settings

   方式 B：右键点击本窗口内的「首次安装若提示无法打开-点此一键修复.command」→ 选择「打开」。
TXT

xattr -cr "$STAGING_DIR"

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

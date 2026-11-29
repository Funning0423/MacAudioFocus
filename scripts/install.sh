#!/bin/bash
set -euo pipefail

# ==============================================================================
# MacAudioFocus (音频焦点助手) One-Line Zero-Gatekeeper Installer
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Funning0423/MacAudioFocus/main/scripts/install.sh | bash
# ==============================================================================

REPO="${MAC_AUDIO_FOCUS_REPO:-Funning0423/MacAudioFocus}"
APP_NAME="MacAudioFocus"
INSTALL_PATH="/Applications/${APP_NAME}.app"
TMP_DIR="$(mktemp -d /tmp/macaudiofocus_install.XXXXXX)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "🎙 正在准备安装「音频焦点助手 (MacAudioFocus)」..."

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "❌ 错误：本应用仅支持 macOS 14.2 及更高版本。" >&2
  exit 1
fi

ARCH="$(uname -m)"
DOWNLOAD_URL=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
  | grep -Eo "https://github.com/${REPO}/releases/download/[^\"]+${ARCH}\\.zip" \
  | head -n 1 || true)

if [[ -z "$DOWNLOAD_URL" ]]; then
  DOWNLOAD_URL=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
    | grep -Eo "https://github.com/${REPO}/releases/download/[^\"]+\\.zip" \
    | head -n 1 || true)
fi

if [[ -z "$DOWNLOAD_URL" ]]; then
  echo "❌ 未能从 GitHub Releases (${REPO}) 获取下载链接，请检查仓库名或 Release 是否已发布。" >&2
  exit 1
fi

echo "⬇️  正在下载最新版本: $DOWNLOAD_URL"
curl -fL --progress-bar "$DOWNLOAD_URL" -o "$TMP_DIR/MacAudioFocus.zip"

echo "📦 正在解压并安装至 /Applications ..."
ditto -x -k "$TMP_DIR/MacAudioFocus.zip" "$TMP_DIR/extracted"

if [[ ! -d "$TMP_DIR/extracted/${APP_NAME}.app" ]]; then
  echo "❌ 安装包结构校验失败。" >&2
  exit 1
fi

# Gracefully stop running instance before replacing
launchctl bootout "gui/$(id -u)/com.shineanl.mac-audio-focus" 2>/dev/null || true
killall "$APP_NAME" 2>/dev/null || true
sleep 0.3

rm -rf "$INSTALL_PATH"
ditto "$TMP_DIR/extracted/${APP_NAME}.app" "$INSTALL_PATH"

# Strip quarantine attributes & refresh local ad-hoc signature so macOS Gatekeeper never blocks open-source builds!
xattr -cr "$INSTALL_PATH"
codesign --force --deep --sign - "$INSTALL_PATH" 2>/dev/null || true

echo "🚀 正在启动「音频焦点助手」..."
open -a "$INSTALL_PATH" --args --open-settings

echo "✅ 安装完成！顶部菜单栏已出现「音频焦点助手」图标，快捷键 ⌃⌥M 可随时切换守护。"

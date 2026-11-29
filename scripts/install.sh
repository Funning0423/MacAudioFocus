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
TAG=""
DOWNLOAD_URL=""

# 1) Resolve latest tag via GitHub Releases web redirect (zero api.github.com 60/hr IP rate limit)
EFFECTIVE_URL=$(curl -fsSLI --connect-timeout 8 -o /dev/null -w '%{url_effective}' "https://github.com/${REPO}/releases/latest" 2>/dev/null || true)
if [[ "$EFFECTIVE_URL" == *"/releases/tag/"* ]]; then
  TAG="${EFFECTIVE_URL##*/releases/tag/}"
  TAG="${TAG%%[?#]*}"
  TAG="${TAG%/}"
fi

# 2) Fallback: resolve latest version via jsDelivr CDN (works without proxy in Mainland China)
if [[ -z "$TAG" ]]; then
  CASK_VER=$(curl -fsSL --connect-timeout 8 "https://cdn.jsdelivr.net/gh/${REPO}@main/Casks/mac-audio-focus.rb" 2>/dev/null \
    | sed -n 's/^[[:space:]]*version[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)
  if [[ -n "$CASK_VER" ]]; then
    TAG="v${CASK_VER#v}"
  fi
fi

if [[ -n "$TAG" ]]; then
  NORM_VER="${TAG#v}"
  DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG}/MacAudioFocus-v${NORM_VER}-macOS-${ARCH}.zip"
fi

# 3) Tertiary fallback: classic GitHub REST API
if [[ -z "$DOWNLOAD_URL" ]]; then
  API_JSON=$(curl -fsSL --connect-timeout 8 "https://api.github.com/repos/${REPO}/releases/latest" 2>/dev/null || true)
  DOWNLOAD_URL=$(printf '%s' "$API_JSON" \
    | grep -Eo "https://github.com/${REPO}/releases/download/[^\"]+${ARCH}\\.zip" \
    | head -n 1 || true)
  if [[ -z "$DOWNLOAD_URL" ]]; then
    DOWNLOAD_URL=$(printf '%s' "$API_JSON" \
      | grep -Eo "https://github.com/${REPO}/releases/download/[^\"]+\\.zip" \
      | head -n 1 || true)
  fi
fi

if [[ -z "$DOWNLOAD_URL" ]]; then
  echo "❌ 未能从 GitHub Releases (${REPO}) 获取下载链接，请检查网络连接或稍后重试。" >&2
  exit 1
fi

echo "⬇️  正在下载最新版本: $DOWNLOAD_URL"
if ! curl -fL --connect-timeout 10 --progress-bar "$DOWNLOAD_URL" -o "$TMP_DIR/MacAudioFocus.zip"; then
  MIRROR_URL="https://ghfast.top/${DOWNLOAD_URL}"
  echo "⚠️  GitHub 直连较慢或受限，正在自动切换高速镜像下载: $MIRROR_URL"
  curl -fL --connect-timeout 10 --progress-bar "$MIRROR_URL" -o "$TMP_DIR/MacAudioFocus.zip"
fi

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

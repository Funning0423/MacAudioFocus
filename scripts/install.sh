#!/bin/bash
# Review a local copy before running: bash scripts/install.sh
set -euo pipefail

REPO="${MAC_AUDIO_FOCUS_REPO:-Funning0423/MacAudioFocus}"
APP_NAME="MacAudioFocus"
INSTALL_PATH="/Applications/${APP_NAME}.app"
if ! [[ "$REPO" =~ ^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "无效的 GitHub 仓库名称。" >&2
  exit 1
fi
if [[ "$(uname -s)" != Darwin ]] || [[ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]]; then
  echo "需要 macOS 14 或更高版本。" >&2
  exit 1
fi
ARCH="$(uname -m)"
if [[ "$ARCH" != arm64 ]]; then
  echo "当前安装脚本仅支持 Apple 芯片。请查看 Releases 中的其他选项。" >&2
  exit 1
fi
check_destination() {
  if [[ -e "$INSTALL_PATH" || -L "$INSTALL_PATH" ]]; then
    echo "应用已存在，未覆盖。请退出应用并从 GitHub Releases 手动更新。" >&2
    exit 1
  fi
}
check_destination
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/macaudiofocus_install.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

fetch() {
  curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 180 "$@"
}
LATEST="$(fetch -I -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" || true)"
TAG="${LATEST##*/}"
if ! [[ "$TAG" =~ ^v[0-9]+([.][0-9]+)+$ ]]; then
  TAG="$(fetch "https://api.github.com/repos/$REPO/releases/latest" | /usr/bin/plutil -extract tag_name raw -o - -)"
fi
if ! [[ "$TAG" =~ ^v[0-9]+([.][0-9]+)+$ ]]; then
  echo "未找到稳定的发行版本，请访问 GitHub Releases。" >&2
  exit 1
fi
BASE="https://github.com/$REPO/releases/download/$TAG"
ARCHIVE="${APP_NAME}-$TAG-macOS-$ARCH.zip"
echo "正在下载 $REPO 的 $TAG 版本。"
fetch "$BASE/SHA256SUMS.txt" -o "$TMP_DIR/SHA256SUMS.txt"
EXPECTED="$(awk -v name="$ARCHIVE" '$2 == name { print $1 }' "$TMP_DIR/SHA256SUMS.txt")"
if ! [[ "$EXPECTED" =~ ^[a-f0-9]{64}$ ]]; then
  echo "未找到唯一匹配的校验值，已停止安装。" >&2
  exit 1
fi
fetch "$BASE/$ARCHIVE" -o "$TMP_DIR/$ARCHIVE"
ACTUAL="$(shasum -a 256 "$TMP_DIR/$ARCHIVE" | awk '{print $1}')"
if [[ "$EXPECTED" != "$ACTUAL" ]]; then
  echo "校验失败，已停止安装。" >&2
  exit 1
fi
ditto -x -k "$TMP_DIR/$ARCHIVE" "$TMP_DIR/extracted"
BUNDLE="$TMP_DIR/extracted/${APP_NAME}.app"
if [[ ! -d "$BUNDLE" || -L "$BUNDLE" || ! -f "$BUNDLE/Contents/Info.plist" ]]; then
  echo "安装包结构校验失败。" >&2
  exit 1
fi
check_destination
ditto "$BUNDLE" "$INSTALL_PATH"
echo "已复制到 $INSTALL_PATH。该版本未经 Apple 公证。如系统阻止打开，请停止并核实来源。"

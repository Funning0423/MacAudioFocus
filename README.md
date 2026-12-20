# 🎙 音频焦点 · Audio Focus (`MacAudioFocus`)

使用麦克风时暂停背景音乐，结束后尝试续播。切换视频窗口时，让当前窗口优先出声。实际效果取决于播放器对媒体控制的支持。

[观看演示](https://funnyai.ggff.net/#focus) · [非商用许可](LICENSE)

[![Release](https://img.shields.io/github/v/release/Funning0423/MacAudioFocus?color=2574F4&label=Download)](https://github.com/Funning0423/MacAudioFocus/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Sonoma%20%2F%20Sequoia%20%2F%20Tahoe)-000000?logo=apple)](https://github.com/Funning0423/MacAudioFocus/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: Non-Commercial](https://img.shields.io/badge/License-Non--Commercial-orange.svg)](./LICENSE)

---

## 📥 立即下载 / Quick Download

- **图形安装包 (`.dmg`)**：[**点击下载 `MacAudioFocus-v4.2.0-macOS-arm64.dmg`**](https://github.com/Funning0423/MacAudioFocus/releases/download/v4.2.0/MacAudioFocus-v4.2.0-macOS-arm64.dmg)
- **压缩包 (`.zip`)**：[**点击下载 `MacAudioFocus-v4.2.0-macOS-arm64.zip`**](https://github.com/Funning0423/MacAudioFocus/releases/download/v4.2.0/MacAudioFocus-v4.2.0-macOS-arm64.zip)
- **全部历史版本**：[**GitHub Releases 页面**](https://github.com/Funning0423/MacAudioFocus/releases)

---

## 安装指南

适用于 Apple Silicon Mac（arm64），需要 macOS 14 或更高版本。

1. 下载 `MacAudioFocus-v4.2.0-macOS-arm64.dmg` 和同一版本的 [SHA256SUMS.txt](https://github.com/Funning0423/MacAudioFocus/releases/download/v4.2.0/SHA256SUMS.txt)。
2. 在下载目录运行 `shasum -a 256 MacAudioFocus-v4.2.0-macOS-arm64.dmg`，对照文件名和校验值。若不一致，请停止安装。
3. 双击磁盘映像，将 `MacAudioFocus.app` 拖入「应用程序」并打开。

此版本未经过 Apple 公证。校验值只能用于核对文件内容。若系统阻止打开或提示文件损坏，请停止安装并核实文件来源，也可以查阅 [源码构建步骤](https://github.com/Funning0423/MacAudioFocus#build)。

---

## 怎么用

- **语音输入**。应用通过 Core Audio 检测麦克风是否被占用。开始听写时，它会尝试暂停正在播放的媒体，麦克风释放后再尝试续播。触发条件是设备使用状态，即使没有说话也可能触发。
- **切换视频**。在支持的播放器之间切换时，优先保留当前窗口的声音。新视频暂停后，应用会尝试恢复之前的播放。
- **临时停用**。按 `⌃⌥M` 切换音频守护。希望白噪音等应用持续播放时，可以将它们加入豁免列表。
- **设置**。支持中英文切换、登录时启动和通过 GitHub Releases 检查更新。

部分应用的音频辅助进程可能会被暂时挂起。如果发现播放异常，先停用守护，再检查播放器状态。

---

## English Summary

Audio Focus can pause background media during voice input and resume it afterwards. It also prioritizes the active video window. Results depend on player support. Use the app allowlist or the global shortcut `⌃⌥M` to adjust playback behavior.

The [v4.2.0 release](https://github.com/Funning0423/MacAudioFocus/releases/tag/v4.2.0) targets Apple Silicon Macs running macOS 14 or later. This release is not notarized by Apple. Check the downloaded file against `SHA256SUMS.txt` before installation. If macOS blocks the app, stop and verify the source.

---

<a id="build"></a>
## 🛠 从源码本地编译 / Build from Source

要求：macOS 14.0+，Swift 5.9 或更新版本，已安装 Xcode Command Line Tools (`xcode-select --install`)。

```bash
git clone https://github.com/Funning0423/MacAudioFocus.git
cd MacAudioFocus
./scripts/package_app.sh
open "./dist/MacAudioFocus.app" --args --open-settings
```

可选：若需生成磁盘映像，在仓库根目录运行 `./scripts/build_dmg.sh`。

---

## 更多作品

如果这个工具对你有帮助，欢迎给仓库点 Star。你可以在 [FunnyAI](https://funnyai.ggff.net/#works) 看其他作品，或在抖音搜索 FunnyAI 了解制作过程。

## ⚖️ 许可、不可商用与免责声明 · License, Non-Commercial Use & Disclaimer

- **非商用许可 · Non-Commercial License**：本仓库中由作者（`Funning0423`）编写的代码、脚本与文档采用 [Non-Commercial License](./LICENSE)，**仅限个人学习、研究与非商业使用**。未经作者书面授权，禁止用于任何商业用途、收费分发或商业产品集成。
- **第三方声明 · Third-Party Notices**：本项目调用 macOS 系统音频与媒体控制接口，提及的 Apple、macOS、iOS 等名称与商标归各自权利人所有。
- **免责声明 · Disclaimer**：本项目按 **“现状（AS IS）”** 提供，不附带任何明示或暗示担保。鉴于 macOS 系统版本更新可能导致底层音频/媒体桥接行为变化，作者不保证在所有系统版本或第三方播放器上持续兼容；使用本项目所产生的一切风险与后果由使用者自行承担。

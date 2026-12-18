# 🎙 音频焦点 · Audio Focus (`MacAudioFocus`)

> **把 iOS 丝滑的系统级「音频焦点仲裁」原生带回 macOS。**  
> **Bring iOS-grade system-wide Audio Focus Arbitration natively to macOS.**  
> 唤醒任意麦克风毫秒级自动暂停音视频 · 多视频窗口跟随焦点独享出声 · **100% 零系统隐私授权弹窗** · 中英双语极简界面 · 内置 GitHub 自动更新。

[![Release](https://img.shields.io/github/v/release/Funning0423/MacAudioFocus?color=2574F4&label=Download)](https://github.com/Funning0423/MacAudioFocus/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Sonoma%20%2F%20Sequoia%20%2F%20Tahoe)-000000?logo=apple)](https://github.com/Funning0423/MacAudioFocus/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: Non-Commercial](https://img.shields.io/badge/License-Non--Commercial-orange.svg)](./LICENSE)

---

## 📥 立即下载 / Quick Download

- **图形安装包 (`.dmg`)**：[**点击下载 `MacAudioFocus-v4.2.0-macOS-arm64.dmg`**](https://github.com/Funning0423/MacAudioFocus/releases/download/v4.2.0/MacAudioFocus-v4.2.0-macOS-arm64.dmg)
- **绿色压缩包 (`.zip`)**：[**点击下载 `MacAudioFocus-v4.2.0-macOS-arm64.zip`**](https://github.com/Funning0423/MacAudioFocus/releases/download/v4.2.0/MacAudioFocus-v4.2.0-macOS-arm64.zip)
- **全部历史版本**：[**GitHub Releases 页面**](https://github.com/Funning0423/MacAudioFocus/releases)

---

## 🚀 安装指南（完美解决开源未公证签名的「无法打开 / 已损坏」提示）

由于本项目免费供个人非商业使用（未使用每年 \$99 的商业开发者企业签名），推荐优先使用 **方式一（终端一行命令安装）**，全程零拦截、3 秒即装即用：

### 方式一：终端一键无感安装（强烈推荐 ⭐️）

打开 macOS 自带的 **「终端 (Terminal)」**，粘贴以下命令回车（自动从 GitHub 下载最新版、清除浏览器隔离标记、安装至 `/Applications` 并启动）：

```bash
curl -fsSL https://raw.githubusercontent.com/Funning0423/MacAudioFocus/main/scripts/install.sh | bash
```

---

### 方式二：下载 `.dmg` 图形安装包手动安装

1. 下载上方的 [**`MacAudioFocus-v4.2.0-macOS-arm64.dmg`**](https://github.com/Funning0423/MacAudioFocus/releases/download/v4.2.0/MacAudioFocus-v4.2.0-macOS-arm64.dmg)，双击打开并将 **`MacAudioFocus.app`（音频焦点助手）** 拖入右侧 `Applications` 文件夹。
2. **首次打开若遇到 macOS 提示「已损坏」或「无法验证开发者」**（macOS Gatekeeper 对浏览器下载文件附加 `com.apple.quarantine` 的默认机制），任选以下一种即可永久放行：
   - **方法 A（终端一行放行）**：
     ```bash
     xattr -cr /Applications/MacAudioFocus.app && open -a /Applications/MacAudioFocus.app --args --open-settings
     ```
   - **方法 B（DMG 内置图形修复助手）**：在打开的 DMG 窗口中，**右键点击** `首次安装若提示无法打开-点此一键修复.command` → 选择 **「打开」**，脚本会自动放行并打开主界面。

---

## ✨ 为什么在 Vibe Coding 与日常创作中需要它？

在 iPhone / iPad 上，当你按住语音输入或点开第二个视频时，前一个视频会自动暂停，说完话或关掉新视频后又会自动续播。但在 **macOS** 上，所有音轨默认混在一起同时外放：

1. **AI 语音输入串音痛点**：在用 **Gemini `Speak to Window`**、**Antigravity**、**ChatGPT / Codex 语音输入** 或系统听写与 AI Agent 高频对话时，正在播放的参考视频不会自动暂停——还没开口说话，视频里的台词就全灌进了输入框。
2. **审片与后台视频双音轨打架**：后台开着抖音/B站，刚做好一段视频点开想听声音，两个音轨同时外放吵成一片，每次都得手动切窗口去暂停。

**音频焦点 (`MacAudioFocus v4.2.0`)** 将丝滑的系统级音频仲裁带到了 Mac 上：

- **🎙 麦克风唤醒即停（Mic Priority）**：硬件级监听所有内置麦、AirPods、USB 麦与 iPhone 连续互通麦克风通电状态。任何应用唤起麦克风，毫秒级自动暂停正在播放的音视频；说完松手立即自动续播（智能识别双工通话并兼容 Gemini 后台热保活）。
- **🪟 跟随窗口焦点（Follow Window Focus）**：多个视频窗口并排或切换时，视线点进哪个窗口，声音 `0ms` 自动切到哪；失焦窗口自动静音暂停，无需手动来回点暂停。
- **↩ 结束后自动续播（Focus Stack Auto-Resume）**：点击播放新视频自动将后台抖音压入等待栈静音让路；看完暂停后，自动从等待栈恢复原视频播放。
- **🛡 免打扰白名单 + 全局热键 (`⌃⌥M`) + GitHub 自动更新**：支持豁免白噪音或语音频道应用；支持 **`中 | EN` 中英双语实时切换**；内置 GitHub Releases 自动检测更新与一键热升级。
- **🔐 100% 零系统隐私授权**：**不申请录屏权限、不申请系统音频录制权限、不申请麦克风录音权限、不申请辅助功能键盘监听权限**。安装即用，零隐私顾虑。

---

## 🌍 English Summary

**Audio Focus (`MacAudioFocus`)** brings iOS-style automatic audio focus arbitration to macOS (`14.0+`) with **zero macOS TCC privacy permissions** (no Screen Recording, no Audio Capture, no Microphone recording, no Accessibility permission required):

- **Mic Auto-Pause**: Instantly pauses background media in milliseconds whenever any voice input tool (`Gemini Speak to Window`, `ChatGPT`, `Codex`, Dictation) activates the hardware microphone, and seamlessly resumes playback once you finish speaking.
- **Follow Window Focus & Focus Stack**: Clicking into another video window routes audio to the focused window immediately while muting unfocused players, and automatically resumes the previous stream when finished.
- **Bilingual (`中 | EN`) + Auto-Update**: Clean modular interface, global `⌃⌥M` Carbon shortcut, app allowlist, and built-in 1-click GitHub Releases self-updater.

**One-line install:**
```bash
curl -fsSL https://raw.githubusercontent.com/Funning0423/MacAudioFocus/main/scripts/install.sh | bash
```

---

## 🛠 从源码本地编译 / Build from Source

要求：macOS 14.0+，已安装 Xcode Command Line Tools (`xcode-select --install`)。

```bash
git clone https://github.com/Funning0423/MacAudioFocus.git
cd MacAudioFocus
chmod +x scripts/package_app.sh scripts/build_dmg.sh scripts/install.sh
./scripts/package_app.sh
./scripts/build_dmg.sh

# 安装到 /Applications 并启动
ditto dist/MacAudioFocus.app /Applications/MacAudioFocus.app
open -a /Applications/MacAudioFocus.app --args --open-settings
```

---

---

## ⭐ 支持项目 & 更多作品 · Support & More

- 如果这个工具帮你省下了时间，欢迎点击右上角 **⭐ Star** 支持持续维护与更新！
- 更多 Mac 原生效率应用、演示视频与 AI 短片，请访问我的个人作品集：[**FunnyAI (funnyai.ggff.net)**](https://funnyai.ggff.net/#works)
- 制作过程与 AI 科普短片：抖音搜索 **FunnyAI**

---

## ⚖️ 许可、不可商用与免责声明 · License, Non-Commercial Use & Disclaimer

- **非商用许可 · Non-Commercial License**：本仓库中由作者（`Funning0423`）编写的代码、脚本与文档采用 [Non-Commercial License](./LICENSE)，**仅限个人学习、研究与非商业使用**。未经作者书面授权，禁止用于任何商业用途、收费分发或商业产品集成。
- **第三方声明 · Third-Party Notices**：本项目调用 macOS 系统音频与媒体控制接口，提及的 Apple、macOS、iOS 等名称与商标归各自权利人所有。
- **免责声明 · Disclaimer**：本项目按 **“现状（AS IS）”** 提供，不附带任何明示或暗示担保。鉴于 macOS 系统版本更新可能导致底层音频/媒体桥接行为变化，作者不保证在所有系统版本或第三方播放器上持续兼容；使用本项目所产生的一切风险与后果由使用者自行承担。

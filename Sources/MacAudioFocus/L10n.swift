import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case zh = "zh"
    case en = "en"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .zh: return "中"
        case .en: return "EN"
        }
    }

    static func defaultSystemLanguage() -> AppLanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
        return preferred.hasPrefix("zh") ? .zh : .en
    }
}

/// Centralized Bilingual Copy (`中文 / English`) with Apple × OpenAI concise product tone.
struct L10n {
    let lang: AppLanguage

    private func t(_ zh: String, _ en: String) -> String {
        lang == .zh ? zh : en
    }

    // Brand & Header
    var appTitle: String { t("音频焦点", "Audio Focus") }
    var appSubtitle: String { t("让声音始终跟随你的注意力", "Sound follows your attention") }

    // Status Badges
    var statusGuarding: String { t("守护中", "Active") }
    var statusPaused: String { t("已暂停", "Paused") }
    var statusMicActive: String { t("收音中", "Listening") }

    // Hero Stage
    var stagePausedTitle: String { t("全局守护已暂停", "Protection Paused") }
    var stagePausedHint: String { t("按 ⌃⌥M 或打开右上角开关即可恢复", "Press ⌃⌥M or toggle switch to resume") }
    var stageMicTitle: String { t("正在语音输入", "Voice Input Active") }
    var stageMicHint: String { t("已自动静音后台音视频，说完即恢复", "Background media paused until you finish") }
    var stagePlayingHint: String { t("当前焦点窗口 · 独享出声", "Focused window · Playing audio") }
    var stageIdleTitle: String { t("静默待命中", "Standing By") }
    var stageIdleHint: String { t("播放音视频或唤醒麦克风时自动接管", "Ready for media playback or mic input") }
    var stageWaitingBadge: String { t("待续播", "Queued") }

    // 4 Modular Bento Cards
    var micCardTitle: String { t("麦克风即停", "Mic Auto-Pause") }
    var micCardDesc: String { t("唤醒任意麦克风即停视频，说完恢复", "Pause media when any mic wakes") }

    var focusCardTitle: String { t("跟随窗口焦点", "Window Focus") }
    var focusCardDesc: String { t("多视频同开时仅聚焦窗口出声", "Only the focused window plays") }

    var resumeCardTitle: String { t("结束自动续播", "Auto Resume") }
    var resumeCardDesc: String { t("关闭当前视频后接力恢复上一音轨", "Resume previous media on stop") }

    var allowlistCardTitle: String { t("免打扰白名单", "Allowlist") }
    var allowlistEmptyDesc: String { t("白名单应用常驻发声不被静音", "Exempt apps are never muted") }
    func allowlistCountDesc(_ count: Int) -> String {
        lang == .zh ? "已豁免 \(count) 个应用（点击图标移出）" : "\(count) exempt app\(count == 1 ? "" : "s") (click to remove)"
    }
    var addButton: String { t("添加", "Add") }
    var pickAllowlistPanelTitle: String {
        t("选择加入免打扰白名单的应用", "Select App to Exempt from Auto-Pause")
    }

    // System & Update Modules
    var shortcutLabel: String { t("全局热键", "Shortcut") }
    var launchAtLoginLabel: String { t("开机自启", "Launch at Login") }
    var autoUpdateLabel: String { t("自动更新", "Auto Check") }

    var checkUpdateButton: String { t("检查更新", "Check Update") }
    var checkingUpdateLabel: String { t("正在检查…", "Checking…") }
    var upToDateLabel: String { t("已是最新版本", "Up to date") }
    func updateAvailableButton(_ ver: String) -> String {
        t("一键更新 v\(ver)", "Update to v\(ver)")
    }
    func updatingProgressLabel(_ pct: Int) -> String {
        t("正在下载更新 \(pct)%…", "Updating \(pct)%…")
    }
    var updateFailedLabel: String { t("连接失败，前往 GitHub", "Open GitHub Releases") }

    // Footer & Menus
    var zeroPermFooter: String { t("零隐私授权 · 纯本地运行", "Zero Permissions · 100% Local") }
    var githubLabel: String { "GitHub" }
    var quitAppButton: String { t("退出", "Quit") }
    var openSettingsMenu: String { t("打开主界面…", "Open Audio Focus…") }
    func toggleGuardMenu() -> String { t("切换全局守护 (⌃⌥M)", "Toggle Protection (⌃⌥M)") }

    func waitingForApp(_ name: String) -> String {
        t("待恢复：\(name)", "Queued: \(name)")
    }
}

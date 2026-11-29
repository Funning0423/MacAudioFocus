import Foundation
import AppKit
import Combine
import Darwin

enum StackExpireOption: Int, CaseIterable, Identifiable {
    case unlimited = 0
    case minutes15 = 900
    case minutes30 = 1800

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .unlimited: return "不限时恢复"
        case .minutes15: return "15 分钟内"
        case .minutes30: return "30 分钟内"
        }
    }

    var detailTitle: String {
        switch self {
        case .unlimited: return "始终自动恢复（不限时长）"
        case .minutes15: return "15 分钟内自动恢复（超时不打扰）"
        case .minutes30: return "30 分钟内自动恢复"
        }
    }
}

enum MicReleaseDelayOption: String, CaseIterable, Identifiable {
    case fast = "0.45"
    case balanced = "0.80"
    case relaxed = "1.40"

    var id: String { rawValue }

    var seconds: Double {
        Double(rawValue) ?? 0.80
    }

    var title: String {
        switch self {
        case .fast: return "极速 0.45s"
        case .balanced: return "均衡 0.8s（推荐）"
        case .relaxed: return "从容 1.4s（防断句）"
        }
    }
}

struct WhitelistAppItem: Codable, Equatable, Identifiable {
    var id: String { bundleID.lowercased() }
    let bundleID: String
    let displayName: String
    let appPath: String
}

struct MediaAppDisplayInfo: Equatable, Identifiable {
    var id: Int32 { pid }
    let pid: Int32
    let bundleID: String
    let displayName: String
    let appPath: String

    var icon: NSImage {
        AppIconCache.shared.icon(forAppPath: appPath, pid: pid, bundleID: bundleID)
    }
}

enum FocusEventKind: String {
    case mic
    case focus
    case resume
    case system
}

struct FocusEventRecord: Identifiable {
    let id = UUID()
    let timeString: String
    let kind: FocusEventKind
    let message: String
}

final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    func icon(forAppPath appPath: String, pid: Int32 = 0, bundleID: String = "") -> NSImage {
        let key = !appPath.isEmpty ? appPath : (!bundleID.isEmpty ? bundleID : "pid:\(pid)")
        if let cached = cache[key] {
            return cached
        }
        let img: NSImage
        if !appPath.isEmpty && FileManager.default.fileExists(atPath: appPath) {
            img = NSWorkspace.shared.icon(forFile: appPath)
        } else if pid > 0, let running = NSRunningApplication(processIdentifier: pid), let rIcon = running.icon {
            img = rIcon
        } else if !bundleID.isEmpty,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            img = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            img = NSWorkspace.shared.icon(for: .applicationBundle)
        }
        img.size = NSSize(width: 64, height: 64)
        if cache.count > 64 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = img
        return img
    }
}

final class AppStateStore: ObservableObject {
    static let shared = AppStateStore()

    private let defaults = UserDefaults.standard

    @Published var masterEnabled: Bool {
        didSet {
            defaults.set(masterEnabled, forKey: "masterEnabled")
            onSettingsChanged?()
        }
    }

    @Published var micPauseEnabled: Bool {
        didSet {
            defaults.set(micPauseEnabled, forKey: "micPauseEnabled")
            onSettingsChanged?()
        }
    }

    @Published var singleFocusEnabled: Bool {
        didSet {
            defaults.set(singleFocusEnabled, forKey: "singleFocusEnabled")
            onSettingsChanged?()
        }
    }

    @Published var stackAutoResumeEnabled: Bool {
        didSet {
            defaults.set(stackAutoResumeEnabled, forKey: "stackAutoResumeEnabled")
            onSettingsChanged?()
        }
    }

    @Published var stackExpireSeconds: Int {
        didSet {
            defaults.set(stackExpireSeconds, forKey: "stackExpireSeconds")
            onSettingsChanged?()
        }
    }

    @Published var micReleaseDelayOption: MicReleaseDelayOption {
        didSet {
            defaults.set(micReleaseDelayOption.rawValue, forKey: "micReleaseDelayOption")
            onSettingsChanged?()
        }
    }

    @Published var globalHotkeyEnabled: Bool {
        didSet {
            defaults.set(globalHotkeyEnabled, forKey: "globalHotkeyEnabled")
            onHotkeySettingChanged?()
        }
    }

    @Published var showMenuBarIcon: Bool {
        didSet {
            defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon")
            onMenuBarVisibilityChanged?()
        }
    }

    @Published var whitelistedApps: [WhitelistAppItem] {
        didSet {
            if let data = try? JSONEncoder().encode(whitelistedApps) {
                defaults.set(data, forKey: "whitelistedAppsV4")
            }
            onSettingsChanged?()
        }
    }

    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: "appLanguage")
            onLanguageChanged?()
        }
    }

    @Published var autoCheckUpdates: Bool {
        didSet {
            defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates")
            UpdateManager.shared.configureAutoCheck(enabled: autoCheckUpdates)
        }
    }

    var l10n: L10n {
        L10n(lang: language)
    }

    @Published var launchAtLogin: Bool = true
    @Published var selectedTabRaw: String = "overview"
    @Published var currentFocusApp: MediaAppDisplayInfo? = nil
    @Published var currentFocusAppName: String = "暂无正在播放的媒体"
    @Published var waitingStackApps: [MediaAppDisplayInfo] = []
    @Published var waitingStackText: String = "无"
    @Published var recentSeenMediaApps: [MediaAppDisplayInfo] = []

    @Published var isMicInterrupting: Bool = false
    @Published var activeMicDescription: String = ""
    @Published var hardwareMicNames: [String] = []
    @Published var audioCaptureAuthorized: Bool? = nil

    @Published var micProtectCount: Int {
        didSet { defaults.set(micProtectCount, forKey: "statsMicProtectCount") }
    }
    @Published var focusSwitchCount: Int {
        didSet { defaults.set(focusSwitchCount, forKey: "statsFocusSwitchCount") }
    }
    @Published var memoryFootprintMB: Double = 9.2

    @Published var recentEvents: [FocusEventRecord] = []

    var onSettingsChanged: (() -> Void)?
    var onMenuBarVisibilityChanged: (() -> Void)?
    var onHotkeySettingChanged: (() -> Void)?
    var onLanguageChanged: (() -> Void)?

    var micReleaseDelaySeconds: Double {
        micReleaseDelayOption.seconds
    }

    private let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private init() {
        if let savedLang = defaults.string(forKey: "appLanguage"),
           let parsed = AppLanguage(rawValue: savedLang) {
            self.language = parsed
        } else {
            self.language = AppLanguage.defaultSystemLanguage()
        }
        self.autoCheckUpdates = defaults.object(forKey: "autoCheckUpdates") == nil ? true : defaults.bool(forKey: "autoCheckUpdates")

        self.masterEnabled = defaults.object(forKey: "masterEnabled") == nil ? true : defaults.bool(forKey: "masterEnabled")
        self.micPauseEnabled = defaults.object(forKey: "micPauseEnabled") == nil ? true : defaults.bool(forKey: "micPauseEnabled")
        self.singleFocusEnabled = defaults.object(forKey: "singleFocusEnabled") == nil ? true : defaults.bool(forKey: "singleFocusEnabled")
        self.stackAutoResumeEnabled = defaults.object(forKey: "stackAutoResumeEnabled") == nil ? true : defaults.bool(forKey: "stackAutoResumeEnabled")
        self.stackExpireSeconds = defaults.object(forKey: "stackExpireSeconds") == nil ? 0 : defaults.integer(forKey: "stackExpireSeconds")
        let rawDelay = defaults.string(forKey: "micReleaseDelayOption") ?? MicReleaseDelayOption.balanced.rawValue
        self.micReleaseDelayOption = MicReleaseDelayOption(rawValue: rawDelay) ?? .balanced
        self.globalHotkeyEnabled = defaults.object(forKey: "globalHotkeyEnabled") == nil ? true : defaults.bool(forKey: "globalHotkeyEnabled")
        self.showMenuBarIcon = defaults.object(forKey: "showMenuBarIcon") == nil ? true : defaults.bool(forKey: "showMenuBarIcon")

        if let data = defaults.data(forKey: "whitelistedAppsV4"),
           let decoded = try? JSONDecoder().decode([WhitelistAppItem].self, from: data) {
            self.whitelistedApps = decoded
        } else {
            self.whitelistedApps = []
        }

        self.micProtectCount = defaults.integer(forKey: "statsMicProtectCount")
        self.focusSwitchCount = defaults.integer(forKey: "statsFocusSwitchCount")
        refreshMemoryFootprint()
    }

    func isWhitelisted(bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        let lower = bundleID.lowercased()
        return whitelistedApps.contains { $0.bundleID.lowercased() == lower }
    }

    func addWhitelistApp(bundleID: String, displayName: String, appPath: String) {
        guard !bundleID.isEmpty, !isWhitelisted(bundleID: bundleID) else { return }
        whitelistedApps.append(WhitelistAppItem(bundleID: bundleID, displayName: displayName, appPath: appPath))
        recordEvent("已将「\(displayName)」加入免打扰白名单", kind: .system)
    }

    func removeWhitelistApp(bundleID: String) {
        let lower = bundleID.lowercased()
        if let removed = whitelistedApps.first(where: { $0.bundleID.lowercased() == lower }) {
            whitelistedApps.removeAll { $0.bundleID.lowercased() == lower }
            recordEvent("已将「\(removed.displayName)」移出免打扰白名单", kind: .system)
        }
    }

    func noteSeenMediaApp(_ info: MediaAppDisplayInfo) {
        guard !info.bundleID.isEmpty else { return }
        var updated = recentSeenMediaApps.filter { $0.bundleID.lowercased() != info.bundleID.lowercased() }
        updated.insert(info, at: 0)
        if updated.count > 8 {
            updated = Array(updated.prefix(8))
        }
        recentSeenMediaApps = updated
    }

    func recordEvent(_ message: String, kind: FocusEventKind = .system) {
        let entry = FocusEventRecord(
            timeString: timeFormatter.string(from: Date()),
            kind: kind,
            message: message
        )
        let apply = {
            self.recentEvents.insert(entry, at: 0)
            if self.recentEvents.count > 30 {
                self.recentEvents.removeLast(self.recentEvents.count - 30)
            }
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    func clearEvents() {
        recentEvents.removeAll()
    }

    func refreshMemoryFootprint() {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let mb = Double(info.phys_footprint) / (1024.0 * 1024.0)
            memoryFootprintMB = max(1.0, (mb * 10).rounded() / 10.0)
        }
    }
}

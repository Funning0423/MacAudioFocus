import Foundation
import ServiceManagement
import AppKit

/// Dual-Engine Login Item & Auto-Start Manager:
/// 1. Registers `SMAppService.mainApp` so the app appears natively in macOS "系统设置 -> 通用 -> 登录项与扩展 -> 在登录时打开".
/// 2. Writes `~/Library/LaunchAgents/com.shineanl.mac-audio-focus.plist` with `--launched-at-login` and crash-recovery `KeepAlive` (`SuccessfulExit = false`),
///    ensuring 100% reliable silent background startup on reboot/re-login without popping open a window at boot, while allowing clean manual Quit.
final class LaunchAtLoginManager {
    static let shared = LaunchAtLoginManager()
    static let agentLabel = "com.shineanl.mac-audio-focus"

    private var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.agentLabel).plist")
    }

    private let installedExecutablePath = "/Applications/MacAudioFocus.app/Contents/MacOS/MacAudioFocus"

    private init() {}

    var isEnabled: Bool {
        let smStatus = SMAppService.mainApp.status
        let plistExists = FileManager.default.fileExists(atPath: plistURL.path)
        return smStatus == .enabled || plistExists
    }

    var statusDescription: String {
        let smStatus = SMAppService.mainApp.status
        let plistExists = FileManager.default.fileExists(atPath: plistURL.path)
        if smStatus == .requiresApproval {
            return "需在「系统设置 → 登录项」中允许后台运行"
        }
        if smStatus == .enabled && plistExists {
            return "已启用（系统登录项 + LaunchAgent 守护双保险）"
        }
        if smStatus == .enabled || plistExists {
            return "已启用开机自动启动"
        }
        return "已关闭开机自动启动"
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        let fm = FileManager.default
        let agentsDir = plistURL.deletingLastPathComponent()
        try? fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)

        if enabled {
            // 1. Register in macOS System Settings -> General -> Login Items ("Open at Login")
            do {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } catch {
                DaemonLogger.shared.log("SMAppService 注册提示: \(error.localizedDescription)")
            }

            // 2. Write LaunchAgent plist with `--launched-at-login` and `SuccessfulExit = false`
            let execPath = fm.fileExists(atPath: installedExecutablePath)
                ? installedExecutablePath
                : (Bundle.main.executablePath ?? installedExecutablePath)

            let plist: [String: Any] = [
                "Label": Self.agentLabel,
                "ProgramArguments": [execPath, "--launched-at-login"],
                "RunAtLoad": true,
                "KeepAlive": [
                    "SuccessfulExit": false
                ],
                "ProcessType": "Interactive"
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
            DaemonLogger.shared.log("已开启开机自动启动 (SMAppService=\(SMAppService.mainApp.status.rawValue), LaunchAgent=\(plistURL.path))")
        } else {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                DaemonLogger.shared.log("SMAppService 取消注册提示: \(error.localizedDescription)")
            }

            if fm.fileExists(atPath: plistURL.path) {
                try? fm.removeItem(at: plistURL)
            }
            DaemonLogger.shared.log("已关闭开机自动启动")
        }

        AppStateStore.shared.launchAtLogin = self.isEnabled
        return self.isEnabled == enabled
    }

    func openSystemLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

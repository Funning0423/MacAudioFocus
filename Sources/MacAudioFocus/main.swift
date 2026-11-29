import AppKit
import Foundation

let args = CommandLine.arguments
let launchedAtLogin = args.contains("--launched-at-login")

let bundleID = Bundle.main.bundleIdentifier ?? "com.shineanl.mac-audio-focus"
let myPID = ProcessInfo.processInfo.processIdentifier
let existingApps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != myPID && !$0.isTerminated }

if let existing = existingApps.first {
    // If another instance was NOT started via `--launched-at-login` (i.e. user explicitly opened the app!),
    // AND the existing instance wasn't just spawned within the same boot second (< 6s), tell it to open the Settings window!
    let existingUptime = existing.launchDate.map { Date().timeIntervalSince($0) } ?? 999.0
    if !launchedAtLogin && existingUptime > 6.0 {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.shineanl.mac-audio-focus.openSettings"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        Thread.sleep(forTimeInterval: 0.1)
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate(launchedSilentlyAtLogin: launchedAtLogin)
app.delegate = delegate
app.run()

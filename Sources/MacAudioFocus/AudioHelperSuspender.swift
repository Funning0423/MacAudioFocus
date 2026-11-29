import Foundation
import Darwin

/// Zero-Permission Per-App Audio Subprocess Suspender:
/// Safely suspends (`SIGSTOP`) and resumes (`SIGCONT`) ONLY isolated non-UI audio utility subprocesses
/// (such as Chromium/Electron/CEF `audio.mojom.AudioService` helpers in Douyin, Antigravity, Chrome, Arc, Edge, Bilibili, ChatGPT, Spotify).
/// - Requires ZERO macOS TCC permissions (no Screen Recording, no System Audio Capture, no Accessibility).
/// - Never touches main UI processes, GPU compositors, or WebKit.GPU, so application windows remain 100% responsive.
/// - Crash-safe: persists suspended helper PIDs in UserDefaults and automatically resumes any leftover PID on next startup or exit.
final class AudioHelperSuspender {
    static let shared = AudioHelperSuspender()

    private let defaults = UserDefaults.standard
    private let crashRecoveryKey = "SuspendedAudioHelperPIDsV4"
    private let myPID = ProcessInfo.processInfo.processIdentifier

    /// Maps `hostPID -> Set<audioHelperPID>`
    private var suspendedByHost: [Int32: Set<Int32>] = [:]

    private init() {
        recoverStaleSuspendedHelpersOnLaunch()
    }

    @discardableResult
    func suspendHelpers(_ helperPIDs: [Int32], forHostPID hostPID: Int32) -> Bool {
        let safePIDs = helperPIDs.filter { pid in
            pid > 1 && pid != hostPID && pid != myPID && kill(pid, 0) == 0
        }
        guard !safePIDs.isEmpty else { return false }

        var set = suspendedByHost[hostPID] ?? []
        var anySuspended = false
        for pid in safePIDs {
            if kill(pid, SIGSTOP) == 0 {
                set.insert(pid)
                anySuspended = true
            }
        }
        if !set.isEmpty {
            suspendedByHost[hostPID] = set
            persistCrashSnapshot()
        }
        return anySuspended
    }

    func resumeHostPID(_ hostPID: Int32) {
        guard let set = suspendedByHost.removeValue(forKey: hostPID) else { return }
        for pid in set {
            _ = kill(pid, SIGCONT)
        }
        persistCrashSnapshot()
    }

    func resumeAllSynchronously() {
        for (_, set) in suspendedByHost {
            for pid in set {
                _ = kill(pid, SIGCONT)
            }
        }
        suspendedByHost.removeAll()
        defaults.removeObject(forKey: crashRecoveryKey)
    }

    private func persistCrashSnapshot() {
        let allPIDs = Array(Set(suspendedByHost.values.flatMap { $0 }))
        if allPIDs.isEmpty {
            defaults.removeObject(forKey: crashRecoveryKey)
        } else {
            defaults.set(allPIDs, forKey: crashRecoveryKey)
        }
    }

    private func recoverStaleSuspendedHelpersOnLaunch() {
        guard let saved = defaults.array(forKey: crashRecoveryKey) as? [Int32], !saved.isEmpty else {
            return
        }
        defaults.removeObject(forKey: crashRecoveryKey)
        for pid in saved where pid > 1 && pid != myPID {
            if isSafeAudioHelperProcess(pid: pid) {
                _ = kill(pid, SIGCONT)
                DaemonLogger.shared.log("已自动恢复上次异常退出遗留挂起的音频子进程 pid=\(pid)")
            }
        }
    }

    private func isSafeAudioHelperProcess(pid: Int32) -> Bool {
        let buf = UnsafeMutablePointer<CChar>.allocate(capacity: Int(MAXPATHLEN) * 4)
        defer { buf.deallocate() }
        let len = proc_pidpath(pid, buf, UInt32(MAXPATHLEN) * 4)
        guard len > 0 else { return false }
        let path = String(cString: buf)
        return path.contains("Helper") || path.contains("Aperitif") || path.contains("Plugin")
    }
}

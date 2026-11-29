import Foundation
import AppKit
import Darwin
import MediaRemoteBridge

struct StackedMediaEntry {
    let app: HostMediaApp
    let pausedAt: Date
}

/// Zero-Permission Window-Focus-Aware Audio Focus & Microphone Interruption Arbitrator:
/// - Requires ZERO macOS TCC permissions (no Screen Recording, no System Audio Capture, no Accessibility).
/// - Combines guarded MediaRemote commands + zero-permission AudioService subprocess suspension (`SIGSTOP`/`SIGCONT`)
///   + hardware speaker fallback during dictation.
final class AudioFocusArbitrator: NSObject {
    private let mrCommandPlay: UInt32 = 0
    private let mrCommandPause: UInt32 = 1

    private let audioMonitor = SystemAudioMonitor()
    private let helperSuspender = AudioHelperSuspender.shared
    private let fallbackMute = FallbackMuteController()
    private let store = AppStateStore.shared

    private var activeMediaHolder: HostMediaApp?
    private var focusStack: [StackedMediaEntry] = []
    private var micInterruptedApps: [HostMediaApp] = []

    private var isMicInterrupted: Bool = false
    private var activeMicBundleRoots: Set<String> = []
    private var frontmostAppPID: Int32 = 0
    private var wakeGraceUntil: Date = .distantPast

    private var inFlightPauses: [Int32: Date] = [:]
    private var inFlightPlays: [Int32: Date] = [:]
    private var confirmedPausedPIDs: Set<Int32> = []

    private var focusSuspendedPIDs: Set<Int32> = []
    private var micSuspendedPIDs: Set<Int32> = []
    private var stoppedStreamWhileSuspended: Set<Int32> = []

    private var challengerConfirmTimers: [Int32: Timer] = [:]
    private var stackPopResumeTimer: Timer?
    private var fallbackMuteCheckTimer: Timer?
    private var resumeRetryTimers: [Timer] = []

    private let ignoredFrontmostBundles: Set<String> = [
        "com.shineanl.mac-audio-focus",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.usernotificationcenter",
        "com.apple.securityagent",
        "com.apple.coreservices.uiagent",
        "com.apple.dock",
        "com.apple.spotlight",
        "com.apple.systemuiserver"
    ]

    func start() {
        if let front = NSWorkspace.shared.frontmostApplication,
           !isIgnoredFrontmostApp(front) {
            frontmostAppPID = front.processIdentifier
        }
        wireMonitor()
        audioMonitor.start()
        syncStoreDisplay()
        store.recordEvent("音频焦点已启动", kind: .system)
        DaemonLogger.shared.log("MacAudioFocus v4.1 零权限音频焦点仲裁服务已启动 (初始前台 pid=\(frontmostAppPID))")
    }

    func stop() {
        for (_, t) in challengerConfirmTimers { t.invalidate() }
        challengerConfirmTimers.removeAll()
        cancelResumeRetries()
        stackPopResumeTimer?.invalidate()
        fallbackMuteCheckTimer?.invalidate()
        audioMonitor.stop()
        helperSuspender.resumeAllSynchronously()
        focusSuspendedPIDs.removeAll()
        micSuspendedPIDs.removeAll()
        stoppedStreamWhileSuspended.removeAll()
        fallbackMute.restoreIfNeeded(reason: "服务退出保护恢复")
    }

    private func cancelResumeRetries() {
        for t in resumeRetryTimers { t.invalidate() }
        resumeRetryTimers.removeAll()
    }

    private func isIgnoredFrontmostApp(_ app: NSRunningApplication) -> Bool {
        let bid = app.bundleIdentifier?.lowercased() ?? ""
        return ignoredFrontmostBundles.contains(bid)
    }

    private func wireMonitor() {
        store.onSettingsChanged = { [weak self] in
            guard let self = self else { return }
            for app in self.audioMonitor.currentActiveOutputApps() where self.store.isWhitelisted(bundleID: app.hostBundleID) {
                let wasFocus = self.focusSuspendedPIDs.remove(app.hostPID) != nil
                let wasMic = self.micSuspendedPIDs.remove(app.hostPID) != nil
                if wasFocus || wasMic {
                    self.helperSuspender.resumeHostPID(app.hostPID)
                }
                self.focusStack.removeAll { $0.app.hostPID == app.hostPID }
            }

            if !self.store.masterEnabled || !self.store.micPauseEnabled {
                if self.isMicInterrupted {
                    self.endMicInterruption(reason: "用户关闭麦克风自动暂停开关")
                }
            }
            if !self.store.masterEnabled || !self.store.singleFocusEnabled {
                for pid in Array(self.focusSuspendedPIDs) {
                    if !self.micSuspendedPIDs.contains(pid) {
                        self.helperSuspender.resumeHostPID(pid)
                    }
                }
                self.focusSuspendedPIDs.removeAll()
                self.stoppedStreamWhileSuspended.removeAll()
            }
            if !self.store.masterEnabled || !self.store.stackAutoResumeEnabled {
                self.focusStack.removeAll()
            }
            self.syncStoreDisplay()
        }

        audioMonitor.onHardwareMicsUpdated = { [weak self] names in
            self?.store.hardwareMicNames = names
        }

        audioMonitor.onAudioServerRestarted = { [weak self] in
            guard let self = self else { return }
            self.helperSuspender.resumeAllSynchronously()
            self.focusSuspendedPIDs.removeAll()
            self.micSuspendedPIDs.removeAll()
            self.stoppedStreamWhileSuspended.removeAll()
        }

        audioMonitor.onMicStateChanged = { [weak self] active, micBundles, reason in
            guard let self = self else { return }
            if active {
                guard self.store.masterEnabled && self.store.micPauseEnabled else { return }
                self.beginMicInterruption(micBundles: micBundles, reason: reason)
            } else {
                if self.isMicInterrupted {
                    self.endMicInterruption(reason: reason)
                }
            }
        }

        audioMonitor.onOutputAppsChanged = { [weak self] outputApps in
            self?.handleOutputAppsChanged(outputApps)
        }

        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(self, selector: #selector(handleAppActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleAppTerminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleSystemWillSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleSystemDidWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
    }

    // MARK: - Sleep / Wake Resilience

    @objc private func handleSystemWillSleep(_ note: Notification) {
        DaemonLogger.shared.log("系统即将进入休眠，恢复挂起进程与清空旧栈")
        for (_, t) in challengerConfirmTimers { t.invalidate() }
        challengerConfirmTimers.removeAll()
        cancelResumeRetries()
        stackPopResumeTimer?.invalidate()
        stackPopResumeTimer = nil
        fallbackMuteCheckTimer?.invalidate()
        fallbackMuteCheckTimer = nil

        helperSuspender.resumeAllSynchronously()
        focusSuspendedPIDs.removeAll()
        micSuspendedPIDs.removeAll()
        stoppedStreamWhileSuspended.removeAll()
        focusStack.removeAll()
        micInterruptedApps.removeAll()
        activeMediaHolder = nil
        fallbackMute.restoreIfNeeded(reason: "系统休眠恢复保护")
        syncStoreDisplay()
    }

    @objc private func handleSystemDidWake(_ note: Notification) {
        wakeGraceUntil = Date().addingTimeInterval(3.5)
        syncStoreDisplay()
    }

    // MARK: - Window Focus Tracking

    @objc private func handleAppActivated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        guard !isIgnoredFrontmostApp(app) else { return }

        let newFrontPID = app.processIdentifier
        guard newFrontPID > 0 else { return }
        frontmostAppPID = newFrontPID

        inFlightPauses.removeValue(forKey: newFrontPID)
        confirmedPausedPIDs.remove(newFrontPID)

        guard store.masterEnabled, store.singleFocusEnabled, !isMicInterrupted else { return }

        let rawOutputs = audioMonitor.currentActiveOutputApps()
            .filter { !store.isWhitelisted(bundleID: $0.hostBundleID) }

        if activeMediaHolder?.hostPID != newFrontPID,
           let focusedMediaApp = rawOutputs.first(where: { $0.hostPID == newFrontPID }) {
            challengerConfirmTimers.removeValue(forKey: newFrontPID)?.invalidate()
            DaemonLogger.shared.log("窗口焦点切换至活跃媒体 [\(focusedMediaApp.displayName)] (pid=\(newFrontPID)) -> 立即恢复其声音并暂停失焦应用")
            promoteToActiveFocus(focusedMediaApp, reason: "窗口切回前台")
            return
        }

        if focusSuspendedPIDs.remove(newFrontPID) != nil {
            stoppedStreamWhileSuspended.remove(newFrontPID)
            if !micSuspendedPIDs.contains(newFrontPID) {
                helperSuspender.resumeHostPID(newFrontPID)
            }
        }
    }

    @objc private func handleAppTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let deadPID = app.processIdentifier
        challengerConfirmTimers.removeValue(forKey: deadPID)?.invalidate()
        let wasFocus = focusSuspendedPIDs.remove(deadPID) != nil
        let wasMic = micSuspendedPIDs.remove(deadPID) != nil
        if wasFocus || wasMic {
            helperSuspender.resumeHostPID(deadPID)
        }
        stoppedStreamWhileSuspended.remove(deadPID)
        focusStack.removeAll { $0.app.hostPID == deadPID }
        micInterruptedApps.removeAll { $0.hostPID == deadPID }

        if activeMediaHolder?.hostPID == deadPID {
            let deadName = activeMediaHolder?.displayName ?? "\(deadPID)"
            activeMediaHolder = nil
            syncStoreDisplay()
            if store.masterEnabled && store.stackAutoResumeEnabled && !isMicInterrupted && !focusStack.isEmpty && Date() >= wakeGraceUntil {
                scheduleStackPopResume(delay: 0.15, previousName: deadName)
            }
        } else {
            syncStoreDisplay()
        }
    }

    // MARK: - Rule 1: System-Wide Microphone Interruption

    private func beginMicInterruption(micBundles: Set<String>, reason: String) {
        isMicInterrupted = true
        activeMicBundleRoots = micBundles
        store.isMicInterrupting = true
        store.activeMicDescription = reason

        for (_, t) in challengerConfirmTimers { t.invalidate() }
        challengerConfirmTimers.removeAll()
        cancelResumeRetries()
        stackPopResumeTimer?.invalidate()
        stackPopResumeTimer = nil
        micInterruptedApps.removeAll()

        let liveOutputs = audioMonitor.currentActiveOutputApps()
            .filter { !store.isWhitelisted(bundleID: $0.hostBundleID) }
        var targets: [HostMediaApp] = []
        var seen = Set<Int32>()

        for app in liveOutputs where !focusSuspendedPIDs.contains(app.hostPID) {
            if seen.insert(app.hostPID).inserted {
                targets.append(app)
            }
        }

        if targets.isEmpty,
           let holder = activeMediaHolder,
           !store.isWhitelisted(bundleID: holder.hostBundleID),
           !focusSuspendedPIDs.contains(holder.hostPID),
           isProcessAlive(holder.hostPID),
           liveOutputs.contains(where: { $0.hostPID == holder.hostPID }) {
            targets.append(holder)
        }

        if !targets.isEmpty {
            store.micProtectCount += 1
        }

        for target in targets {
            micInterruptedApps.append(target)
            let root = SystemAudioMonitor.bundleFamilyRoot(target.hostBundleID)
            let sameAsMicApp = !root.isEmpty && micBundles.contains(root)
            sendPauseForMic(to: target, alsoSuspendHelper: !sameAsMicApp, reason: "麦克风唤醒 (\(reason))")
            store.recordEvent("麦克风开启 · 已暂停「\(target.displayName)」", kind: .mic)
        }

        syncStoreDisplay()
        scheduleFallbackMuteCheck(delay: 0.30)
    }

    private func scheduleFallbackMuteCheck(delay: TimeInterval) {
        fallbackMuteCheckTimer?.invalidate()
        fallbackMuteCheckTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self = self, self.isMicInterrupted, self.store.masterEnabled, self.store.micPauseEnabled else { return }
            let liveOutputs = self.audioMonitor.currentActiveOutputApps()
                .filter { !self.store.isWhitelisted(bundleID: $0.hostBundleID) }
            let isTwoWayVoiceCall = liveOutputs.contains { app in
                let root = SystemAudioMonitor.bundleFamilyRoot(app.hostBundleID)
                return !root.isEmpty && self.activeMicBundleRoots.contains(root)
            }
            if isTwoWayVoiceCall {
                return
            }
            let unmutedLeaking = liveOutputs.filter {
                !self.focusSuspendedPIDs.contains($0.hostPID) && !self.micSuspendedPIDs.contains($0.hostPID)
            }
            if !unmutedLeaking.isEmpty {
                let names = unmutedLeaking.map { $0.displayName }.joined(separator: ",")
                self.fallbackMute.muteIfNeeded(reason: "录音期间静音保护（\(names)）")
            }
        }
        if let t = fallbackMuteCheckTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func endMicInterruption(reason: String) {
        isMicInterrupted = false
        activeMicBundleRoots.removeAll()
        store.isMicInterrupting = false
        store.activeMicDescription = ""
        fallbackMuteCheckTimer?.invalidate()
        fallbackMuteCheckTimer = nil

        for pid in Array(micSuspendedPIDs) {
            if !focusSuspendedPIDs.contains(pid) {
                helperSuspender.resumeHostPID(pid)
            }
        }
        micSuspendedPIDs.removeAll()
        fallbackMute.restoreIfNeeded(reason: "麦克风结束 (\(reason))")

        let resumable = micInterruptedApps.filter { isProcessAlive($0.hostPID) && !focusSuspendedPIDs.contains($0.hostPID) }
        micInterruptedApps.removeAll()

        if let primary = resumable.last, store.masterEnabled {
            activeMediaHolder = primary
            sendPlay(to: primary, reason: "麦克风释放自动续播 (\(reason))")
            store.recordEvent("麦克风结束 · 已恢复「\(primary.displayName)」", kind: .resume)
            syncStoreDisplay()
        } else {
            syncStoreDisplay()
            handleOutputAppsChanged(audioMonitor.currentActiveOutputApps())
        }
    }

    // MARK: - Rule 2: Window-Focus-First Single Media Focus Stack

    private func handleOutputAppsChanged(_ allRawApps: [HostMediaApp]) {
        for app in allRawApps {
            store.noteSeenMediaApp(app.displayInfo)
        }

        let rawOutputApps = allRawApps.filter { !store.isWhitelisted(bundleID: $0.hostBundleID) }
        pruneExpiredInFlight()
        pruneStack()

        guard store.masterEnabled else {
            activeMediaHolder = rawOutputApps.first
            syncStoreDisplay()
            return
        }

        if isMicInterrupted {
            for pid in Array(micSuspendedPIDs) {
                let helpers = audioMonitor.suspendableAudioHelperPIDs(forHostPID: pid)
                if !helpers.isEmpty {
                    helperSuspender.suspendHelpers(helpers, forHostPID: pid)
                }
            }
            scheduleFallbackMuteCheck(delay: 0.25)
            return
        }

        let rawPIDs = Set(rawOutputApps.map { $0.hostPID })
        confirmedPausedPIDs = confirmedPausedPIDs.intersection(rawPIDs)

        for suspPID in Array(focusSuspendedPIDs) {
            if !rawPIDs.contains(suspPID) {
                stoppedStreamWhileSuspended.insert(suspPID)
            } else {
                let canReclaimFromStoppedStream = stoppedStreamWhileSuspended.contains(suspPID) &&
                    (suspPID == frontmostAppPID || activeMediaHolder == nil)
                if canReclaimFromStoppedStream {
                    stoppedStreamWhileSuspended.remove(suspPID)
                    focusSuspendedPIDs.remove(suspPID)
                    helperSuspender.resumeHostPID(suspPID)
                } else {
                    let helpers = audioMonitor.suspendableAudioHelperPIDs(forHostPID: suspPID)
                    if !helpers.isEmpty {
                        helperSuspender.suspendHelpers(helpers, forHostPID: suspPID)
                    }
                }
            }
        }

        let playingApps = rawOutputApps.filter {
            inFlightPauses[$0.hostPID] == nil &&
            !confirmedPausedPIDs.contains($0.hostPID) &&
            !focusSuspendedPIDs.contains($0.hostPID)
        }

        let playingPIDs = Set(playingApps.map { $0.hostPID })
        for (pid, timer) in Array(challengerConfirmTimers) where !playingPIDs.contains(pid) {
            timer.invalidate()
            challengerConfirmTimers.removeValue(forKey: pid)
        }

        if playingApps.isEmpty {
            if let holder = activeMediaHolder, inFlightPlays[holder.hostPID] != nil {
                return
            }

            if let prevHolder = activeMediaHolder {
                if store.stackAutoResumeEnabled && !focusStack.isEmpty && Date() >= wakeGraceUntil {
                    let delay: TimeInterval = isProcessAlive(prevHolder.hostPID) ? 0.65 : 0.15
                    scheduleStackPopResume(delay: delay, previousName: prevHolder.displayName)
                } else {
                    DaemonLogger.shared.log("媒体已停止播放: [\(prevHolder.displayName)] (pid=\(prevHolder.hostPID))")
                    activeMediaHolder = nil
                    syncStoreDisplay()
                }
            }
            return
        }

        stackPopResumeTimer?.invalidate()
        stackPopResumeTimer = nil

        if activeMediaHolder == nil && playingApps.count == 1 {
            let delay: TimeInterval = (playingApps[0].hostPID == frontmostAppPID) ? 0.10 : 0.30
            scheduleChallengerConfirmation(for: playingApps[0], delay: delay)
            return
        }

        if playingApps.count == 1, let holder = activeMediaHolder, playingApps[0].hostPID == holder.hostPID {
            syncStoreDisplay()
            return
        }

        for app in playingApps where app.hostPID != activeMediaHolder?.hostPID {
            let delay: TimeInterval = (app.hostPID == frontmostAppPID) ? 0.12 : 0.45
            scheduleChallengerConfirmation(for: app, delay: delay)
        }
    }

    private func scheduleChallengerConfirmation(for challenger: HostMediaApp, delay: TimeInterval) {
        guard challengerConfirmTimers[challenger.hostPID] == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.challengerConfirmTimers.removeValue(forKey: challenger.hostPID)
            guard self.store.masterEnabled, !self.isMicInterrupted else { return }

            let liveNow = self.audioMonitor.currentActiveOutputApps().filter {
                !self.store.isWhitelisted(bundleID: $0.hostBundleID) &&
                self.inFlightPauses[$0.hostPID] == nil &&
                !self.confirmedPausedPIDs.contains($0.hostPID) &&
                !self.focusSuspendedPIDs.contains($0.hostPID)
            }
            guard let confirmedChallenger = liveNow.first(where: { $0.hostPID == challenger.hostPID }) else {
                return
            }

            if self.store.singleFocusEnabled,
               let holder = self.activeMediaHolder,
               holder.hostPID != confirmedChallenger.hostPID,
               holder.hostPID == self.frontmostAppPID,
               confirmedChallenger.hostPID != self.frontmostAppPID,
               liveNow.contains(where: { $0.hostPID == holder.hostPID }) {
                if self.store.stackAutoResumeEnabled {
                    self.pushOntoFocusStack(confirmedChallenger)
                }
                self.store.focusSwitchCount += 1
                self.pauseAndSuspendFocusLoser(
                    confirmedChallenger,
                    reason: "后台失焦自动暂停，保持前台[\(holder.displayName)]播放"
                )
                self.store.recordEvent("保持「\(holder.displayName)」，已暂停后台「\(confirmedChallenger.displayName)」", kind: .focus)
                self.syncStoreDisplay()
                return
            }

            self.promoteToActiveFocus(confirmedChallenger, reason: "新音频焦点确认")
        }
        challengerConfirmTimers[challenger.hostPID] = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func promoteToActiveFocus(_ winner: HostMediaApp, reason: String) {
        stackPopResumeTimer?.invalidate()
        stackPopResumeTimer = nil
        focusStack.removeAll { $0.app.hostPID == winner.hostPID }

        stoppedStreamWhileSuspended.remove(winner.hostPID)
        if focusSuspendedPIDs.remove(winner.hostPID) != nil {
            if !micSuspendedPIDs.contains(winner.hostPID) {
                helperSuspender.resumeHostPID(winner.hostPID)
                DaemonLogger.shared.log("恢复音频子进程运行 -> [\(winner.displayName)] (pid=\(winner.hostPID)) | \(reason)")
            }
        }
        inFlightPauses.removeValue(forKey: winner.hostPID)
        confirmedPausedPIDs.remove(winner.hostPID)

        var losers: [HostMediaApp] = []
        if store.singleFocusEnabled {
            let allRawOutputs = audioMonitor.currentActiveOutputApps()
                .filter { !store.isWhitelisted(bundleID: $0.hostBundleID) }
            if let prev = activeMediaHolder, prev.hostPID != winner.hostPID, isProcessAlive(prev.hostPID) {
                if allRawOutputs.contains(where: { $0.hostPID == prev.hostPID }) {
                    losers.append(prev)
                }
            }
            for other in allRawOutputs where other.hostPID != winner.hostPID && !focusSuspendedPIDs.contains(other.hostPID) {
                if !losers.contains(where: { $0.hostPID == other.hostPID }) {
                    losers.append(other)
                }
            }

            if !losers.isEmpty {
                store.focusSwitchCount += 1
            }

            for loser in losers {
                if store.stackAutoResumeEnabled {
                    pushOntoFocusStack(loser)
                }
                pauseAndSuspendFocusLoser(loser, reason: "前台 [\(winner.displayName)] 接管焦点 (\(reason))")
                store.recordEvent("聚焦「\(winner.displayName)」· 暂停「\(loser.displayName)」", kind: .focus)
            }
        }

        if activeMediaHolder?.hostPID != winner.hostPID {
            activeMediaHolder = winner
            if losers.isEmpty {
                DaemonLogger.shared.log("音频焦点授予: [\(winner.displayName)] (pid=\(winner.hostPID)) | \(reason)")
            } else {
                let pausedNames = losers.map { $0.displayName }.joined(separator: ", ")
                DaemonLogger.shared.log("焦点切换: [\(winner.displayName)] 出声 -> 已暂停失焦应用 [\(pausedNames)] (栈深=\(focusStack.count))")
            }
        }
        syncStoreDisplay()
    }

    private func pushOntoFocusStack(_ app: HostMediaApp) {
        focusStack.removeAll { $0.app.hostPID == app.hostPID }
        focusStack.append(StackedMediaEntry(app: app, pausedAt: Date()))
        if focusStack.count > 5 {
            focusStack.removeFirst(focusStack.count - 5)
        }
    }

    private func scheduleStackPopResume(delay: TimeInterval, previousName: String) {
        guard stackPopResumeTimer == nil else { return }
        stackPopResumeTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.stackPopResumeTimer = nil
            guard self.store.masterEnabled, self.store.stackAutoResumeEnabled, !self.isMicInterrupted, Date() >= self.wakeGraceUntil else {
                self.activeMediaHolder = nil
                self.syncStoreDisplay()
                return
            }

            let liveNow = self.audioMonitor.currentActiveOutputApps().filter {
                !self.store.isWhitelisted(bundleID: $0.hostBundleID) &&
                self.inFlightPauses[$0.hostPID] == nil &&
                !self.confirmedPausedPIDs.contains($0.hostPID) &&
                !self.focusSuspendedPIDs.contains($0.hostPID)
            }
            if !liveNow.isEmpty {
                self.handleOutputAppsChanged(liveNow)
                return
            }

            self.pruneStack()
            while let entry = self.focusStack.popLast() {
                let nextApp = entry.app
                guard self.isProcessAlive(nextApp.hostPID) else {
                    if self.focusSuspendedPIDs.remove(nextApp.hostPID) != nil {
                        self.helperSuspender.resumeHostPID(nextApp.hostPID)
                    }
                    continue
                }
                self.activeMediaHolder = nextApp
                self.sendPlay(to: nextApp, reason: "[\(previousName)] 结束，自动续播")
                self.store.recordEvent("「\(previousName)」结束 · 恢复「\(nextApp.displayName)」", kind: .resume)
                self.syncStoreDisplay()
                return
            }

            for pid in Array(self.focusSuspendedPIDs) {
                self.helperSuspender.resumeHostPID(pid)
            }
            self.focusSuspendedPIDs.removeAll()
            self.stoppedStreamWhileSuspended.removeAll()
            self.activeMediaHolder = nil
            self.syncStoreDisplay()
        }
        if let t = stackPopResumeTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    // MARK: - Zero-Permission Pause / Suspend / Resume Primitives

    private func pauseAndSuspendFocusLoser(_ app: HostMediaApp, reason: String) {
        inFlightPauses[app.hostPID] = Date()
        inFlightPlays.removeValue(forKey: app.hostPID)

        let helperPIDs = audioMonitor.suspendableAudioHelperPIDs(forHostPID: app.hostPID)
        if !helperPIDs.isEmpty {
            if helperSuspender.suspendHelpers(helperPIDs, forHostPID: app.hostPID) {
                focusSuspendedPIDs.insert(app.hostPID)
                stoppedStreamWhileSuspended.remove(app.hostPID)
                DaemonLogger.shared.log("零权限挂起失焦音频子进程 [\(app.displayName)] (helpers=\(helperPIDs))")
            }
        }

        MediaRemoteBridge.shared().sendCommand(
            mrCommandPause,
            toPID: app.hostPID,
            bundleIdentifier: app.hostBundleID
        ) { [weak self] ok in
            if ok {
                self?.confirmedPausedPIDs.insert(app.hostPID)
                DaemonLogger.shared.log("定向 MediaRemote Pause 命中 [\(app.displayName)] | \(reason)")
            }
        }
    }

    private func sendPauseForMic(to app: HostMediaApp, alsoSuspendHelper: Bool, reason: String) {
        inFlightPauses[app.hostPID] = Date()
        inFlightPlays.removeValue(forKey: app.hostPID)

        if alsoSuspendHelper {
            let helperPIDs = audioMonitor.suspendableAudioHelperPIDs(forHostPID: app.hostPID)
            if !helperPIDs.isEmpty, helperSuspender.suspendHelpers(helperPIDs, forHostPID: app.hostPID) {
                micSuspendedPIDs.insert(app.hostPID)
                DaemonLogger.shared.log("麦克风期间零权限挂起音频子进程 [\(app.displayName)] (helpers=\(helperPIDs))")
            }
        }

        MediaRemoteBridge.shared().sendCommand(
            mrCommandPause,
            toPID: app.hostPID,
            bundleIdentifier: app.hostBundleID
        ) { [weak self] ok in
            if ok {
                self?.confirmedPausedPIDs.insert(app.hostPID)
                DaemonLogger.shared.log("麦克风触发 MediaRemote Pause 命中 [\(app.displayName)] | \(reason)")
            }
        }
    }

    private func sendPlay(to app: HostMediaApp, reason: String) {
        cancelResumeRetries()
        stoppedStreamWhileSuspended.remove(app.hostPID)
        if focusSuspendedPIDs.remove(app.hostPID) != nil {
            if !micSuspendedPIDs.contains(app.hostPID) {
                helperSuspender.resumeHostPID(app.hostPID)
                DaemonLogger.shared.log("恢复音频子进程运行 -> [\(app.displayName)] (pid=\(app.hostPID))")
            }
        }
        inFlightPlays[app.hostPID] = Date()
        inFlightPauses.removeValue(forKey: app.hostPID)
        confirmedPausedPIDs.remove(app.hostPID)

        MediaRemoteBridge.shared().sendCommand(
            mrCommandPlay,
            toPID: app.hostPID,
            bundleIdentifier: app.hostBundleID
        ) { ok in
            DaemonLogger.shared.log("恢复播放 [\(app.displayName)] (MediaRemote命中=\(ok)) | \(reason)")
        }

        for (attempt, delay) in [(1, 0.60), (2, 1.35)] {
            let retryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                guard let self = self,
                      self.store.masterEnabled,
                      !self.isMicInterrupted,
                      self.activeMediaHolder?.hostPID == app.hostPID,
                      self.isProcessAlive(app.hostPID) else { return }

                let outputting = self.audioMonitor.currentActiveOutputApps()
                if outputting.contains(where: { $0.hostPID == app.hostPID }) {
                    return
                }
                if !outputting.isEmpty {
                    return
                }

                self.inFlightPlays[app.hostPID] = Date()
                MediaRemoteBridge.shared().sendCommand(
                    self.mrCommandPlay,
                    toPID: app.hostPID,
                    bundleIdentifier: app.hostBundleID
                ) { ok in
                    if ok {
                        DaemonLogger.shared.log("闭环复核: [\(app.displayName)] 第 \(attempt) 次 Play 重试已发送")
                    }
                }
            }
            RunLoop.main.add(retryTimer, forMode: .common)
            resumeRetryTimers.append(retryTimer)
        }
    }

    private func pruneStack() {
        let now = Date()
        let maxAge = store.stackExpireSeconds
        focusStack.removeAll { entry in
            if !isProcessAlive(entry.app.hostPID) { return true }
            if store.isWhitelisted(bundleID: entry.app.hostBundleID) { return true }
            if maxAge > 0 && now.timeIntervalSince(entry.pausedAt) > Double(maxAge) {
                if focusSuspendedPIDs.remove(entry.app.hostPID) != nil && !micSuspendedPIDs.contains(entry.app.hostPID) {
                    helperSuspender.resumeHostPID(entry.app.hostPID)
                }
                return true
            }
            return false
        }
    }

    private func syncStoreDisplay() {
        if let holder = activeMediaHolder, isProcessAlive(holder.hostPID) {
            store.currentFocusApp = holder.displayInfo
            store.currentFocusAppName = holder.displayName
        } else {
            store.currentFocusApp = nil
            store.currentFocusAppName = "暂无播放"
        }

        let stackedInfos = focusStack.reversed().map { $0.app.displayInfo }
        store.waitingStackApps = stackedInfos
        store.waitingStackText = stackedInfos.isEmpty ? "无" : stackedInfos.map { $0.displayName }.joined(separator: " → ")
    }

    private func pruneExpiredInFlight() {
        let now = Date()
        inFlightPauses = inFlightPauses.filter { now.timeIntervalSince($0.value) < 1.2 }
        inFlightPlays = inFlightPlays.filter { now.timeIntervalSince($0.value) < 2.5 }
        for pid in Array(confirmedPausedPIDs) where inFlightPauses[pid] == nil {
            confirmedPausedPIDs.remove(pid)
        }
    }

    private func isProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0
    }
}

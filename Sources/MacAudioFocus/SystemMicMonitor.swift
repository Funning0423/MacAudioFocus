import Foundation
import AppKit
import CoreAudio
import Darwin
import MediaRemoteBridge

struct HostMediaApp: Equatable, Hashable {
    let hostPID: Int32
    let hostBundleID: String
    let displayName: String
    let appPath: String

    var displayInfo: MediaAppDisplayInfo {
        MediaAppDisplayInfo(
            pid: hostPID,
            bundleID: hostBundleID,
            displayName: displayName,
            appPath: appPath
        )
    }
}

/// Hardware-First System-Wide Microphone & Output Audio Monitor:
/// - Directly monitors ALL real hardware microphone devices (`kAudioDevicePropertyDeviceIsRunningSomewhere`).
/// - Cross-references `kAudioProcessPropertyDevices` (Input scope) so Gemini's 210s `RetiredAudioEngines` warm-keepalive
///   never blocks video resume AND never blocks other apps from triggering while Gemini is warm.
/// - Self-heals automatically if macOS `coreaudiod` restarts (`kAudioHardwarePropertyServiceRestarted`).
/// - Zero idle CPU: active output polling runs ONLY while hardware output device `isRunningSomewhere == true`.
final class SystemAudioMonitor: NSObject {
    var onMicStateChanged: ((Bool, Set<String>, String) -> Void)?
    var onOutputAppsChanged: (([HostMediaApp]) -> Void)?
    var onHardwareMicsUpdated: (([String]) -> Void)?
    var onAudioServerRestarted: (() -> Void)?

    private var serviceRestartListenerBlock: AudioObjectPropertyListenerBlock?
    private var deviceListListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultInputListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultOutputListenerBlock: AudioObjectPropertyListenerBlock?
    private var outputDeviceRunningListenerBlock: AudioObjectPropertyListenerBlock?
    private var monitoredOutputDeviceID: AudioObjectID = 0
    private var outputPollTimer: Timer?
    private var lastReportedOutputPIDs: Set<Int32> = []
    private var processListListenerBlock: AudioObjectPropertyListenerBlock?

    private var hardwareMicDevices: Set<AudioObjectID> = []
    private var micDeviceListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]

    private var trackedInputListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var trackedInputDeviceListListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var trackedOutputListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var processMeta: [AudioObjectID: (pid: pid_t, bundleID: String, execPath: String, hostApp: HostMediaApp?)] = [:]

    private var geminiRetiredWarmIgnore: Set<AudioObjectID> = []
    private var activeOutputObjects: Set<AudioObjectID> = []

    private var explicitGeminiStcActive: Bool = false
    private var geminiPreDuckActive: Bool = false
    private var geminiPreDuckTimer: Timer?
    private var micReleaseDebounceTimer: Timer?

    private(set) var isMicActive: Bool = false

    private let excludedOutputBundlePrefixes: [String] = [
        "com.apple.corespeech",
        "com.apple.audiomxd",
        "systemsoundserverd",
        "com.apple.powerchime",
        "com.apple.universalaccessd",
        "com.apple.controlcenter",
        "com.apple.siri",
        "com.apple.assistant",
        "com.apple.finder",
        "com.shineanl.mac-audio-focus"
    ]

    func start() {
        installSystemHardwareListeners()
        installGeminiDistributedNotifications()
        installWorkspaceListeners()
        refreshHardwareMicDevices()
        bindDefaultOutputDeviceRunningListener()
        refreshAudioProcesses(initialScan: true)
        pollActiveOutputsIfNeeded(forceNotify: true)
    }

    func stop() {
        geminiPreDuckTimer?.invalidate()
        micReleaseDebounceTimer?.invalidate()
        outputPollTimer?.invalidate()
        outputPollTimer = nil
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        removeAllListeners()
    }

    func currentActiveOutputApps() -> [HostMediaApp] {
        var seenPIDs = Set<Int32>()
        var result: [HostMediaApp] = []
        for objID in Array(activeOutputObjects) {
            if !isProcessRunningOutput(objectID: objID) {
                activeOutputObjects.remove(objID)
                continue
            }
            guard let host = processMeta[objID]?.hostApp else { continue }
            if kill(host.hostPID, 0) == 0 && seenPIDs.insert(host.hostPID).inserted {
                result.append(host)
            }
        }
        return result
    }

    /// Returns isolated non-UI audio helper PIDs (e.g. Chromium/Electron `AudioService` utility process)
    /// that are safe for zero-permission `SIGSTOP`/`SIGCONT` suspension without affecting the main app UI.
    func suspendableAudioHelperPIDs(forHostPID hostPID: Int32) -> [Int32] {
        var pids = Set<Int32>()
        for (objID, meta) in processMeta {
            guard meta.hostApp?.hostPID == hostPID else { continue }
            let subPID = Int32(meta.pid)
            guard subPID > 1, subPID != hostPID else { continue }
            let path = meta.execPath
            // Never suspend WebKit.GPU, GPU compositors, or Renderer UI processes;
            // only target dedicated audio helper utility processes actively holding CoreAudio output!
            if path.contains("WebKit.GPU") || path.contains("(GPU)") || path.contains("(Renderer)") {
                continue
            }
            if isProcessRunningOutput(objectID: objID) {
                pids.insert(subPID)
            }
        }
        return Array(pids)
    }

    static func bundleFamilyRoot(_ bundleID: String) -> String {
        let parts = bundleID.lowercased().split(separator: ".")
        if parts.count >= 3 {
            return parts.prefix(3).joined(separator: ".")
        }
        return bundleID.lowercased()
    }

    // MARK: - System Hardware Listeners & `coreaudiod` Crash Self-Healing

    private func installSystemHardwareListeners() {
        var restartAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyServiceRestarted,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let restartBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self = self else { return }
            DaemonLogger.shared.log("检测到 macOS coreaudiod 音频服务重启，正在自动自愈重绑监听…")
            self.handleAudioServerRestart()
        }
        serviceRestartListenerBlock = restartBlock
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &restartAddr, DispatchQueue.main, restartBlock)

        var devAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshHardwareMicDevices()
            self?.evaluateMicState(reason: "音频硬件设备列表变更")
        }
        deviceListListenerBlock = devBlock
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devAddr, DispatchQueue.main, devBlock)

        var defInAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defInBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshHardwareMicDevices()
            self?.evaluateMicState(reason: "默认输入麦克风切换")
        }
        defaultInputListenerBlock = defInBlock
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defInAddr, DispatchQueue.main, defInBlock)

        var defOutAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defOutBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.bindDefaultOutputDeviceRunningListener()
            self?.pollActiveOutputsIfNeeded(forceNotify: true)
        }
        defaultOutputListenerBlock = defOutBlock
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defOutAddr, DispatchQueue.main, defOutBlock)

        var procAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let procBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshAudioProcesses(initialScan: false)
            self?.pollActiveOutputsIfNeeded(forceNotify: false)
        }
        processListListenerBlock = procBlock
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &procAddr, DispatchQueue.main, procBlock)
    }

    private func handleAudioServerRestart() {
        outputPollTimer?.invalidate()
        outputPollTimer = nil
        micDeviceListeners.removeAll()
        hardwareMicDevices.removeAll()
        trackedInputListeners.removeAll()
        trackedInputDeviceListListeners.removeAll()
        trackedOutputListeners.removeAll()
        processMeta.removeAll()
        activeOutputObjects.removeAll()
        monitoredOutputDeviceID = 0
        outputDeviceRunningListenerBlock = nil

        refreshHardwareMicDevices()
        bindDefaultOutputDeviceRunningListener()
        refreshAudioProcesses(initialScan: true)
        pollActiveOutputsIfNeeded(forceNotify: true)
        onAudioServerRestarted?()
    }

    private func bindDefaultOutputDeviceRunningListener() {
        if monitoredOutputDeviceID != 0, let oldBlock = outputDeviceRunningListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(monitoredOutputDeviceID, &addr, DispatchQueue.main, oldBlock)
            outputDeviceRunningListenerBlock = nil
            monitoredOutputDeviceID = 0
        }

        let outDev = fetchDefaultOutputDevice()
        guard outDev != 0 else { return }

        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.updateOutputPollTimerState()
            self?.pollActiveOutputsIfNeeded(forceNotify: false)
        }
        if AudioObjectAddPropertyListenerBlock(outDev, &addr, DispatchQueue.main, block) == noErr {
            monitoredOutputDeviceID = outDev
            outputDeviceRunningListenerBlock = block
        }
        updateOutputPollTimerState()
    }

    private func updateOutputPollTimerState() {
        let outRunning = monitoredOutputDeviceID != 0 && isDeviceRunningSomewhere(monitoredOutputDeviceID)
        if outRunning {
            if outputPollTimer == nil {
                let timer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
                    self?.pollActiveOutputsIfNeeded(forceNotify: false)
                }
                RunLoop.main.add(timer, forMode: .common)
                outputPollTimer = timer
            }
        } else {
            outputPollTimer?.invalidate()
            outputPollTimer = nil
        }
    }

    private func pollActiveOutputsIfNeeded(forceNotify: Bool) {
        let allObjects = fetchAllAudioProcessObjects()
        if allObjects.contains(where: { processMeta[$0] == nil }) {
            refreshAudioProcesses(initialScan: false)
        }

        activeOutputObjects.removeAll()
        for (objID, meta) in processMeta where meta.hostApp != nil {
            if isProcessRunningOutput(objectID: objID) {
                activeOutputObjects.insert(objID)
            }
        }

        let apps = currentActiveOutputApps()
        let newPIDs = Set(apps.map { $0.hostPID })
        if forceNotify || newPIDs != lastReportedOutputPIDs {
            lastReportedOutputPIDs = newPIDs
            onOutputAppsChanged?(apps)
        }
    }

    private func removeAllListeners() {
        if let block = serviceRestartListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyServiceRestarted,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
            serviceRestartListenerBlock = nil
        }
        if let block = deviceListListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
            deviceListListenerBlock = nil
        }
        if let block = defaultInputListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
            defaultInputListenerBlock = nil
        }
        if let block = defaultOutputListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
            defaultOutputListenerBlock = nil
        }
        if monitoredOutputDeviceID != 0, let block = outputDeviceRunningListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(monitoredOutputDeviceID, &addr, DispatchQueue.main, block)
            outputDeviceRunningListenerBlock = nil
            monitoredOutputDeviceID = 0
        }
        if let block = processListListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
            processListListenerBlock = nil
        }
        for (devID, block) in micDeviceListeners {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(devID, &addr, DispatchQueue.main, block)
        }
        for (objID, block) in trackedInputListeners {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(objID, &addr, DispatchQueue.main, block)
        }
        for (objID, block) in trackedInputDeviceListListeners {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyDevices,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(objID, &addr, DispatchQueue.main, block)
        }
        for (objID, block) in trackedOutputListeners {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunning,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(objID, &addr, DispatchQueue.main, block)
        }
        micDeviceListeners.removeAll()
        hardwareMicDevices.removeAll()
        trackedInputListeners.removeAll()
        trackedInputDeviceListListeners.removeAll()
        trackedOutputListeners.removeAll()
        processMeta.removeAll()
        geminiRetiredWarmIgnore.removeAll()
        activeOutputObjects.removeAll()
    }

    // MARK: - Hardware Microphone Discovery

    private func refreshHardwareMicDevices() {
        let allDevs = fetchAllAudioDevices()
        let defaultInput = fetchDefaultInputDevice()
        var discoveredMics = Set<AudioObjectID>()

        for devID in allDevs {
            guard deviceHasInputStreams(devID) else { continue }
            let transport = deviceTransportType(devID)
            let isVirtualOrAggregate = (transport == kAudioDeviceTransportTypeVirtual ||
                                        transport == kAudioDeviceTransportTypeAggregate ||
                                        transport == kAudioDeviceTransportTypeAutoAggregate)
            if isVirtualOrAggregate && devID != defaultInput {
                continue
            }
            discoveredMics.insert(devID)
        }

        for staleDev in hardwareMicDevices.subtracting(discoveredMics) {
            if let block = micDeviceListeners.removeValue(forKey: staleDev) {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(staleDev, &addr, DispatchQueue.main, block)
            }
        }

        for devID in discoveredMics where micDeviceListeners[devID] == nil {
            let name = deviceName(devID) ?? "Mic(\(devID))"
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self = self else { return }
                let running = self.isDeviceRunningSomewhere(devID)
                DaemonLogger.shared.log("物理麦克风硬件状态变化: [\(name)] id=\(devID) active=\(running)")
                self.evaluateMicState(reason: "硬件麦克风[\(name)]\(running ? "开启" : "关闭")")
            }
            if AudioObjectAddPropertyListenerBlock(devID, &addr, DispatchQueue.main, block) == noErr {
                micDeviceListeners[devID] = block
                DaemonLogger.shared.log("已挂载物理麦克风全局监听: [\(name)] id=\(devID) initialActive=\(isDeviceRunningSomewhere(devID))")
            }
        }

        hardwareMicDevices = discoveredMics
        let names = discoveredMics.compactMap { deviceName($0) }.sorted()
        onHardwareMicsUpdated?(names)
    }

    // MARK: - Per-Process Audio Discovery

    func refreshAudioProcesses(initialScan: Bool) {
        let allObjects = fetchAllAudioProcessObjects()
        let currentSet = Set(allObjects)

        let stale = Set(processMeta.keys).subtracting(currentSet)
        var outputChanged = false
        for objID in stale {
            if let b = trackedInputListeners.removeValue(forKey: objID) {
                var a = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyIsRunningInput,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(objID, &a, DispatchQueue.main, b)
            }
            if let b = trackedInputDeviceListListeners.removeValue(forKey: objID) {
                var a = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyDevices,
                    mScope: kAudioObjectPropertyScopeInput,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(objID, &a, DispatchQueue.main, b)
            }
            if let b = trackedOutputListeners.removeValue(forKey: objID) {
                var a = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyIsRunning,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(objID, &a, DispatchQueue.main, b)
            }
            processMeta.removeValue(forKey: objID)
            geminiRetiredWarmIgnore.remove(objID)
            if activeOutputObjects.remove(objID) != nil {
                outputChanged = true
            }
        }

        for objID in allObjects where processMeta[objID] == nil {
            guard let raw = readProcessMetadata(objectID: objID) else { continue }
            let hostApp = resolveHostMediaApp(pid: raw.pid, bundleID: raw.bundleID, execPath: raw.execPath)
            processMeta[objID] = (raw.pid, raw.bundleID, raw.execPath, hostApp)

            attachProcessInputListeners(to: objID, pid: raw.pid, bundleID: raw.bundleID, isInitialScan: initialScan)

            if hostApp != nil {
                attachOutputListener(to: objID)
                if isProcessRunningOutput(objectID: objID) {
                    activeOutputObjects.insert(objID)
                    outputChanged = true
                }
            }
        }

        evaluateMicState(reason: initialScan ? "启动初始扫描" : "音频进程变更")
        if outputChanged || initialScan {
            onOutputAppsChanged?(currentActiveOutputApps())
        }
    }

    private func attachProcessInputListeners(to objID: AudioObjectID, pid: pid_t, bundleID: String, isInitialScan: Bool) {
        var inAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let inBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self = self else { return }
            let running = self.isProcessRunningInput(objectID: objID)
            if !running {
                self.geminiRetiredWarmIgnore.remove(objID)
            } else if bundleID.lowercased().hasPrefix("com.google.gemini") {
                self.geminiPreDuckActive = false
                self.geminiPreDuckTimer?.invalidate()
                self.geminiPreDuckTimer = nil
            }
            self.evaluateMicState(reason: "进程输入状态变更 (\(bundleID.isEmpty ? "pid=\(pid)" : bundleID))")
        }
        if AudioObjectAddPropertyListenerBlock(objID, &inAddr, DispatchQueue.main, inBlock) == noErr {
            trackedInputListeners[objID] = inBlock
        }

        var devListAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyDevices,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        let devListBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.evaluateMicState(reason: "进程挂载麦克风变更 (\(bundleID.isEmpty ? "pid=\(pid)" : bundleID))")
        }
        if AudioObjectAddPropertyListenerBlock(objID, &devListAddr, DispatchQueue.main, devListBlock) == noErr {
            trackedInputDeviceListListeners[objID] = devListBlock
        }

        if isInitialScan && bundleID.lowercased().hasPrefix("com.google.gemini") && isProcessRunningInput(objectID: objID) {
            if !explicitGeminiStcActive && !geminiPreDuckActive {
                geminiRetiredWarmIgnore.insert(objID)
            }
        }
    }

    private func attachOutputListener(to objID: AudioObjectID) {
        var outAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunning,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.pollActiveOutputsIfNeeded(forceNotify: false)
        }
        if AudioObjectAddPropertyListenerBlock(objID, &outAddr, DispatchQueue.main, block) == noErr {
            trackedOutputListeners[objID] = block
        }
    }

    // MARK: - Host Media Application Resolver

    private func resolveHostMediaApp(pid: pid_t, bundleID: String, execPath: String) -> HostMediaApp? {
        let lower = bundleID.lowercased()
        if excludedOutputBundlePrefixes.contains(where: { lower.hasPrefix($0) }) {
            return nil
        }
        if lower.isEmpty && (execPath.hasPrefix("/usr/sbin/") || execPath.hasPrefix("/usr/libexec/") || execPath.hasPrefix("/System/Library/")) {
            return nil
        }

        if lower == "com.apple.webkit.gpu" {
            for webBrowserBundle in ["com.apple.Safari", "com.apple.SafariTechnologyPreview"] {
                if let app = NSRunningApplication.runningApplications(withBundleIdentifier: webBrowserBundle).first,
                   !app.isTerminated {
                    return HostMediaApp(
                        hostPID: app.processIdentifier,
                        hostBundleID: webBrowserBundle,
                        displayName: app.localizedName ?? "Safari",
                        appPath: app.bundleURL?.path ?? "/Applications/Safari.app"
                    )
                }
            }
            return nil
        }

        if let appRange = execPath.range(of: ".app/") {
            let outermostAppPath = String(execPath[..<appRange.upperBound].dropLast())
            let infoPlistPath = outermostAppPath + "/Contents/Info.plist"
            if let plist = NSDictionary(contentsOfFile: infoPlistPath),
               let hostBid = plist["CFBundleIdentifier"] as? String, !hostBid.isEmpty {
                let hostLower = hostBid.lowercased()
                if excludedOutputBundlePrefixes.contains(where: { hostLower.hasPrefix($0) }) {
                    return nil
                }
                let displayName = (plist["CFBundleDisplayName"] as? String)
                    ?? (plist["CFBundleName"] as? String)
                    ?? URL(fileURLWithPath: outermostAppPath).deletingPathExtension().lastPathComponent

                if let runningHost = NSRunningApplication.runningApplications(withBundleIdentifier: hostBid)
                    .first(where: { !$0.isTerminated }) {
                    return HostMediaApp(
                        hostPID: runningHost.processIdentifier,
                        hostBundleID: hostBid,
                        displayName: runningHost.localizedName ?? displayName,
                        appPath: runningHost.bundleURL?.path ?? outermostAppPath
                    )
                }
                return HostMediaApp(hostPID: pid, hostBundleID: hostBid, displayName: displayName, appPath: outermostAppPath)
            }
        }

        let fallbackName = bundleID.isEmpty
            ? URL(fileURLWithPath: execPath).lastPathComponent
            : bundleID
        return HostMediaApp(hostPID: pid, hostBundleID: bundleID, displayName: fallbackName, appPath: "")
    }

    // MARK: - Gemini 0ms IPC & Warm-Engine Release

    private func installGeminiDistributedNotifications() {
        let dnc = DistributedNotificationCenter.default()
        let prefixes = [
            "com.google.GeminiMacOS",
            "com.google.gemini",
            "com.google.gemini.launcher",
            "com.google.GeminiMacOS.launcher"
        ]
        let suffixes = [
            ".launcher.streamToCursorStart",
            ".stcSessionDidStart",
            ".stcSessionDidEnd",
            ".launcher.streamToCursorRelease",
            ".launcher.streamToCursorSubmit"
        ]

        var registered = Set<String>()
        for prefix in prefixes {
            for suffix in suffixes {
                let name = (prefix.hasSuffix(".launcher") && suffix.hasPrefix(".launcher."))
                    ? (prefix + String(suffix.dropFirst(".launcher".count)))
                    : (prefix + suffix)
                if registered.insert(name).inserted {
                    dnc.addObserver(
                        self,
                        selector: #selector(handleGeminiNotification(_:)),
                        name: Notification.Name(name),
                        object: nil,
                        suspensionBehavior: .deliverImmediately
                    )
                }
            }
        }

        for testName in [
            "com.shineanl.mac-audio-focus.simulateMicStart",
            "com.shineanl.mac-audio-focus.simulateMicEnd"
        ] {
            dnc.addObserver(
                self,
                selector: #selector(handleSimulateNotification(_:)),
                name: Notification.Name(testName),
                object: nil,
                suspensionBehavior: .deliverImmediately
            )
        }
    }

    @objc private func handleGeminiNotification(_ note: Notification) {
        let name = note.name.rawValue
        if name.hasSuffix("streamToCursorStart") {
            micReleaseDebounceTimer?.invalidate()
            micReleaseDebounceTimer = nil
            geminiRetiredWarmIgnore.removeAll()
            if !explicitGeminiStcActive {
                geminiPreDuckActive = true
                scheduleGeminiPreDuckWatchdog(timeout: 2.5)
            }
            evaluateMicState(reason: "Gemini 快捷键唤醒")
        } else if name.hasSuffix("stcSessionDidStart") {
            if !explicitGeminiStcActive {
                DaemonLogger.shared.log("Gemini 语音会话开始")
            }
            geminiRetiredWarmIgnore.removeAll()
            explicitGeminiStcActive = true
            geminiPreDuckActive = false
            geminiPreDuckTimer?.invalidate()
            geminiPreDuckTimer = nil
            micReleaseDebounceTimer?.invalidate()
            micReleaseDebounceTimer = nil
            evaluateMicState(reason: "Gemini 语音输入中")
        } else if name.hasSuffix("stcSessionDidEnd") {
            if explicitGeminiStcActive || geminiPreDuckActive {
                DaemonLogger.shared.log("Gemini 语音会话结束")
            }
            explicitGeminiStcActive = false
            geminiPreDuckActive = false
            geminiPreDuckTimer?.invalidate()
            geminiPreDuckTimer = nil
            for (objID, meta) in processMeta where meta.bundleID.lowercased().hasPrefix("com.google.gemini") {
                if isProcessRunningInput(objectID: objID) {
                    geminiRetiredWarmIgnore.insert(objID)
                }
            }
            evaluateMicState(reason: "Gemini 语音输入结束")
        } else if name.hasSuffix("streamToCursorRelease") || name.hasSuffix("streamToCursorSubmit") {
            if !explicitGeminiStcActive && geminiPreDuckActive {
                scheduleGeminiPreDuckWatchdog(timeout: 0.30)
            }
        }
    }

    @objc private func handleSimulateNotification(_ note: Notification) {
        if note.name.rawValue.hasSuffix("simulateMicStart") {
            DaemonLogger.shared.log("收到模拟麦克风启动指令")
            explicitGeminiStcActive = true
            evaluateMicState(reason: "模拟麦克风抢占")
        } else {
            DaemonLogger.shared.log("收到模拟麦克风结束指令")
            explicitGeminiStcActive = false
            geminiPreDuckActive = false
            evaluateMicState(reason: "模拟麦克风释放")
        }
    }

    private func scheduleGeminiPreDuckWatchdog(timeout: TimeInterval) {
        geminiPreDuckTimer?.invalidate()
        geminiPreDuckTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.geminiPreDuckActive && !self.explicitGeminiStcActive {
                self.geminiPreDuckActive = false
                self.evaluateMicState(reason: "Gemini 预唤醒超时释放")
            }
        }
        if let t = geminiPreDuckTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func installWorkspaceListeners() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleAppTerminated(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )
    }

    @objc private func handleAppTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let deadPID = app.processIdentifier
        let bid = app.bundleIdentifier?.lowercased() ?? ""
        if bid.hasPrefix("com.google.gemini") {
            explicitGeminiStcActive = false
            geminiPreDuckActive = false
        }
        for (objID, meta) in processMeta where meta.pid == deadPID || meta.hostApp?.hostPID == deadPID {
            geminiRetiredWarmIgnore.remove(objID)
            activeOutputObjects.remove(objID)
        }
        refreshAudioProcesses(initialScan: false)
    }

    // MARK: - Universal Hardware + Process Microphone Evaluation

    private func currentHardwareMicState() -> (shouldBeActive: Bool, activeBundles: Set<String>, activeSummary: String) {
        let anyHardwareMicRunning = hardwareMicDevices.contains { isDeviceRunningSomewhere($0) }

        var realMicHolders = Set<AudioObjectID>()
        var holderDescriptions: [String] = []
        var activeBundleRoots = Set<String>()

        if anyHardwareMicRunning {
            for (objID, meta) in processMeta {
                guard isProcessRunningInput(objectID: objID) else { continue }
                let procDevs = processInputDevices(objectID: objID)
                if !procDevs.isDisjoint(with: hardwareMicDevices) {
                    realMicHolders.insert(objID)
                    if !geminiRetiredWarmIgnore.contains(objID) {
                        let label = meta.hostApp?.displayName ?? (meta.bundleID.isEmpty ? "pid:\(meta.pid)" : meta.bundleID)
                        if !holderDescriptions.contains(label) {
                            holderDescriptions.append(label)
                        }
                        let b = meta.hostApp?.hostBundleID ?? meta.bundleID
                        if !b.isEmpty && !b.lowercased().hasPrefix("com.apple.corespeech") {
                            activeBundleRoots.insert(Self.bundleFamilyRoot(b))
                        }
                    }
                }
            }
        }

        if explicitGeminiStcActive || geminiPreDuckActive {
            activeBundleRoots.insert("com.google.geminimacos")
            activeBundleRoots.insert("com.google.gemini")
        }

        let onlyGeminiWarm = !realMicHolders.isEmpty && realMicHolders.isSubset(of: geminiRetiredWarmIgnore)
        let hardwareMicActive = anyHardwareMicRunning && !onlyGeminiWarm
        let shouldBeActive = hardwareMicActive || explicitGeminiStcActive || geminiPreDuckActive

        let summary = holderDescriptions.isEmpty ? "系统硬件麦克风" : holderDescriptions.joined(separator: " · ")
        return (shouldBeActive, activeBundleRoots, summary)
    }

    private func evaluateMicState(reason: String) {
        let state = currentHardwareMicState()

        if state.shouldBeActive {
            micReleaseDebounceTimer?.invalidate()
            micReleaseDebounceTimer = nil
            if !isMicActive {
                isMicActive = true
                DaemonLogger.shared.log("全局麦克风唤醒 -> [\(state.activeSummary)] | 触发原因: \(reason)")
                onMicStateChanged?(true, state.activeBundles, "\(state.activeSummary)")
            }
        } else {
            guard isMicActive else { return }
            let debounceDelay = AppStateStore.shared.micReleaseDelaySeconds
            if micReleaseDebounceTimer == nil {
                micReleaseDebounceTimer = Timer.scheduledTimer(withTimeInterval: debounceDelay, repeats: false) { [weak self] _ in
                    guard let self = self else { return }
                    self.micReleaseDebounceTimer = nil
                    let recheck = self.currentHardwareMicState()
                    if !recheck.shouldBeActive && self.isMicActive {
                        self.isMicActive = false
                        DaemonLogger.shared.log("全局麦克风释放 | 触发原因: \(reason)")
                        self.onMicStateChanged?(false, [], reason)
                    }
                }
                if let t = micReleaseDebounceTimer {
                    RunLoop.main.add(t, forMode: .common)
                }
            }
        }
    }

    // MARK: - CoreAudio Low-Level Primitives

    private func fetchAllAudioDevices() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var devs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devs) == noErr else {
            return []
        }
        return devs
    }

    private func fetchDefaultInputDevice() -> AudioObjectID {
        var devID = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr ? devID : 0
    }

    private func fetchDefaultOutputDevice() -> AudioObjectID {
        var devID = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr ? devID : 0
    }

    private func deviceHasInputStreams(_ devID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(devID, &addr, 0, nil, &size) == noErr && size > 0
    }

    private func deviceTransportType(_ devID: AudioObjectID) -> UInt32 {
        var trans: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &trans)
        return trans
    }

    private func deviceName(_ devID: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let st = withUnsafeMutablePointer(to: &uStr) { ptr in
            AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, ptr)
        }
        return st == noErr ? (uStr?.takeRetainedValue() as String?) : nil
    }

    private func isDeviceRunningSomewhere(_ devID: AudioObjectID) -> Bool {
        var val: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &val) == noErr && val != 0
    }

    private func processInputDevices(objectID: AudioObjectID) -> Set<AudioObjectID> {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyDevices,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(objectID, &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var devs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &devs) == noErr else {
            return []
        }
        return Set(devs.filter { $0 != 0 })
    }

    private func fetchAllAudioProcessObjects() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return objects
    }

    private func readProcessMetadata(objectID: AudioObjectID) -> (pid: pid_t, bundleID: String, execPath: String)? {
        var pid: pid_t = 0
        var pidSize = UInt32(MemoryLayout<pid_t>.size)
        var pidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(objectID, &pidAddr, 0, nil, &pidSize, &pid) == noErr, pid > 0 else {
            return nil
        }

        var bidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uStr: Unmanaged<CFString>?
        var bidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let st = withUnsafeMutablePointer(to: &uStr) { ptr in
            AudioObjectGetPropertyData(objectID, &bidAddr, 0, nil, &bidSize, ptr)
        }
        let bundleID = (st == noErr ? (uStr?.takeRetainedValue() as String?) : nil) ?? ""

        let pathBuf = UnsafeMutablePointer<CChar>.allocate(capacity: Int(MAXPATHLEN) * 4)
        defer { pathBuf.deallocate() }
        let len = proc_pidpath(pid, pathBuf, UInt32(MAXPATHLEN) * 4)
        let execPath = len > 0 ? String(cString: pathBuf) : ""

        return (pid, bundleID, execPath)
    }

    private func isProcessRunningInput(objectID: AudioObjectID) -> Bool {
        var val: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &val) == noErr && val != 0
    }

    private func isProcessRunningOutput(objectID: AudioObjectID) -> Bool {
        var val: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &val) == noErr && val != 0
    }
}

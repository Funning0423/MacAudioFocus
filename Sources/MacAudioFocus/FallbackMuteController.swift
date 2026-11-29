import Foundation
import CoreAudio
import AudioToolbox

final class DaemonLogger {
    static let shared = DaemonLogger()
    private let logURL: URL
    private let queue = DispatchQueue(label: "com.shineanl.mac-audio-focus.logger")
    private let formatter: ISO8601DateFormatter

    private init() {
        let logsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        self.logURL = logsDir.appendingPathComponent("MacAudioFocus.log")
        self.formatter = ISO8601DateFormatter()
        self.formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func log(_ message: String) {
        let ts = formatter.string(from: Date())
        let line = "[\(ts)] \(message)\n"
        queue.async { [logURL] in
            if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
               let size = attrs[.size] as? UInt64, size > 512_000 {
                let backup = logURL.deletingPathExtension().appendingPathExtension("old.log")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.moveItem(at: logURL, to: backup)
            }
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: logURL.path),
                   let fh = try? FileHandle(forWritingTo: logURL) {
                    defer { try? fh.close() }
                    _ = try? fh.seekToEnd()
                    try? fh.write(contentsOf: data)
                } else {
                    try? data.write(to: logURL, options: .atomic)
                }
            }
        }
    }
}

struct FallbackAudioSnapshot: Codable {
    let deviceID: UInt32
    let deviceName: String
    let originalVolume: Float32?
    let originalMuted: Bool?
    let appliedMuted: Bool?
}

/// Fallback mute controller used ONLY if an unregistered (non-MediaRemote) app keeps outputting audio during Mic use.
final class FallbackMuteController {
    private let defaults = UserDefaults.standard
    private let crashKey = "FallbackMuteSnapshot"
    private(set) var activeSnapshot: FallbackAudioSnapshot?

    init() {
        recoverIfNeeded()
    }

    func muteIfNeeded(reason: String) {
        guard activeSnapshot == nil else { return }
        let devID = defaultOutputDevice()
        guard devID != 0 else { return }
        let origMuted = getMute(deviceID: devID)
        let origVol = getVolume(deviceID: devID)
        if origMuted == true || (origVol != nil && origVol! <= 0.002) {
            return
        }
        let devName = deviceName(for: devID) ?? "Output(\(devID))"
        if hasSettableMute(deviceID: devID), setMute(deviceID: devID, muted: true) {
            let snap = FallbackAudioSnapshot(
                deviceID: devID,
                deviceName: devName,
                originalVolume: origVol,
                originalMuted: origMuted,
                appliedMuted: true
            )
            activeSnapshot = snap
            if let data = try? JSONEncoder().encode(snap) {
                defaults.set(data, forKey: crashKey)
            }
            DaemonLogger.shared.log("兜底静音已启用 [\(devName)]（存在不受 MediaRemote 控制的音频流: \(reason)）")
        }
    }

    func restoreIfNeeded(reason: String) {
        guard let snap = activeSnapshot else { return }
        activeSnapshot = nil
        defaults.removeObject(forKey: crashKey)

        // Respect manual user unmute during session
        if snap.appliedMuted == true, getMute(deviceID: snap.deviceID) == false {
            return
        }
        if let origVol = snap.originalVolume, hasSettableVolume(deviceID: snap.deviceID) {
            _ = setVolume(deviceID: snap.deviceID, volume: origVol)
        }
        if let origMuted = snap.originalMuted, hasSettableMute(deviceID: snap.deviceID) {
            _ = setMute(deviceID: snap.deviceID, muted: origMuted)
        }
        DaemonLogger.shared.log("兜底静音已恢复 [\(snap.deviceName)] (\(reason))")
    }

    private func recoverIfNeeded() {
        guard let data = defaults.data(forKey: crashKey),
              let snap = try? JSONDecoder().decode(FallbackAudioSnapshot.self, from: data) else {
            return
        }
        defaults.removeObject(forKey: crashKey)
        if snap.appliedMuted == true, getMute(deviceID: snap.deviceID) == true {
            if let origMuted = snap.originalMuted {
                _ = setMute(deviceID: snap.deviceID, muted: origMuted)
            }
            DaemonLogger.shared.log("已恢复上次异常退出遗留的兜底静音 [\(snap.deviceName)]")
        }
    }

    func defaultOutputDevice() -> AudioObjectID {
        var devID = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr ? devID : 0
    }

    func deviceName(for deviceID: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let st = withUnsafeMutablePointer(to: &uStr) { ptr in
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, ptr)
        }
        return st == noErr ? (uStr?.takeRetainedValue() as String?) : nil
    }

    func hasSettableMute(deviceID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr && settable.boolValue
    }

    func getMute(deviceID: AudioObjectID) -> Bool? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var val: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &val) == noErr ? (val != 0) : nil
    }

    func setMute(deviceID: AudioObjectID, muted: Bool) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var val: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &val) == noErr
    }

    func hasSettableVolume(deviceID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr && settable.boolValue
    }

    func getVolume(deviceID: AudioObjectID) -> Float32? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr ? vol : nil
    }

    func setVolume(deviceID: AudioObjectID, volume: Float32) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var clamped = min(1.0, max(0.0, volume))
        return AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &clamped) == noErr
    }
}

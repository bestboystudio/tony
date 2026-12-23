import AppKit
import CoreAudio
import Foundation

/// Keeps the user's voice to Tony while it listens: every other app with a mic open (a Discord call, a meeting,
/// a recorder) hears silence, and hears the user again after. Tony mutes the app's input inside Core Audio, so
/// the app keeps its call, its device, and its own mute button as they were (ADR 0020).
nonisolated final class Gate: @unchecked Sendable {
    /// `[pid: launch time]` of each app Tony muted: the mute outlives Tony, so a crash mid-dictation would leave a
    /// call muted for good. The launch time tells the app from a later one with its pid.
    static let savedKey = "gated"
    /// 1 when a process gets only zeros from every mic: `kAudioHardwarePropertyProcessInputMute`, which a process
    /// sets on itself, for any process. Not in Apple's headers; where macOS lacks it, Tony mutes nothing and says so.
    static let inputMute = AudioObjectPropertySelector(0x7069_6D74)  // 'pimt'

    private let queue = DispatchQueue(label: "com.bestboyhq.tony.gate", qos: .userInteractive)
    /// The processes to keep the voice from.
    private let listeners: @Sendable () -> [AudioObjectID]
    private let flag: AudioObjectPropertySelector
    /// Called on the gate's queue with each process macOS wouldn't mute, which hears the user, at each look.
    var onUnmuted: (@Sendable (AudioObjectID) -> Void)?
    /// Set while the gate is closed. Confined to `queue`.
    private var timer: DispatchSourceTimer?

    init(listeners: @escaping @Sendable () -> [AudioObjectID] = Gate.recording, flag: AudioObjectPropertySelector = Gate.inputMute) {
        self.listeners = listeners
        self.flag = flag
        queue.async { [self] in
            reopen()  // what a crash left muted
            _ = listeners()  // the first look takes 300 ms, the next ones 4: not at the first key down
        }
    }

    func close() {
        queue.async { [self] in
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            // Again every 250 ms, for an app that opens a mic mid-dictation.
            timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(20))
            timer.setEventHandler { [weak self] in self?.sweep() }
            timer.resume()
            self.timer = timer
        }
    }

    func open() {
        queue.async { [self] in reopen() }
    }

    /// Quitting: every app hears the user again at once.
    func openNow() {
        queue.sync { reopen() }
    }

    /// Mutes who listens. An app that muted itself is left alone, so `reopen` never unmutes it.
    // ponytail: an app that mutes itself through this same property mid-dictation is unmuted after, since macOS
    // keeps one flag and doesn't say who set it. Call apps mute their own track, which stays theirs.
    private func sweep() {
        for process in listeners() {
            guard let pid: pid_t = Devices.value(process, kAudioProcessPropertyPID) else { continue }
            if Devices.value(process, flag) == UInt32(0) {
                Self.saved[String(pid)] = Self.launched(pid)
                Self.mute(process, 1)
            }
            if Devices.value(process, flag) != UInt32(1) { onUnmuted?(process) }
        }
    }

    private func reopen() {
        timer?.cancel()
        timer = nil
        let saved = Self.saved
        guard !saved.isEmpty else { return }
        for process in Self.processes() {
            guard let pid: pid_t = Devices.value(process, kAudioProcessPropertyPID),
                  let launched = saved[String(pid)], launched == Self.launched(pid) else { continue }
            Self.mute(process, 0)
        }
        Self.saved = [:]
    }

    /// Every other process with a mic open.
    static func recording() -> [AudioObjectID] {
        processes().filter {
            Devices.value($0, kAudioProcessPropertyIsRunningInput) == UInt32(1) && Devices.value($0, kAudioProcessPropertyPID) != getpid()
        }
    }

    /// The app that hears the user through `process`, by the name they know: "Discord" for its "Discord Helper", as
    /// macOS names it when it asks for the mic. nil while it holds no mic, and for a part of macOS other than FaceTime.
    static func app(_ process: AudioObjectID) -> String? {
        let mics: [AudioDeviceID] = Devices.array(process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput)
        guard !mics.isEmpty, let pid: pid_t = Devices.value(process, kAudioProcessPropertyPID) else { return nil }
        if Devices.string(process, kAudioProcessPropertyBundleID) == "com.apple.avconferenced" { return "FaceTime" }
        // Not in Apple's headers either; without it a helper goes by its own name.
        let responsible = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
            .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self)(pid) } ?? pid
        return NSRunningApplication(processIdentifier: responsible)?.localizedName
    }

    static func processes() -> [AudioObjectID] {
        Devices.array(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    }

    private static func mute(_ process: AudioObjectID, _ on: UInt32) {
        var address = Devices.address(inputMute)
        var on = on
        AudioObjectSetPropertyData(process, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &on)
    }

    /// 0 for a system process, whose launch time macOS keeps from Tony.
    private static func launched(_ pid: pid_t) -> Double {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6
    }

    private static var saved: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: savedKey) as? [String: Double] ?? [:] }
        set { newValue.isEmpty ? UserDefaults.standard.removeObject(forKey: savedKey) : UserDefaults.standard.set(newValue, forKey: savedKey) }
    }
}

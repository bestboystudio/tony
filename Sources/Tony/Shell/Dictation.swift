import AVFoundation
import AppKit
import FluidAudio
import Observation
import OSLog

/// One dictation from key down to text at the cursor: hotkey, mic, speech, and insert in order.
@Observable
final class Dictation {
    enum Phase: Equatable {
        case idle, listening, transcribing
        /// One plain sentence with at most one action.
        case notice(Notice)
    }

    struct Notice: Equatable {
        var message: String
        var action: Action?
    }

    enum Action: Equatable {
        case openAccessibility, openMicrophone, openSettings, retryModel, relaunch

        var title: String {
            switch self {
            case .openAccessibility, .openMicrophone: "Open Settings"
            case .openSettings: "Settings"
            case .retryModel: "Try Again"
            case .relaunch: "Relaunch"
            }
        }
    }

    private(set) var phase = Phase.idle {
        didSet {
            if phase != oldValue { onPhase?(phase) }
            guard (phase == .listening) != (oldValue == .listening) else { return }
            if phase == .listening {
                gate?.close()
                ducking?.duck()
            } else {
                gate?.open()
                ducking?.restore()
            }
        }
    }
    private(set) var handsFree = false
    /// What the user said so far in this dictation, for the HUD's caption.
    private(set) var preview = ""
    /// The last dictation, in memory only, for the menu bar to copy or paste again.
    private(set) var lastText: String?
    private(set) var stats = Stats.load()

    @ObservationIgnored let mic = Mic()
    @ObservationIgnored let ducking: Ducking?
    @ObservationIgnored let gate: Gate?
    @ObservationIgnored private(set) var hotkey: Hotkey!
    @ObservationIgnored var languages: Set<Language> = []
    @ObservationIgnored var onPhase: ((Phase) -> Void)?
    @ObservationIgnored var onAction: ((Action) -> Void)?

    @ObservationIgnored private let speech: Speech
    @ObservationIgnored private var machine = HotkeyMachine()
    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var feed: AsyncStream<[Float]>.Continuation?
    @ObservationIgnored private var feeder: Task<Void, Never>?
    @ObservationIgnored private var cursor: Task<String?, Never>?
    /// What the mic heard, once it closed: an Esc after key up keeps it.
    @ObservationIgnored private var heard: Task<(summary: Mic.Summary, raw: String), Never>?
    @ObservationIgnored private var finishing: Task<Void, Never>?
    @ObservationIgnored private var dismiss: Task<Void, Never>?
    /// Text of an earlier dictation that couldn't land while a newer one listened: it lands with the newer one.
    @ObservationIgnored private var carry: String?
    /// Apps that heard the user since macOS wouldn't mute them, to name once the text lands.
    @ObservationIgnored private var overheard: [String] = []
    /// Each app is named once: the user knows then.
    @ObservationIgnored private var warned: Set<String> = []
    @ObservationIgnored private var keyDown = ContinuousClock.now
    /// Bumped by every start and cancel, so a stale dictation never touches the current one.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let log = Logger(subsystem: "com.bestboyhq.tony", category: "dictation")

    init(speech: Speech, ducking: Ducking? = Ducking(), gate: Gate? = Gate()) {
        self.speech = speech
        self.ducking = ducking
        self.gate = gate
        hotkey = Hotkey { [weak self] input in self?.handle(input) }
        mic.onInterrupted = { [weak self] in
            Task { @MainActor in self?.interrupted() }
        }
        gate?.onUnmuted = { [weak self] process in
            guard let app = Gate.app(process) else { return }
            Task { @MainActor in self?.overheard(by: app) }
        }
    }

    var isBusy: Bool { phase == .listening || phase == .transcribing }

    func handle(_ input: HotkeyMachine.Input) {
        if input == .escape, phase == .transcribing {
            cancel(keeping: true)
            return
        }
        let action = machine.handle(input)
        if let action { log.info("\(String(describing: input), privacy: .public) -> \(String(describing: action), privacy: .public)") }
        switch action {
        case .start: start()
        case .lock:
            handsFree = true
            announce("Hands-free. Press \(Prefs.hotkey.name) to finish.")
        case .stop: stop()
        case .cancel: cancel(keeping: input == .escape)
        case nil: break
        }
        if case .tapped = machine.state {
            Task {
                try? await Task.sleep(for: .seconds(HotkeyMachine.doubleTapWindow))
                handle(.tick(ProcessInfo.processInfo.systemUptime))
            }
        }
    }

    /// The mic went away mid-dictation: keep what was heard.
    private func interrupted() {
        guard phase == .listening else { return }
        machine.reset()
        stop()
    }

    private func start() {
        guard !isBusy || phase == .transcribing else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return fail("Tony needs access to the microphone.", .openMicrophone)
        }
        guard !Permissions.moved else {
            return fail("Tony was moved, so macOS mutes its mic.", Permissions.home == nil ? nil : .relaunch)
        }
        guard let session = speech.session(languages: languages) else {
            switch speech.state {
            case let .downloading(progress): return fail("Tony is downloading its speech model (\(Int(progress * 100))%).")
            case let .failed(message): return fail(message, .retryModel)
            default: return fail("Tony is getting ready. Try again in a moment.")
            }
        }
        generation += 1
        let generation = generation
        dismiss?.cancel()
        // A dictation still transcribing lands on its own, before this one reads the cursor.
        let previous = finishing
        finishing = nil
        self.session = session
        keyDown = .now
        handsFree = false
        preview = ""
        phase = .listening
        hotkey.dictating.store(true, ordering: .relaxed)
        announce("Listening")

        let (stream, feed) = AsyncStream.makeStream(of: [Float].self)
        self.feed = feed
        // The user waits on this work: user-initiated, so a busy Mac (a build, an agent) doesn't put the
        // voice activity detection behind, which key up would then wait for.
        feeder = Task.detached(priority: .userInitiated) { [weak self] in
            var shown = ""
            for await chunk in stream {
                await session.append(chunk)
                let preview = await session.preview
                guard preview != shown else { continue }
                shown = preview
                // Not awaited: the main thread waits on the HUD's frames, and the voice activity detection must not.
                Task { @MainActor in if self?.generation == generation { self?.preview = Cleanup.removeFillers(preview) } }
            }
        }
        cursor = Task.detached(priority: .userInitiated) {
            await previous?.value
            return Cursor.textBefore()
        }
        mic.start(keyDownAt: mach_absolute_time(), onSamples: { feed.yield($0) }, onError: { [weak self] error in
            Task { @MainActor in
                guard let self, self.generation == generation else { return }
                self.generation += 1  // its transcription must not hide this notice
                self.machine.reset()
                self.fail(error.localizedDescription, .openSettings)
            }
        })
    }

    private func stop() {
        guard phase == .listening, session != nil else { return }
        let generation = generation
        let keyUp = ContinuousClock.now
        let spoken = keyDown.duration(to: keyUp)
        let handsFree = handsFree
        phase = .transcribing
        let heard = hear()
        self.heard = heard
        let cursor = cursor
        finishing = Task {
            let (summary, raw) = await heard.value
            let text = Cleanup.removeFillers(raw)
            let before = await cursor?.value ?? nil
            guard !Task.isCancelled else { return }
            defer { if !text.isEmpty { record(raw: raw, text: text, spoken: spoken, keyUp: keyUp, handsFree: handsFree) } }
            guard self.generation == generation else {
                // A newer dictation is listening: land this one, and leave the HUD to the new one.
                if !text.isEmpty {
                    let fitted = Cleanup.fit(text, after: before, keeping: Prefs.words)
                    lastText = fitted
                    if !Paste.paste(fitted) { carry = [carry, fitted].compactMap { $0 }.joined(separator: " ") }
                }
                return
            }
            end()
            let carried = carry
            carry = nil
            if let carried {
                return insert(text.isEmpty ? carried : carried + Cleanup.fit(text, after: " ", keeping: Prefs.words))
            }
            if text.isEmpty {
                if summary.silent {
                    let lid = summary.device?.isBuiltIn == true && Devices.lidClosed
                    fail(lid ? "The lid is closed, so the built-in mic is off." : "\(summary.device?.name ?? "The mic") sends only silence.", .openSettings)
                } else {
                    phase = .idle
                }
                return
            }
            insert(Cleanup.fit(text, after: before, keeping: Prefs.words))
        }
    }

    /// Closes the mic and turns what it heard into text, off the main thread: the HUD's frames hold it while
    /// a busy WindowServer takes them, and the steps through it after key up waited 120 to 260 ms behind them.
    private func hear() -> Task<(summary: Mic.Summary, raw: String), Never> {
        let stopped = mic.stop()
        let (feed, feeder, session) = (feed, feeder, session)
        return Task.detached(priority: .userInitiated) {
            let summary = await stopped.value
            feed?.finish()
            await feeder?.value
            return (summary, await session?.finish() ?? "")
        }
    }

    /// Esc is one key away and cancels on purpose or by habit (a vim user, a popup to close): it keeps the
    /// words as the last dictation in the menu, not typed. A stray tap or a shortcut has none to keep.
    private func cancel(keeping: Bool = false) {
        guard isBusy else { return }
        generation += 1
        finishing?.cancel()
        if phase == .listening {
            if keeping { heard = hear() } else { _ = mic.stop() }
        }
        if keeping, let heard {
            Task {
                let text = Cleanup.removeFillers(await heard.value.raw)
                if !text.isEmpty { lastText = text }
            }
        }
        end()
        phase = .idle
        announce("Cancelled")
        if let carried = carry {
            carry = nil
            Paste.copy(carried)
            fail("Tony couldn't type your previous dictation: press ⌘V to paste.")
        }
    }

    private func end() {
        feed?.finish()
        hotkey.dictating.store(false, ordering: .relaxed)
        session = nil
        feed = nil
        feeder = nil
        preview = ""
        cursor = nil
        heard = nil
        finishing = nil
        handsFree = false
    }

    private func insert(_ text: String) {
        log.info("inserting \(text.count) characters")
        lastText = text
        guard Paste.paste(text) else { return pasteFailed() }
        phase = .idle
        announce("Inserted")
        warn()
    }

    func overheard(by app: String) {
        if warned.insert(app).inserted { overheard.append(app) }
    }

    /// Names the apps that heard the dictation, so the user mutes themself there before the next one.
    func warn() {
        guard !overheard.isEmpty else { return }
        let apps = overheard.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        overheard = []
        notify("macOS can't mute \(apps): mute yourself there first.")
    }

    /// Tony couldn't press ⌘V, so the text waits on the clipboard for the user's own.
    private func pasteFailed() {
        if !AXIsProcessTrusted() { return fail("Tony needs Accessibility access: press ⌘V to paste.", .openAccessibility) }
        fail("\(SecureInput.holder.map { "\($0) has secure input on" } ?? "Secure input is on"): press ⌘V to paste.")
    }

    /// Counts a dictation once its text is handed to the app, or kept for the user when it can't be.
    private func record(raw: String, text: String, spoken: Duration, keyUp: ContinuousClock.Instant, handsFree: Bool) {
        let seconds = spoken / .seconds(1), latency = Int(keyUp.duration(to: .now) / .milliseconds(1))
        stats.record(raw: raw, text: text, yourWords: Prefs.words, seconds: seconds, latency: latency, app: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        stats.save()
        Usage.count("dictation_finished", Usage.dictation(text: text, seconds: seconds, latency: latency, handsFree: handsFree))
        Task {
            await Usage.journey.mark("first_dictation")
            await Usage.journey.active()  // a new day, for a Tony that runs for days
        }
    }

    /// The HUD as it is while the user has said `preview`, transcribing after key up, or gone: for
    /// `Tony --transcribe -hud YES`, which has no mic, key, or paste, and no ducking or gate.
    func show(_ preview: String, _ phase: Phase = .listening) {
        self.preview = preview
        self.phase = phase
    }

    /// Pastes the last dictation again, from the menu.
    func pasteLast() {
        guard let lastText else { return }
        if !Paste.paste(lastText) { pasteFailed() }
    }

    /// A last dictation and stats that never happened, for the README's still (`Tony --panel`); never saved.
    func pretend(_ text: String, stats: Stats) {
        lastText = text
        self.stats = stats
    }

    /// Quitting mid-dictation inserts it first.
    func finishForQuit() async {
        if phase == .listening {
            machine.reset()
            stop()
        }
        await finishing?.value
    }

    func perform(_ action: Action) {
        onAction?(action)
        dismissNotice()
    }

    func dismissNotice() {
        if case .notice = phase { phase = .idle }
    }

    /// Shows a notice in the HUD, unless a dictation is running.
    func notify(_ message: String, _ action: Action? = nil) {
        if !isBusy { fail(message, action) }
    }

    private func fail(_ message: String, _ action: Action? = nil) {
        log.notice("\(message, privacy: .public)")
        if !isBusy { machine.reset() }
        end()
        phase = .notice(Notice(message: message, action: action))
        announce(message)
        dismiss?.cancel()
        dismiss = Task {
            try? await Task.sleep(for: .seconds(action == nil ? 3 : 8))
            guard !Task.isCancelled else { return }
            dismissNotice()
        }
    }

    private func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

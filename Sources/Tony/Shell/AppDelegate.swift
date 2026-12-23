import AppKit
import FluidAudio
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let speech = Speech()
    let permissions = Permissions()
    let updates = Updates()
    private(set) lazy var dictation = Dictation(speech: speech)
    private var hud: HUD!
    private var menuBar: MenuBar!
    private var windows: [String: NSWindow] = [:]

    static func main() {
        if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--transcribe" {
            Task { exit(await transcribe(CommandLine.arguments.dropFirst(2).prefix { !$0.hasPrefix("-") })) }
            if UserDefaults.standard.bool(forKey: "hud") {
                NSApplication.shared.setActivationPolicy(.accessory)
                NSApplication.shared.run()
            }
            RunLoop.main.run()
        }
        if CommandLine.arguments.dropFirst().first == "--panel" {
            Task { exit(await panel()) }
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApplication.shared.run()
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    /// `Tony --transcribe <audio file>... [-words '(Szymon, Supabase)'] [-realtime YES] [-hud YES]`: the speech path of a
    /// dictation (model, voice activity detection, the user's words, cleanup) without the mic or the key, fed in
    /// 20 ms chunks like the mic does, one file after another on the warm model. Times key up: what is left once
    /// the audio is in. Only `-realtime YES`, which feeds as fast as the mic would, leaves the background its time.
    /// Prints each preview the HUD would show, at its time in the audio, to standard error; `-hud YES` draws the HUD
    /// too, on its `stage`, for a window recording: `-backdrop <png>` sets the scene behind it, for the glass to bend,
    /// and `-landed <png>` swaps in the scene with the text typed the moment it lands (`scripts/readme`).
    private static func transcribe(_ paths: some Collection<String>) async -> Int32 {
        let speech = Speech()
        await speech.prepare()
        await speech.learn(Prefs.words)
        let dictation = UserDefaults.standard.bool(forKey: "hud") ? Dictation(speech: speech, ducking: nil, gate: nil) : nil
        let scenes = ["backdrop", "landed"].map(image)
        let scene = scenes[0].map(Self.scene)
        // With no scene, on a plain dark backdrop.
        let window = dictation.map { dictation in
            let hud = NSHostingView(rootView: HUDView(dictation: dictation, mic: dictation.mic)
                .background(scene == nil ? LinearGradient(colors: [Color(white: 0.2), Color(white: 0.1)], startPoint: .top, endPoint: .bottom) : nil))
            hud.frame.size = scene?.frame.size ?? HUD.size
            scene?.addSubview(hud)
            return stage(scene ?? hud)
        }
        // A beat before the first word, so a recording catches the pill coming in.
        if dictation != nil { try? await Task.sleep(for: .seconds(1)) }
        // Under the desktop picture the window is hidden, so App Nap would stop drawing it a few seconds in.
        let activity = window.map { _ in ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Drawing the HUD for a recording") }
        defer { withExtendedLifetime((window, activity)) {} }
        for path in paths {
            guard let session = speech.session(languages: Prefs.languages) else {
                print("speech not ready: \(speech.state)")
                return 1
            }
            guard let samples = try? AudioConverter().resampleAudioFile(path: path) else {
                print("can't read \(path)")
                return 1
            }
            let realtime = UserDefaults.standard.bool(forKey: "realtime"), began = ContinuousClock.now
            var shown = ""
            dictation?.show("")
            for start in stride(from: 0, to: samples.count, by: 320) {
                if realtime { try? await Task.sleep(until: began + .seconds(Double(start) / 16000), clock: .continuous) }
                let chunk = Array(samples[start..<min(start + 320, samples.count)])
                dictation?.mic.show(chunk)
                await session.append(chunk)
                let preview = Cleanup.removeFillers(await session.preview)
                if preview != shown {
                    shown = preview
                    dictation?.show(preview)
                    FileHandle.standardError.write(Data(String(format: "%5.2f s: %@\n", Double(start) / 16000, preview).utf8))
                }
            }
            let keyUp = Date()
            dictation?.show(shown, .transcribing)
            let text = Cleanup.removeFillers(await session.finish())
            print(text)
            let timing = String(format: "%.1f s of audio, key up to text %.0f ms\n", Double(samples.count) / 16000, Date().timeIntervalSince(keyUp) * 1000)
            FileHandle.standardError.write(Data(timing.utf8))
            if let dictation {
                if let landed = scenes[1] { scene?.image = landed }
                dictation.show("", .idle)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        return 0
    }

    /// `Tony --panel -backdrop <png> -stats <json> -last <text>`: the panel's Home and Settings side by side on the
    /// scene, on a `stage` for a window recording, for the README's still. The stats, their days counted back from
    /// today (0 is today), and the last dictation stand in for the user's, so theirs never show; Settings shows the
    /// preferences passed the same way, such as `-words '(Tailscale, Vercel)'`.
    private static func panel() async -> Int32 {
        guard let scene = image("backdrop").map(Self.scene),
              let json = UserDefaults.standard.string(forKey: "stats").flatMap(FileManager.default.contents(atPath:)),
              var stats = try? JSONDecoder().decode(Stats.self, from: json) else {
            print("usage: Tony --panel -backdrop <png> -stats <json> -last <text>")
            return 1
        }
        stats.days = Dictionary(uniqueKeysWithValues: stats.days.map { (Stats.day() + $0.key, $0.value) })
        let app = AppDelegate()
        app.dictation.pretend(UserDefaults.standard.string(forKey: "last") ?? "", stats: stats)
        // Ready, so Home says what to hold.
        await app.speech.prepare()
        // Their glass 48 pt apart, centered, 40 pt from the top.
        let margin = PanelBackground.margin
        let pages = NSHostingView(rootView: HStack(alignment: .top, spacing: 48 - 2 * margin) {
            MenuBar.page(.home, app: app)
            MenuBar.page(.settings, app: app)
        }
        .padding(.top, 40 - margin)
        .frame(width: scene.frame.width, height: scene.frame.height, alignment: .top))
        pages.frame = scene.bounds
        scene.addSubview(pages)
        let window = stage(scene)
        try? await Task.sleep(for: .seconds(2))
        withExtendedLifetime(window) {}
        return 0
    }

    /// The image at the path in the preference `key`, such as `-backdrop <png>`.
    private static func image(_ key: String) -> NSImage? {
        UserDefaults.standard.string(forKey: key).flatMap(NSImage.init(contentsOfFile:))
    }

    /// A scene drawn at 2x, by `scripts/readme`, at half its pixels in points.
    private static func scene(_ image: NSImage) -> NSImageView {
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: image.representations[0].pixelsWide / 2, height: image.representations[0].pixelsHigh / 2))
        view.image = image
        view.imageScaling = .scaleAxesIndependently
        return view
    }

    /// A window for `view` under the desktop picture: a window recording of it shows the same each time, and the
    /// user's screen shows none of it. `-appearance light` or `dark` sets its appearance.
    private static func stage(_ view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        // Its controls live, as the panel draws them while it holds the keyboard, yet the keyboard stays with the user.
        let live = Selector(("_setForceActiveControls:"))
        if window.responds(to: live) {
            unsafeBitCast(window.method(for: live), to: (@convention(c) (NSWindow, Selector, Bool) -> Void).self)(window, live, true)
        }
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.appearance = UserDefaults.standard.string(forKey: "appearance").map { NSAppearance(named: $0 == "light" ? .aqua : .darkAqua)! }
        window.orderFrontRegardless()
        return window
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before anything writes a preference, and before a move to Applications relaunches Tony.
        Usage.journey.opened(fresh: UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?.isEmpty ?? true)
        MoveToApplications.offerIfNeeded()
        NSApp.mainMenu = Self.mainMenu()

        dictation.hotkey.setKey(Prefs.hotkey)
        dictation.mic.use(uid: Prefs.micUID)
        dictation.languages = Prefs.languages
        dictation.onAction = { [weak self] in self?.perform($0) }
        hud = HUD(dictation: dictation, mic: dictation.mic)
        menuBar = MenuBar(app: self)
        let hudUpdate = dictation.onPhase
        dictation.onPhase = { [weak self] phase in
            hudUpdate?(phase)
            // The panel holds the keyboard: a dictation lands in its field, or, from Home, back in the user's app.
            if phase == .listening, self?.menuBar.page == .home { self?.menuBar.close() }
            if phase == .idle { self?.updates.idle() }
        }

        updates.isBusy = { [weak self] in self?.dictation.isBusy ?? false }
        updates.start()

        permissions.onAccessibility = { [weak self] trusted in
            guard let self else { return false }
            if trusted { return dictation.hotkey.start() }
            dictation.hotkey.stop()
            if Prefs.onboarded { dictation.notify("Tony lost Accessibility access, so the hotkey is off.", .openAccessibility) }
            return false
        }
        permissions.onMicrophone = { [weak self] in self?.dictation.mic.use(uid: Prefs.micUID) }
        if permissions.accessibility, !dictation.hotkey.start() {
            permissions.tapFailed()
        }
        permissions.startPolling()

        // The tap and the update timer stop while the Mac sleeps.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.permissions.accessibility, !self.dictation.hotkey.start() { self.permissions.tapFailed() }
                self.updates.checkInBackground()
            }
        }

        Task { await speech.prepare() }
        Task { await speech.learn(Prefs.words) }

        Usage.count("launched", ["onboarded": Prefs.onboarded])
        Task { await Usage.journey.active() }
        // Once onboarded, a missing permission is explained in the HUD and the menu instead.
        if !Prefs.onboarded { showOnboarding() }
    }

    /// Opening Tony again (Finder, Spotlight) while it runs: the menu bar panel, or onboarding until it's done.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Prefs.onboarded { menuBar.show(.home) } else { showOnboarding() }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A dictation still running lands first.
        guard dictation.isBusy else { return .terminateNow }
        Task {
            await dictation.finishForQuit()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        dictation.gate?.openNow()
        dictation.ducking?.restoreNow()
    }

    /// Shown while a window is open. Text fields need Edit's key equivalents: ⌘V, Tony's own paste
    /// included, goes nowhere without a Paste item.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenu(title: "Tony")
        app.addItem(withTitle: "About Tony", action: #selector(showAbout), keyEquivalent: "")
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Tony", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        for menu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    // MARK: Windows

    func showOnboarding() {
        show("onboarding", title: "Welcome to Tony") {
            OnboardingView(permissions: permissions, speech: speech, hotkey: dictation.hotkey) { [weak self] in
                self?.windows["onboarding"]?.close()
            }
        }
    }

    @objc func showSettings() {
        menuBar.show(.settings)
    }

    @objc func showAbout() {
        menuBar.show(.about)
    }

    /// The dock icon shows only while a window is open.
    private func show<Content: View>(_ id: String, title: String, @ViewBuilder content: () -> Content) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if let window = windows[id] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        windows[id] = window
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = windows.first(where: { $0.value === window })?.key else { return }
        // Done or closed, onboarding is over: a missing permission is explained in the HUD and the menu from here.
        if id == "onboarding" {
            Prefs.onboarded = true
            Task { await Usage.journey.setupFinished() }
        }
        windows[id] = nil
        if windows.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    private func perform(_ action: Dictation.Action) {
        switch action {
        case .openAccessibility: permissions.requestAccessibility()
        case .openMicrophone: Permissions.openPrivacy("Privacy_Microphone")
        case .openSettings: showSettings()
        case .retryModel: Task { await speech.prepare() }
        case .relaunch: Permissions.relaunch()
        }
    }
}

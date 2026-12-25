import AppKit
import SwiftUI
import UndertoneCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let app = AppModel()
    lazy var controller = DictationController(app: app)
    private var window: NSWindow?
    private var status: NSStatusItem?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        let env = ProcessInfo.processInfo.environment
        let testing = env["UNDERTONE_SELFTEST"] != nil || env["UNDERTONE_SNAPSHOT"] != nil
        if !testing, let id = Bundle.main.bundleIdentifier,
            let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current })
        {
            other.activate()
            return NSApp.terminate(nil)
        }
        SpeakerMute.restore()
        buildMenus()
        app.loadModel()
        app.loadCleanup()
        // A test run must not react to keys meant for a copy that is in use.
        if !testing || !Self.anotherCopyRuns { connectHotkey() }
        if !app.settings.onboarded || !app.hasMicrophone || !app.hasAccessibility {
            app.settings.onboarded = true
            showWindow()
        }
        if !testing { Task {
            while !app.isReady { try? await Task.sleep(nanoseconds: 500_000_000) }
            await controller.recoverLostDictation()
        } }
        if let wav = ProcessInfo.processInfo.environment["UNDERTONE_SELFTEST"] { selfTest(wav) }
        if let page = ProcessInfo.processInfo.environment["UNDERTONE_SNAPSHOT"] { snapshot(to: page) }
    }

    private static var anotherCopyRuns: Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0 != .current }
    }

    /// The key listener can only start once Accessibility is allowed, so keep trying until then.
    private func connectHotkey() {
        if app.hasAccessibility, controller.tap.start() { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return t.invalidate() }
                self.app.refreshPermissions()
                if self.app.hasAccessibility, self.controller.tap.start() { t.invalidate() }
            }
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        SpeakerMute.restore()
        LocalModel.shutDown()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool {
        // The self-test needs its own window to stay in front.
        if ProcessInfo.processInfo.environment["UNDERTONE_SELFTEST"] == nil { showWindow() }
        return true
    }

    private func buildMenus() {
        let main = NSMenu()
        let appItem = NSMenuItem(), editItem = NSMenuItem(), windowItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(withTitle: "Quit Undertone", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        for (t, a, k) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: t, action: Selector((a)), keyEquivalent: k)
        }
        editItem.submenu = edit
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = win
        main.items = [appItem, editItem, windowItem]
        NSApp.mainMenu = main

        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        s.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Undertone")
        s.menu = NSMenu()
        s.menu?.delegate = self
        status = s
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ t: String, _ a: Selector?, _ k: String = "") {
            let i = menu.addItem(withTitle: t, action: a, keyEquivalent: k)
            i.target = self
        }
        app.refreshPermissions()
        if !app.hasMicrophone || !app.hasAccessibility { add("Finish Setting Up…", #selector(showWindow)) }
        else if app.isReady { add("Start or Stop Dictation", #selector(toggle)) }
        else { add("Loading speech model", nil) }
        if let last = app.recent.first(where: { !$0.text.isEmpty }) {
            menu.addItem(.separator())
            add("Copy “\(last.text.prefix(36).replacingOccurrences(of: "\n", with: " "))\(last.text.count > 36 ? "…" : "")”", #selector(copyLast))
        }
        menu.addItem(.separator())
        add("Open Undertone", #selector(showWindow))
        add("Quit", #selector(quit), "q")
    }

    @objc private func toggle() { controller.tap.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func copyLast() {
        guard let d = app.recent.first(where: { !$0.text.isEmpty }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(d.text, forType: .string)
    }

    @objc func showWindow() { open(page: .home) }

    private func open(page: Page) {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Undertone"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: MainWindow(app: app, controller: controller, page: page))
            w.setContentSize(NSSize(width: 860, height: 620))
            w.center()
            window = w
        }
        app.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Developer aid: UNDERTONE_SELFTEST=speech.wav dictates a file into a real text view twice and
    /// checks the text, the spacing between the two, and that the clipboard comes back.
    private func selfTest(_ wav: String) {
        Task {
            while !app.isReady { try? await Task.sleep(nanoseconds: 200_000_000) }
            let w = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 480, height: 160), styleMask: [.titled], backing: .buffered, defer: false)
            w.title = "Undertone self-test"
            w.isReleasedWhenClosed = false
            let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 160))
            w.contentView = v
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(v)
            for _ in 0..<50 where !(NSApp.isActive && w.isKeyWindow) { try? await Task.sleep(nanoseconds: 200_000_000) }
            try? await Task.sleep(nanoseconds: 400_000_000)
            // Never paste into someone else's window.
            guard NSApp.isActive, w.isKeyWindow else { print("SELFTEST skipped: could not take focus"); LocalModel.shutDown(); exit(2) }
            let pb = NSPasteboard.general, before = Inserter.save(pb)
            let marker = "undertone-clipboard-check"
            pb.clearContents(); pb.setString(marker, forType: .string)
            let samples = (try? SpeechEngine.loadAudio(URL(fileURLWithPath: wav))) ?? []
            for round in 1...5 {
                let length = v.string.count
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
                guard NSApp.isActive, w.isKeyWindow else { print("SELFTEST round \(round): lost focus to \(front), stopped"); break }
                await controller.simulate(samples)
                try? await Task.sleep(nanoseconds: 300_000_000)
                print("SELFTEST round \(round): inserted \(v.string.count - length) characters, front \(front), still active \(NSApp.isActive), key \(w.isKeyWindow), cursor \(v.selectedRange().location) of \(v.string.count), bar \(controller.overlay.model.stage), saved \(app.history.recent().count)")
            }
            print("SELFTEST text: [\(v.string.prefix(300))]")
            if let dir = ProcessInfo.processInfo.environment["UNDERTONE_SELFTEST_FIXES"], NSApp.isActive, w.isKeyWindow {
                func load(_ n: String) -> [Float] { (try? SpeechEngine.loadAudio(URL(fileURLWithPath: "\(dir)/\(n).wav"))) ?? [] }
                v.string = ""
                for step in ["say", "change", "isaid", "scratch"] {
                    await controller.simulate(load(step))
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    print("SELFTEST after \(step): [\(v.string)]")
                }
                // Nothing focused: the text has to wait, then land once a field is clicked.
                w.makeFirstResponder(nil)
                await controller.simulate(load("say"))
                print("SELFTEST nowhere to type:", controller.overlay.model.stage)
                w.makeFirstResponder(v)
                controller.handle(.place)
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                print("SELFTEST after click: [\(v.string)]")
            }
            print("SELFTEST network:", app.isSealed ? "cut off" : "open", await Seal.attempt())
            print("SELFTEST clipboard restored:", pb.string(forType: .string) == marker)
            print("SELFTEST latency ms:", app.history.recent(limit: 2).map { Int($0.latencyMs) })
            Inserter.restore(before, to: pb)
            if Self.anotherCopyRuns { print("SELFTEST keys skipped: another copy is running") } else { await testHotkey() }
            print("SELFTEST finished")
            LocalModel.shutDown()
            exit(0)
        }
    }

    /// Posts Fn presses and checks what the listener makes of them. No recording starts.
    private func testHotkey() async {
        let seen = Seen()
        controller.tap.onEvent = { seen.add("\($0)") }
        func fn(_ down: Bool) {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: down)
            e?.type = .flagsChanged
            e?.flags = down ? .maskSecondaryFn : []
            e?.post(tap: .cghidEventTap)
        }
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        fn(true); await wait(0.6); fn(false); await wait(0.5)
        print("SELFTEST hold:", seen.take())
        fn(true); await wait(0.08); fn(false); await wait(0.1); fn(true); await wait(0.08); fn(false)
        await wait(0.6); fn(true); await wait(0.08); fn(false); await wait(0.3)
        print("SELFTEST double tap, then tap:", seen.take())
        fn(true); await wait(0.08); fn(false); await wait(0.6)
        print("SELFTEST single tap:", seen.take())
        var l = Lexicon()
        print("SELFTEST Wispr entries importable:", WisprImport.isAvailable ? WisprImport.merge(into: &l) : -1)
    }

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func add(_ s: String) { lock.withLock { items.append(s) } }
        func take() -> [String] { lock.withLock { defer { items = [] }; return items } }
    }

    /// Developer aid: UNDERTONE_SNAPSHOT=/some/folder draws every page to a PNG and quits.
    /// Add UNDERTONE_DARK=1 to draw them in dark mode.
    private func snapshot(to folder: String) {
        if ProcessInfo.processInfo.environment["UNDERTONE_DARK"] != nil { NSApp.appearance = NSAppearance(named: .darkAqua) }
        Task {
            while !app.isReady { try? await Task.sleep(nanoseconds: 300_000_000) }
            for p in Page.allCases {
                // The split view draws outside the view tree and cannot be cached, so draw the page alone.
                let h = NSHostingView(rootView: MainWindow.detail(p, app: app, controller: controller)
                    .frame(width: 690, height: 760).background(Color(nsColor: .windowBackgroundColor)))
                h.frame = NSRect(x: 0, y: 0, width: 690, height: 760)
                let w = NSWindow(contentRect: h.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = h
                w.orderBack(nil)
                try? await Task.sleep(nanoseconds: 900_000_000)
                draw(h, "\(folder)/\(p.rawValue).png")
                w.close()
            }
            if let d = app.recent.first(where: { $0.audio != nil }) {
                let h = NSHostingView(rootView: ReceiptView(app: app, dictation: d).background(Color(nsColor: .windowBackgroundColor)))
                h.frame = NSRect(x: 0, y: 0, width: 600, height: 480)
                let w = NSWindow(contentRect: h.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = h
                w.orderBack(nil)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                draw(h, "\(folder)/Receipt.png")
                w.close()
            }
            let h = NSHostingView(rootView: HearingTestPage(app: app, autostart: true).background(Color(nsColor: .windowBackgroundColor)))
            h.frame = NSRect(x: 0, y: 0, width: 690, height: 560)
            let w = NSWindow(contentRect: h.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = h
            w.orderBack(nil)
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            draw(h, "\(folder)/Hearing Test running.png")
            w.close()
            let stages: [(String, OverlayModel.Stage, Bool, String)] = [
                ("listening", .listening, false, "So the plan for tomorrow is to ship the first build and then"),
                ("locked", .listening, true, ""), ("working", .working(""), false, ""),
                ("message", .message("Nowhere to type. Copied, press ⌘V to paste"), false, ""),
                ("carrying", .carrying("Ask Sam about the numbers for Friday."), false, ""),
            ]
            for (name, stage, locked, preview) in stages {
                let m = OverlayModel()
                m.stage = stage; m.isLocked = locked; m.preview = preview
                m.levels = (0..<28).map { CGFloat(abs(sin(Double($0) * 0.7))) }
                let h = NSHostingView(rootView: OverlayView(model: m, finish: {}, cancel: {}))
                h.frame = NSRect(x: 0, y: 0, width: 520, height: 180)
                let w = NSWindow(contentRect: h.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = h
                try? await Task.sleep(nanoseconds: 300_000_000)
                draw(h, "\(folder)/overlay-\(name).png")
            }
            NSApp.terminate(nil)
        }
    }

    private func draw(_ v: NSView, _ path: String) {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

let application = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()

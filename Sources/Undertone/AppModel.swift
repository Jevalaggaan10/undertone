import AppKit
import AVFoundation
import Security
import ServiceManagement
import UndertoneCore

/// State shared by the windows, the menu and the dictation controller.
@MainActor
final class AppModel: ObservableObject {
    enum ModelState: Equatable { case loading(Double), ready, failed(String) }

    @Published var settings: AppSettings { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    @Published var lexicon: Lexicon { didSet { if lexicon != oldValue { lexiconChanged() } } }
    @Published var modelState: ModelState = .loading(0)
    @Published var recent: [Dictation] = []
    @Published var stats = Stats()
    @Published var hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    @Published var hasAccessibility = AXIsProcessTrusted()
    @Published var search = "" { didSet { refresh() } }

    let history = History()
    let engine = SpeechEngine()
    var onSettingsChange: ((AppSettings) -> Void)?
    @Published var cleanupState: ModelState = LocalModel.isInstalled ? .ready : .loading(0)

    init() {
        settings = JSONFile.load(AppSettings.self, "settings.json") ?? AppSettings()
        lexicon = JSONFile.load(Lexicon.self, "dictionary.json") ?? Lexicon()
        history.pruneAudio(days: settings.audioDays)
        refresh()
    }

    var isReady: Bool { modelState == .ready }

    @Published var isSealed = false
    /// A choice was made that needs the network, which a sealed app no longer has.
    @Published var needsRestart = false

    /// Cuts off the network as soon as nothing is left to download.
    private func sealIfDone() {
        guard settings.seal, !isSealed, isReady, cleanupState == .ready || settings.cleanup != .smart, settings.rewriter != .custom else { return }
        isSealed = Seal.engage(ollama: settings.rewriter == .ollama)
    }

    /// Opens a fresh copy, which can go online until its models are complete.
    func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The path is an argument, never part of the script.
        p.arguments = ["-c", "sleep 1.5; /usr/bin/open \"$1\"", "sh", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    func loadModel() {
        if Seal.isOn, !SpeechEngine.isInstalled(settings.model) {
            needsRestart = true
            return
        }
        modelState = .loading(0)
        let model = settings.model, words = lexicon.words, german = settings.mixesGerman
        Task {
            do {
                try await engine.load(model) { p in
                    Task { @MainActor in if case .loading = self.modelState { self.modelState = .loading(p) } }
                }
                await engine.setVocabulary(words)
                await engine.setGerman(german, isRealWord: Self.isEnglishWord)
                if settings.model == model { modelState = .ready; sealIfDone() }
                if settings.formulas { Task { await engine.prepareGaps() } }
            } catch {
                modelState = .failed(error.localizedDescription)
            }
            rewriter.warmUp()
        }
    }

    /// Fetches the cleanup model if needed. Dictation works without it, with rules alone.
    func loadCleanup() {
        guard settings.cleanup == .smart else { return }
        if Seal.isOn, !LocalModel.isInstalled { needsRestart = true; return }
        if !LocalModel.isInstalled { cleanupState = .loading(0) }
        Task {
            do {
                try await LocalModel.install { p in Task { @MainActor in if case .loading = self.cleanupState { self.cleanupState = .loading(p) } } }
                await LocalModel.shared.prepare()
                cleanupState = .ready
                sealIfDone()
            } catch { cleanupState = .failed(error.localizedDescription) }
        }
    }

    var rewriter: Rewriter { Rewriter(settings: settings, apiKey: settings.rewriter == .custom ? Keychain.read() : nil) }

    func refresh() {
        recent = history.recent(matching: search)
        stats = history.stats()
    }

    func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, ax = AXIsProcessTrusted()
        if mic != hasMicrophone { hasMicrophone = mic }
        if ax != hasAccessibility { hasAccessibility = ax }
    }

    private func settingsChanged(from old: AppSettings) {
        JSONFile.save(settings, "settings.json")
        onSettingsChange?(settings)
        if settings.cleanup == .smart, old.cleanup != .smart { loadCleanup() }
        if old.model != settings.model { loadModel() }
        if old.mixesGerman != settings.mixesGerman {
            let on = settings.mixesGerman
            Task { await engine.setGerman(on, isRealWord: Self.isEnglishWord) }
        }
        if settings.formulas, !old.formulas { Task { await engine.prepareGaps() } }
        if old.rewriter != settings.rewriter {
            rewriter.warmUp()
            if isSealed, settings.rewriter != .apple { needsRestart = true }
        }
        if old.seal != settings.seal { if settings.seal { sealIfDone() } else if isSealed { needsRestart = true } }
        if old.audioDays != settings.audioDays { history.pruneAudio(days: settings.audioDays); refresh() }
    }

    static func isEnglishWord(_ w: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
    }

    private func lexiconChanged() {
        JSONFile.save(lexicon, "dictionary.json")
        let words = lexicon.words
        Task { await engine.setVocabulary(words) }
    }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }

    /// 0 means "Do Nothing", the setting that keeps Fn free for dictation.
    static var fnKeyIsFree: Bool {
        CFPreferencesAppSynchronize("com.apple.HIToolbox" as CFString)
        let v = CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, "com.apple.HIToolbox" as CFString) as? Int
        return v == 0
    }

    static var wisprIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.electron.wispr-flow").isEmpty
    }

    static func openSettings(_ pane: String) {
        if let u = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(u) }
    }
}

/// The API key for a custom server is kept in the login keychain, not in the settings file.
enum Keychain {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "Undertone", kSecAttrAccount: "custom-server",
    ]
    static func read() -> String? {
        var q = query
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func write(_ key: String) {
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return }
        var q = query
        q[kSecValueData] = Data(key.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
}

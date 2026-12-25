import AppKit
import UndertoneCore

/// Records one dictation at a time and finishes them in order. A new one can start while the last is
/// still being typed out.
@MainActor
final class DictationController {
    /// Everything one dictation needs, so two never mix.
    private final class Job {
        let number: Int
        let target: NSRunningApplication?
        let draft: LiveDraft
        var isCommand: Bool
        var audio: [Float] = []
        var voice = VoiceActivity()
        var released = Date()
        var note: String?
        var bundle: String { target?.bundleIdentifier ?? "" }

        init(number: Int, target: NSRunningApplication?, draft: LiveDraft, isCommand: Bool) {
            self.number = number; self.target = target; self.draft = draft; self.isCommand = isCommand
        }
    }

    private let app: AppModel
    private let recorder = Recorder()
    private let inserter = Inserter()
    let tap = HotkeyTap()
    let overlay = Overlay()

    private var recording: Job?
    private var finishing = 0
    private var queue: Task<Void, Never>?
    private var draftTask: Task<Void, Never>?
    private var learnTask: Task<Void, Never>?
    private var count = 0
    private struct Inserted { var bundle: String; var text: String; var at = Date(); var rich = false }
    private var lastInsert: Inserted?
    private var carried: (text: String, html: String?)?
    private var carryTimeout: Task<Void, Never>?
    private var movedSinceInsert = true

    init(app: AppModel) {
        self.app = app
        tap.configure(app.settings.hotkey)
        app.onSettingsChange = { [weak self] in self?.apply($0) }
        apply(app.settings)
        tap.onEvent = { [weak self] e in DispatchQueue.main.async { self?.handle(e) } }
        tap.onUserInput = { [weak self] in DispatchQueue.main.async { self?.movedSinceInsert = true } }
        recorder.onReady = { [weak self] in DispatchQueue.main.async { self?.listening() } }
        recorder.onLevel = { [weak self] l in DispatchQueue.main.async { if self?.recording != nil { self?.overlay.push(level: l) } } }
        recorder.onInterrupted = { [weak self] in DispatchQueue.main.async { self?.interrupted() } }
        overlay.onFinish = { [weak self] in self?.tap.toggle() }
        overlay.onCancel = { [weak self] in self?.tap.reset(); self?.cancel() }
    }

    private func apply(_ s: AppSettings) {
        tap.configure(s.hotkey)
        tap.claimTransforms(s.transformKeys ? s.transforms.count : 0)
    }

    func handle(_ e: HotkeyTap.Event) {
        switch e {
        case .start(let command): begin(command: command)
        case .command: if let recording { recording.isCommand = true; overlay.model.isCommand = true }
        case .lock: if recording != nil { overlay.lock() }
        case .finish: finish()
        case .cancel: cancel()
        case .pasteLast: pasteLast()
        case .transform(let n): transform(n)
        case .place: place()
        case .dropCarried: stopCarrying(); overlay.showMessage("Left on the clipboard")
        }
    }

    private var finisher: Finisher {
        // Asked in English, because by default macOS accepts a word from any language it knows.
        Finisher(settings: app.settings, lexicon: app.lexicon, isRealWord: { w in
            NSSpellChecker.shared.checkSpelling(
                of: w, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        })
    }

    // MARK: Recording

    private func begin(command: Bool) {
        guard recording == nil else { return }
        guard app.isReady else {
            if case .failed(let why) = app.modelState { return refuse("Speech model did not load: \(why)") }
            return refuse("Speech model is still loading")
        }
        app.refreshPermissions()
        guard app.hasMicrophone else { return refuse("Undertone needs microphone access") }
        let target = NSWorkspace.shared.frontmostApplication
        if let id = target?.bundleIdentifier, app.settings.blockedApps.contains(id) {
            return refuse("Dictation is off in \(target?.localizedName ?? "this app")")
        }
        learnTask?.cancel()
        stopCarrying()
        count += 1
        let draft = LiveDraft(engine: app.engine, finisher: finisher, category: .of(bundleID: target?.bundleIdentifier))
        let job = Job(number: count, target: target, draft: draft, isCommand: command)
        recording = job
        overlay.showArming(command: command, near: target)
        // Ready by the first pause, even if the model was freed while idle.
        if app.settings.cleanup == .smart { Task.detached { await LocalModel.shared.prepare() } }
        recorder.start(settings: app.settings) { [weak self] r in
            guard case .failure(let error) = r else { return }
            DispatchQueue.main.async {
                guard let self, self.recording === job else { return }
                self.recording = nil
                self.refuse(error.localizedDescription)
            }
        }
    }

    private func refuse(_ why: String) {
        tap.reset()
        overlay.showMessage(why)
    }

    private func listening() {
        guard let job = recording else { return }
        overlay.showListening()
        // The start sound comes before muting, so it is still heard.
        if app.settings.sounds { Sounds.start() }
        if app.settings.muteWhileDictating {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in if recording === job { SpeakerMute.mute() } }
        }
        draftTask = Task { [weak self] in
            var previewed = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let self, self.recording === job, !Task.isCancelled else { return }
                let voice = self.recorder.activity()
                guard voice.heardSpeech else { continue }
                if voice.silence >= LiveDraft.pause {
                    let recorder = self.recorder
                    if let d = await job.draft.consider({ recorder.snapshot() }, voice: voice) {
                        self.show(d.raw, for: job)
                        previewed = voice.count
                    }
                } else if voice.count - previewed > 22_000 {
                    previewed = voice.count
                    if let words = await job.draft.preview(self.recorder.snapshot()) { self.show(words, for: job) }
                }
            }
        }
    }

    private func show(_ words: String, for job: Job) {
        guard recording === job, app.settings.livePreview else { return }
        overlay.model.preview = String(words.suffix(220))
    }

    private func interrupted() {
        guard recording != nil else { return }
        tap.reset()
        finish(note: "Microphone disconnected. Kept what was heard.")
    }

    func cancel() {
        guard recording != nil else { return }
        recording = nil
        draftTask?.cancel()
        SpeakerMute.restore()
        overlay.hide()
        recorder.stop { _, _ in Recorder.clearRecovery() }
    }

    // MARK: Finishing

    private func finish(note: String? = nil) {
        guard let job = recording else { return }
        recording = nil
        draftTask?.cancel()
        job.released = Date()
        job.note = note
        finishing += 1
        overlay.showWorking()
        recorder.stop { [weak self] samples, voice in
            DispatchQueue.main.async {
                SpeakerMute.restore()
                job.audio = samples
                job.voice = voice
                self?.enqueue(job)
            }
        }
    }

    /// Texts are inserted in the order they were spoken.
    private func enqueue(_ job: Job) {
        let before = queue
        queue = Task { [weak self] in
            await before?.value
            await self?.process(job)
            self?.finishing -= 1
        }
    }

    /// Messages and hiding must not disturb a newer recording's bar.
    private func say(_ text: String) { if recording == nil { overlay.showMessage(text) } }
    private func clearOverlay() { if recording == nil { overlay.hide() } }
    private func clearRecovery() { if recording == nil { Recorder.clearRecovery() } }

    private func process(_ job: Job) async {
        defer { clearRecovery() }
        guard job.audio.count > 3_200 else { return clearOverlay() }
        guard job.voice.heardSpeech, job.voice.peak > 0.0015 else { return say("No sound from the microphone") }
        var entry = Dictation(
            app: job.target?.localizedName ?? "", bundleID: job.bundle, seconds: Double(job.audio.count) / 16_000, status: "failed")
        do {
            let out = try await job.draft.final(job.audio, voice: job.voice)
            entry.raw = out.raw
            guard !out.raw.isEmpty else { return say("Didn't catch any words") }
            if job.isCommand { try await runCommand(out.raw, &entry, job) } else { await insert(out.result, &entry, job) }
            if let note = job.note { say(note) }
        } catch {
            entry.text = entry.raw
            remember(entry, audio: job.audio)
            say(error.localizedDescription + " Saved in History.")
        }
    }

    private func insert(_ done: Finisher.Result, _ entry: inout Dictation, _ job: Job) async {
        let focus = app.settings.useCursorContext || app.settings.learnWords ? Focus.read() : Focus()
        guard !focus.isSecure else { return say("Not typing into a password field") }
        if await fixLast(entry.raw, focus, &entry, job) { return }
        guard !done.text.isEmpty || done.pressReturn else { return say("Only filler words, nothing to type") }
        let follows = !movedSinceInsert && lastInsert?.bundle == job.bundle && !(lastInsert?.text.last?.isWhitespace ?? true)
        let text = TextPipeline.fit(
            done.text, into: app.settings.useCursorContext ? focus.context : CursorContext(), followsOwnText: follows)
        entry.latencyMs = Date().timeIntervalSince(job.released) * 1000
        entry.text = done.text
        entry.words = done.text.split(whereSeparator: \.isWhitespace).count
        entry.status = "done"
        // Saved before inserting, so the words survive whatever the other app does.
        remember(entry, audio: job.audio)
        // Real lists where rich text is normal. Chat boxes and code get plain text.
        let rich = [.email, .other].contains(AppCategory.of(bundleID: job.bundle)) ? Finisher.html(text) : nil
        let landed = text.isEmpty ? true : await inserter.insert(text, html: rich)
        guard landed else { return carry(text, html: rich) }
        if done.pressReturn { inserter.pressReturn() }
        lastInsert = done.pressReturn ? nil : Inserted(bundle: job.bundle, text: text, rich: rich != nil)
        movedSinceInsert = false
        if app.settings.sounds, recording == nil { Sounds.done() }
        clearOverlay()
        if app.settings.learnWords, recording == nil, let e = focus.element { watchForFixes(e, inserted: done.text) }
    }

    // MARK: Fixing by voice

    /// "No, I said Qwen" right after dictating repairs that text. Returns false for ordinary speech.
    private func fixLast(_ said: String, _ focus: Focus, _ entry: inout Dictation, _ job: Job) async -> Bool {
        guard app.settings.voiceFixes, let last = lastInsert, !last.rich, !movedSinceInsert, last.bundle == job.bundle,
            Date().timeIntervalSince(last.at) < 90, let change = VoiceFix.apply(said, to: last.text)
        else { return false }
        // If the app shows what is before the cursor, make sure it is still our text.
        if let before = focus.context.before {
            func flat(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            guard flat(before).hasSuffix(flat(String(last.text.suffix(40)))) else { return false }
        }
        let edit = VoiceFix.edit(from: last.text, to: change.text)
        guard edit.delete <= 600 else { return false }
        await inserter.deleteBack(edit.delete)
        if !edit.insert.isEmpty, !(await inserter.insert(edit.insert)) {
            say("Could not type the fix. It is copied")
            return true
        }
        lastInsert = change.text.isEmpty ? nil : Inserted(bundle: job.bundle, text: change.text)
        movedSinceInsert = false
        entry.text = change.text
        entry.status = "fix"
        entry.latencyMs = Date().timeIntervalSince(job.released) * 1000
        remember(entry, audio: job.audio)
        if let w = change.learned, w.split(separator: " ").count <= 3 {
            let known = NSSpellChecker.shared.checkSpelling(of: w.lowercased(), startingAt: 0).location == NSNotFound
            if !known {
                let new = app.lexicon.add(word: w)
                // The same mistake again is fixed outright, unless what was heard is a real word too.
                if let heard = change.misheard, !heard.contains(" "), heard.lowercased() != w.lowercased(),
                    NSSpellChecker.shared.checkSpelling(of: heard.lowercased(), startingAt: 0).location != NSNotFound,
                    !app.lexicon.replacements.contains(where: { $0.phrase.lowercased() == heard.lowercased() }) {
                    app.lexicon.replacements.append(Replacement(phrase: heard, replacement: w))
                }
                if new { say("Fixed, and learned “\(w)”"); return true }
            }
        }
        clearOverlay()
        return true
    }

    // MARK: Carrying

    /// Nothing took the text, so keep hold of it until the user clicks into a field.
    private func carry(_ text: String, html: String?) {
        guard app.settings.carryText, recording == nil else { return say("Nowhere to type. Copied, press ⌘V to paste") }
        carried = (text, html)
        tap.setCarrying(true)
        overlay.showCarrying(text)
        carryTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.carried != nil else { return }
            self.stopCarrying()
            self.say("Left on the clipboard")
        }
    }

    private func stopCarrying() {
        inserter.returnDisplaced(ifStill: "")
        carried = nil
        carryTimeout?.cancel()
        tap.setCarrying(false)
    }

    private func place() {
        guard let c = carried, finishing == 0 else { return }
        finishing += 1
        Task {
            defer { finishing -= 1 }
            // Let the click move the focus first.
            try? await Task.sleep(nanoseconds: 180_000_000)
            let focus = Focus.read()
            guard !focus.isSecure, carried != nil else { return }
            let text = TextPipeline.fit(c.text, into: app.settings.useCursorContext ? focus.context : CursorContext())
            guard await inserter.insert(text, html: c.html) else { return }
            inserter.returnDisplaced(ifStill: c.text)
            stopCarrying()
            clearOverlay()
            lastInsert = Inserted(bundle: NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "", text: text, rich: c.html != nil)
            movedSinceInsert = false
        }
    }

    private func runCommand(_ instruction: String, _ entry: inout Dictation, _ job: Job) async throws {
        let focus = Focus.read()
        guard !focus.isSecure else { return say("Not typing into a password field") }
        let selection = focus.selection.isEmpty ? await inserter.copySelection() : focus.selection
        if recording == nil { overlay.showWorking(selection.isEmpty ? "Writing" : "Editing selection") }
        let out = try await app.rewriter.edit(selection: selection, instruction: instruction)
        entry.text = out
        entry.words = out.split(whereSeparator: \.isWhitespace).count
        entry.latencyMs = Date().timeIntervalSince(job.released) * 1000
        entry.status = "command"
        remember(entry, audio: job.audio)
        if await inserter.insert(out) { clearOverlay() } else { say("Nowhere to type. Copied, press ⌘V to paste") }
        lastInsert = nil
    }

    /// Runs a saved instruction on the selected text.
    private func transform(_ n: Int) {
        guard recording == nil, finishing == 0, app.settings.transforms.indices.contains(n) else { return }
        let t = app.settings.transforms[n], target = NSWorkspace.shared.frontmostApplication
        finishing += 1
        Task {
            defer { finishing -= 1 }
            let focus = Focus.read()
            guard !focus.isSecure else { return }
            let selection = focus.selection.isEmpty ? await inserter.copySelection() : focus.selection
            guard !selection.isEmpty else { return say("Select some text first") }
            guard selection.split(whereSeparator: \.isWhitespace).count <= 3_000 else { return say("That is too long. Select up to 3,000 words") }
            overlay.showArming(command: true, near: target)
            overlay.showWorking(t.name)
            do {
                let out = try await app.rewriter.edit(selection: selection, instruction: t.prompt)
                guard NSWorkspace.shared.frontmostApplication == target else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(out, forType: .string)
                    return say("You switched apps. The result is copied")
                }
                if await inserter.insert(out) { clearOverlay() }
            } catch { say(error.localizedDescription) }
        }
    }

    private func pasteLast() {
        guard recording == nil, finishing == 0, let last = app.history.recent(limit: 1).first, !last.text.isEmpty else { return }
        Task { _ = await inserter.insert(last.text) }
    }

    // MARK: History

    private func remember(_ entry: Dictation, audio: [Float] = []) {
        guard app.settings.keepHistory else { return }
        var d = entry
        if app.settings.audioDays > 0, !audio.isEmpty {
            let name = d.id + ".wav", url = Folders.audio.appendingPathComponent(name)
            d.audio = name
            DispatchQueue.global(qos: .utility).async { try? WAV.write(audio, to: url) }
        }
        app.history.save(d)
        app.refresh()
    }

    /// Transcribes a saved recording again, for example after a failure or a model change.
    func retry(_ d: Dictation) async {
        guard let name = d.audio, app.isReady,
            let s = try? SpeechEngine.loadAudio(Folders.audio.appendingPathComponent(name)),
            let t = try? await app.engine.transcribe(s, language: app.settings.language)
        else { return overlay.showMessage("Could not transcribe that recording") }
        var n = d
        n.raw = t.text
        n.text = await finisher.finish(t.text, category: .of(bundleID: d.bundleID)).text
        n.words = n.text.split(whereSeparator: \.isWhitespace).count
        n.status = "done"
        remember(n)
    }

    /// Finishes a dictation that was cut off by a crash or a forced quit.
    func recoverLostDictation() async {
        guard let s = Recorder.recovered() else { return Recorder.clearRecovery() }
        var d = Dictation(app: "Recovered", seconds: Double(s.count) / 16_000, status: "failed")
        guard let t = try? await app.engine.transcribe(s, language: app.settings.language), !t.text.isEmpty else {
            return Recorder.clearRecovery()
        }
        d.raw = t.text
        d.text = await finisher.finish(t.text, category: .other).text
        d.words = d.text.split(whereSeparator: \.isWhitespace).count
        d.status = "done"
        remember(d, audio: s)
        Recorder.clearRecovery()
        overlay.showMessage("Recovered an unfinished dictation. It is in History")
    }

    /// Plays recorded audio through the same path as live speech, in real time. Used by the self-test.
    func simulate(_ samples: [Float]) async {
        let target = NSWorkspace.shared.frontmostApplication
        let job = Job(number: 0, target: target, draft: LiveDraft(engine: app.engine, finisher: finisher, category: .other), isCommand: false)
        var voice = VoiceActivity()
        for at in stride(from: 0, to: samples.count, by: 1_600) {
            let end = min(samples.count, at + 1_600), now = Date()
            voice.add(Array(samples[at..<end]))
            _ = await job.draft.consider({ Array(samples[..<end]) }, voice: voice)
            let left = 0.1 - Date().timeIntervalSince(now)
            if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1e9)) }
        }
        job.audio = samples
        job.voice = voice
        job.released = Date()
        finishing += 1
        await process(job)
        finishing -= 1
    }

    // MARK: Learning

    /// Watches the field briefly for spelling fixes to the words just inserted.
    private func watchForFixes(_ e: AXUIElement, inserted: String) {
        learnTask = Task { [weak self] in
            var last: String?
            for _ in 0..<15 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let v = Focus.value(of: e), v.count < 60_000, !v.isEmpty else { break }
                last = v
                if Task.isCancelled { break }
            }
            guard let self, let last else { return }
            for fix in WordLearner.fixes(inserted: inserted, field: last) { self.learn(fix) }
        }
    }

    private func learn(_ fix: WordLearner.Fix) {
        func isRealWord(_ w: String) -> Bool {
            NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0).location == NSNotFound
        }
        let unusual = fix.corrected.dropFirst().contains(where: \.isUppercase) || !isRealWord(fix.corrected.lowercased())
        guard unusual, app.lexicon.add(word: fix.corrected) else { return }
        // Swap automatically only when the misheard form is not itself a word.
        if fix.heard.lowercased() != fix.corrected.lowercased(), !isRealWord(fix.heard.lowercased()) {
            app.lexicon.replacements.append(Replacement(phrase: fix.heard, replacement: fix.corrected))
        }
        if recording == nil, finishing == 0 { overlay.showMessage("Learned “\(fix.corrected)”") }
    }
}

enum Sounds {
    private static let startSound = NSSound(named: "Tink"), doneSound = NSSound(named: "Pop")
    static func start() { play(startSound) }
    static func done() { play(doneSound) }
    private static func play(_ s: NSSound?) { s?.stop(); s?.volume = 0.25; s?.play() }
}

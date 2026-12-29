import SwiftUI
import UndertoneCore

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", history = "History", speaking = "Speaking", compare = "Hearing Test", dictionary = "Dictionary", snippets = "Snippets", style = "Style", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "waveform"
        case .history: return "clock"
        case .speaking: return "chart.bar"
        case .compare: return "ear"
        case .dictionary: return "character.book.closed"
        case .snippets: return "text.insert"
        case .style: return "textformat"
        case .settings: return "gearshape"
        }
    }
}

struct MainWindow: View {
    @ObservedObject var app: AppModel
    let controller: DictationController
    @State var page: Page? = .home

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { p in Label(p.rawValue, systemImage: p.icon).tag(p) }
                .navigationSplitViewColumnWidth(170)
        } detail: {
            Self.detail(page ?? .home, app: app, controller: controller)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle((page ?? .home).rawValue)
        }
        .frame(minWidth: 760, minHeight: 520)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in app.refreshPermissions() }
    }

    @ViewBuilder static func detail(_ page: Page, app: AppModel, controller: DictationController) -> some View {
        switch page {
        case .home: HomePage(app: app)
        case .history: HistoryPage(app: app, controller: controller)
        case .speaking: SpeakingPage(app: app)
        case .compare: HearingTestPage(app: app)
        case .dictionary: DictionaryPage(app: app)
        case .snippets: SnippetsPage(app: app)
        case .style: StylePage(app: app)
        case .settings: SettingsPage(app: app)
        }
    }
}

// MARK: Home

struct HomePage: View {
    @ObservedObject var app: AppModel
    @State private var tryIt = ""

    private var isSetUp: Bool {
        app.hasMicrophone && app.hasAccessibility && app.isReady && (app.cleanupState == .ready || app.settings.cleanup != .smart)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if isSetUp {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hold \(app.settings.hotkey.short) and speak").font(.title.weight(.semibold))
                        Text("Release to insert the text. Double-tap to keep listening, Escape to cancel.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    SetupList(app: app)
                }
                notices
                SealRow(app: app)
                TextField("Click here and try it", text: $tryIt, axis: .vertical)
                    .lineLimit(3...6).textFieldStyle(.roundedBorder).font(.body)
                HStack(alignment: .top, spacing: 32) {
                    figure(app.stats.wordsThisWeek.formatted(), "words this week")
                    figure(app.stats.words.formatted(), "words in total")
                    figure(app.stats.wordsPerMinute == 0 ? "–" : Int(app.stats.wordsPerMinute).formatted(), "words a minute")
                    figure(app.stats.medianLatency == 0 ? "–" : "\(Int(app.stats.medianLatency)) ms", "typical wait")
                    figure(app.stats.streak.formatted(), app.stats.streak == 1 ? "day streak" : "days streak")
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    shortcut("Hold \(app.settings.hotkey.short)", "Dictate")
                    shortcut("Double-tap \(app.settings.hotkey.short)", "Dictate hands-free. Tap once to finish")
                    shortcut("\(app.settings.hotkey.short) + \(app.settings.hotkey == .rightControl ? "⇧" : "⌃")", "Say how to change the selected text")
                    shortcut("“No, I said…”", "Fix what you just dictated. “Change Tuesday to Friday” and “scratch that” work too")
                    shortcut("⌃⌘V", "Paste the last dictation again")
                    shortcut("esc", "Cancel")
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading)
        }
    }

    @ViewBuilder private var notices: some View {
        if AppModel.wisprIsRunning {
            Label("Wispr Flow is running too. If both use the same key, both will type. Quit one of them.",
                  systemImage: "exclamationmark.triangle")
        }
        if app.settings.hotkey == .fn, !AppModel.fnKeyIsFree {
            HStack {
                Label("macOS also uses the Globe key. Set “Press 🌐 key to” to “Do Nothing”.", systemImage: "globe")
                Button("Open Keyboard Settings") { AppModel.openSettings("com.apple.Keyboard-Settings.extension") }
            }
        }
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func shortcut(_ keys: String, _ what: String) -> some View {
        GridRow {
            Text(keys).font(.body.weight(.medium))
            Text(what).foregroundStyle(.secondary)
        }
    }
}

struct SetupList: View {
    @ObservedObject var app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Finish setting up").font(.title.weight(.semibold))
            step(app.hasMicrophone, "Microphone", "To hear you. Audio is transcribed on this Mac.") {
                Button("Allow") {
                    AVMicrophone.request { granted in
                        if !granted { AppModel.openSettings("com.apple.preference.security?Privacy_Microphone") }
                        app.refreshPermissions()
                    }
                }
            }
            step(app.hasAccessibility, "Accessibility", "To notice the dictation key and type into other apps.") {
                Button("Allow") {
                    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                }
            }
            switch app.modelState {
            case .ready: step(true, "Speech model", "Ready.") { EmptyView() }
            case .loading(let p):
                step(false, "Speech model", "About 500 MB, downloaded once from Hugging Face. The first start can take a few minutes.") {
                    ProgressView(value: p).frame(width: 120)
                }
            case .failed(let why): step(false, "Speech model", why) { Button("Try Again") { app.loadModel() } }
            }
            switch app.cleanupState {
            case .ready: step(true, "Cleanup model", "Ready.") { EmptyView() }
            case .loading(let p):
                step(false, "Cleanup model", "About 640 MB. You can dictate before it is done.") { ProgressView(value: p).frame(width: 120) }
            case .failed(let why): step(false, "Cleanup model", why) { Button("Try Again") { app.loadCleanup() } }
            }
        }
    }

    private func step<V: View>(_ done: Bool, _ title: String, _ detail: String, @ViewBuilder action: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Color.green : Color.secondary)
                .accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !done { action() }
        }
    }
}

// MARK: History

struct HistoryPage: View {
    @ObservedObject var app: AppModel
    let controller: DictationController
    @State private var confirmClear = false
    @State private var showRaw: String?
    @State private var receipt: Dictation?

    var body: some View {
        Group {
            if app.recent.isEmpty {
                ContentUnavailableView(
                    app.search.isEmpty ? "No dictations yet" : "No matches", systemImage: "clock",
                    description: Text(app.search.isEmpty ? "What you dictate shows up here, on this Mac only." : "Try another word."))
            } else {
                List(app.recent) { d in row(d) }
            }
        }
        .searchable(text: $app.search, prompt: "Search text or app")
        .sheet(item: $receipt) { ReceiptView(app: app, dictation: $0) }
        .toolbar { Button("Delete All") { confirmClear = true }.disabled(app.recent.isEmpty) }
        .confirmationDialog("Delete all history and recordings?", isPresented: $confirmClear) {
            Button("Delete All", role: .destructive) { app.history.deleteAll(); app.refresh() }
        } message: { Text("This cannot be undone.") }
    }

    private func row(_ d: Dictation) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if d.status == "failed" {
                Text(d.text.isEmpty ? "Not transcribed" : d.text).foregroundStyle(.secondary)
            } else {
                Text(showRaw == d.id ? d.raw : d.text).textSelection(.enabled)
            }
            HStack(spacing: 12) {
                Text(d.date.formatted(date: .abbreviated, time: .shortened))
                if !d.app.isEmpty { Text(d.app) }
                if d.words > 0 { Text(d.words == 1 ? "1 word" : "\(d.words) words") }
                Spacer()
                if d.raw != d.text, !d.raw.isEmpty {
                    Button(showRaw == d.id ? "Show Final" : "Show Original") { showRaw = showRaw == d.id ? nil : d.id }
                }
                if d.audio != nil { Button("Listen") { receipt = d } }
                if d.audio != nil { Button("Transcribe Again") { Task { await controller.retry(d) } } }
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(showRaw == d.id ? d.raw : d.text, forType: .string)
                }
                Button("Delete") { app.history.delete(id: d.id); app.refresh() }
            }
            .font(.callout).foregroundStyle(.secondary).buttonStyle(.link)
        }
        .padding(.vertical, 5)
    }
}

// MARK: Dictionary and snippets

struct DictionaryPage: View {
    @ObservedObject var app: AppModel
    @State private var word = ""
    @State private var heard = ""
    @State private var meant = ""
    @State private var imported: String?

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Word", text: $word, prompt: Text("Name or term, spelled your way")).onSubmit(addWord)
                    Button("Add Word", action: addWord).disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(app.lexicon.words, id: \.self) { w in
                    row(Text(w)) { app.lexicon.words.removeAll { $0 == w } }
                }
            } header: { Text("Words to recognise") } footer: {
                Text("The speech model listens for these. Words you correct after dictating are added by themselves.")
            }
            Section("Always replace") {
                HStack {
                    TextField("Heard", text: $heard, prompt: Text("What it writes"))
                    TextField("Meant", text: $meant, prompt: Text("What you meant"))
                    Button("Add") {
                        app.lexicon.replacements.append(Replacement(phrase: heard, replacement: meant)); heard = ""; meant = ""
                    }.disabled(heard.isEmpty || meant.isEmpty)
                }
                ForEach(app.lexicon.replacements) { r in
                    row(Text("\(r.phrase)  →  \(r.replacement)")) { app.lexicon.replacements.removeAll { $0.id == r.id } }
                }
            }
            if !app.lexicon.mixups.isEmpty {
                Section {
                    ForEach(app.lexicon.mixups) { r in
                        row(Text("\(r.phrase)  →  \(r.replacement)")) { app.lexicon.mixups.removeAll { $0.id == r.id } }
                    }
                } header: { Text("Mixed up before") } footer: {
                    Text("Learned from your corrections. Used only where the second word suits the sentence.")
                }
            }
            if WisprImport.isAvailable {
                Section {
                    HStack {
                        Text(imported ?? "Copy your words and snippets from Wispr Flow on this Mac.")
                        Spacer()
                        Button("Import") {
                            var l = app.lexicon
                            let n = WisprImport.merge(into: &l)
                            app.lexicon = l
                            imported = n == 0 ? "Nothing new to import." : "Imported \(n) \(n == 1 ? "entry" : "entries")."
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addWord() { if app.lexicon.add(word: word) { word = "" } }
}

private func row(_ label: Text, remove: @escaping () -> Void) -> some View {
    HStack {
        label.lineLimit(2)
        Spacer()
        Button("Remove", action: remove).buttonStyle(.link)
    }
}

struct SnippetsPage: View {
    @ObservedObject var app: AppModel
    @State private var phrase = ""
    @State private var text = ""

    var body: some View {
        Form {
            Section {
                TextField("When I say", text: $phrase, prompt: Text("my calendar link"))
                TextField("Type", text: $text, prompt: Text("https://…"), axis: .vertical).lineLimit(2...8)
                Button("Add Snippet") {
                    app.lexicon.snippets.append(Replacement(phrase: phrase, replacement: text)); phrase = ""; text = ""
                }.disabled(phrase.isEmpty || text.isEmpty)
            } footer: { Text("Works on its own or in the middle of a sentence. The text is inserted exactly as written.") }
            if !app.lexicon.snippets.isEmpty {
                Section {
                    ForEach(app.lexicon.snippets) { s in
                        row(Text("\(s.phrase)  →  \(s.replacement)")) { app.lexicon.snippets.removeAll { $0.id == s.id } }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Style

struct StylePage: View {
    @ObservedObject var app: AppModel
    var body: some View {
        Form {
            Section("Writing style by app") {
                ForEach(AppCategory.allCases) { c in
                    Picker(c.title, selection: Binding(
                        get: { app.settings.style(for: c) }, set: { app.settings.styles[c] = $0 })
                    ) { ForEach(WritingStyle.allCases) { Text($0.title).tag($0) } }
                }
            }
            Section {
                Toggle("Use Option and a number on selected text", isOn: $app.settings.transformKeys)
                ForEach($app.settings.transforms) { $t in
                    let n = (app.settings.transforms.firstIndex { $0.id == t.id } ?? 0) + 1
                    HStack(alignment: .top) {
                        Text("⌥\(n)").monospaced().foregroundStyle(.secondary)
                        VStack {
                            TextField("Name", text: $t.name)
                            TextField("Instruction", text: $t.prompt, axis: .vertical).lineLimit(1...4)
                        }
                        Button("Remove") { app.settings.transforms.removeAll { $0.id == t.id } }.buttonStyle(.link)
                    }
                }
                Button("Add Transform") { app.settings.transforms.append(Transform(name: "New", prompt: "")) }
                    .disabled(app.settings.transforms.count >= 8)
            } header: { Text("Transforms") } footer: { Text("Uses the language model chosen in Settings. While on, these keys no longer type symbols.") }
            Section("Spoken formatting") {
                Toggle("Turn “new line”, “question mark” and “bullet point” into formatting", isOn: $app.settings.spokenPunctuation)
                Toggle("Turn “number one… number two…” into a list", isOn: $app.settings.smartLists)
                Toggle("Press Return when I end with “press enter”", isOn: $app.settings.pressEnterCommand)
            }
        }
        .formStyle(.grouped)
    }
}

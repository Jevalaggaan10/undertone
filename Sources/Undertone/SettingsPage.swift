import AVFoundation
import SwiftUI
import UndertoneCore

enum AVMicrophone {
    static func request(_ done: @escaping @MainActor (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in Task { @MainActor in done(ok) } }
    }
}

struct SettingsPage: View {
    @ObservedObject var app: AppModel
    @State private var ollama: [String] = []
    @State private var key = ""
    @State private var microphones: [Microphone] = []
    @State private var apps: [NSRunningApplication] = []

    var body: some View {
        Form {
            Section("Dictation") {
                Picker("Key", selection: $app.settings.hotkey) { ForEach(HotkeyChoice.allCases) { Text($0.title).tag($0) } }
                Picker("Microphone", selection: $app.settings.microphoneID) {
                    Text("System default").tag(String?.none)
                    ForEach(microphones) { Text($0.name).tag(Optional($0.id)) }
                }
                Toggle("Use the built-in microphone instead of a Bluetooth headset", isOn: $app.settings.avoidBluetoothMic)
                Toggle("Show words while I speak", isOn: $app.settings.livePreview)
                Toggle("Play sounds", isOn: $app.settings.sounds)
                Toggle("Mute speakers while dictating", isOn: $app.settings.muteWhileDictating)
                Toggle("Open at login", isOn: Binding(get: { app.opensAtLogin }, set: { app.opensAtLogin = $0 }))
            }
            Section {
                Picker("Speech model", selection: $app.settings.model) { ForEach(SpeechModel.allCases) { Text($0.title).tag($0) } }
                Picker("Language", selection: $app.settings.language) {
                    Text("Detect").tag(String?.none)
                    ForEach(SpeechEngine.languages, id: \.code) { Text($0.name).tag(Optional($0.code)) }
                }.disabled(![.ultra, .nano].contains(app.settings.model))
                Toggle("I mix German words into English", isOn: $app.settings.mixesGerman)
                    .disabled(app.settings.model != .nano || app.settings.language != nil)
                Group {
                    Picker("Listen for programming words", selection: $app.settings.codeWords) { ForEach(CodeScope.allCases) { Text($0.title).tag($0) } }
                    Toggle("Listen for names in the code on my screen", isOn: $app.settings.screenNames)
                }.disabled(app.settings.model != .nano || ![nil, "en"].contains(app.settings.language))
                if case .loading(let p) = app.modelState { ProgressView("Loading", value: p) }
                if case .failed(let why) = app.modelState { Text(why).foregroundStyle(.red) }
            } header: { Text("Speech") } footer: {
                Text("Changing the model downloads it once, then it works offline. Names are read when you dictate into a code editor or an AI app, and forgotten right after.")
            }
            Section {
                Picker("Cleanup", selection: $app.settings.cleanup) { ForEach(CleanupLevel.allCases) { Text($0.title).tag($0) } }
                Toggle("Write formulas I say as formulas", isOn: $app.settings.formulas).disabled(app.settings.cleanup == .verbatim)
                if case .loading(let p) = app.cleanupState, app.settings.cleanup == .smart { ProgressView("Downloading cleanup model", value: p) }
                if case .failed(let why) = app.cleanupState, app.settings.cleanup == .smart { Text(why).foregroundStyle(.red) }
            } header: { Text("Cleanup") } footer: {
                Text("The cleanup model may only remove, punctuate or format your words. Anything else it does is thrown away. It works on English; other languages are inserted as heard.")
            }
            Section {
                Picker("Language model", selection: $app.settings.rewriter) { ForEach(RewriterKind.allCases) { Text($0.title).tag($0) } }
                switch app.settings.rewriter {
                case .apple:
                    if let why = Rewriter.appleStatus { Text(why).foregroundStyle(.secondary) }
                case .ollama:
                    if ollama.isEmpty { Text("Ollama is not running, or has no models.").foregroundStyle(.secondary) } else {
                        Picker("Model", selection: $app.settings.ollamaModel) {
                            Text("Choose").tag("")
                            ForEach(ollama, id: \.self) { Text($0).tag($0) }
                        }
                    }
                case .custom:
                    TextField("Address", text: $app.settings.customURL, prompt: Text("https://example.com/v1"))
                    TextField("Model", text: $app.settings.customModel)
                    SecureField("API key", text: $key, prompt: Text("Kept in your keychain")).onSubmit { Keychain.write(key) }
                    Button("Save Key") { Keychain.write(key) }
                    Text("The text you edit is sent to this server. Dictation and audio are not.").foregroundStyle(.secondary)
                }
            } header: { Text("Voice edits and transforms") }
            Section {
                Toggle("Cut off the network once the models are installed", isOn: $app.settings.seal)
                    .disabled(app.settings.rewriter == .custom)
                if app.needsRestart {
                    HStack {
                        Text("This change needs the network. Restart to allow it until everything is downloaded.")
                        Spacer()
                        Button("Restart Undertone") { app.restart() }
                    }
                }
            } header: { Text("Network") } footer: {
                Text(app.settings.rewriter == .custom ? "Not available while voice edits use a custom server." : "macOS itself then refuses every connection Undertone tries. It cannot be undone without a restart.")
            }
            Section("Privacy") {
                Toggle("Keep history", isOn: $app.settings.keepHistory)
                Picker("Keep recordings", selection: $app.settings.audioDays) {
                    Text("Never").tag(0); Text("7 days").tag(7); Text("30 days").tag(30); Text("1 year").tag(365)
                }.disabled(!app.settings.keepHistory)
                Toggle("Read the text around the cursor to match spacing and capitals", isOn: $app.settings.useCursorContext)
                Toggle("Learn words I correct after dictating", isOn: $app.settings.learnWords)
                Toggle("Fix what I just dictated when I say “no, I said…”", isOn: $app.settings.voiceFixes)
                Toggle("Hold text until I click somewhere, if there is nowhere to type", isOn: $app.settings.carryText)
                ForEach(app.settings.blockedApps, id: \.self) { id in
                    HStack {
                        Text("Off in \(name(id))"); Spacer()
                        Button("Remove") { app.settings.blockedApps.removeAll { $0 == id } }.buttonStyle(.link)
                    }
                }
                Menu("Turn off in an app") {
                    ForEach(apps, id: \.processIdentifier) { a in
                        Button(a.localizedName ?? "") {
                            if let id = a.bundleIdentifier, !app.settings.blockedApps.contains(id) { app.settings.blockedApps.append(id) }
                        }
                    }
                }.fixedSize()
                Button("Show Files in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Folders.root]) }
            }
        }
        .formStyle(.grouped)
        .task {
            microphones = Recorder.microphones()
            apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            ollama = await Rewriter.ollamaModels()
        }
    }

    private func name(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }
}

import Foundation

public enum HotkeyChoice: String, Codable, CaseIterable, Sendable, Identifiable {
    case fn, rightOption, rightCommand, rightControl
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fn: return "Fn / Globe"
        case .rightOption: return "Right Option"
        case .rightCommand: return "Right Command"
        case .rightControl: return "Right Control"
        }
    }
    public var short: String {
        switch self {
        case .fn: return "fn"
        case .rightOption: return "right ⌥"
        case .rightCommand: return "right ⌘"
        case .rightControl: return "right ⌃"
        }
    }
}

public enum CleanupLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case verbatim, rules, smart
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .verbatim: return "Verbatim"
        case .rules: return "Fast: rules only"
        case .smart: return "Smart: rules and the built-in cleanup model"
        }
    }
}

/// Where to listen for programming words.
public enum CodeScope: String, Codable, CaseIterable, Sendable, Identifiable {
    case off, coding, everywhere
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: return "Never"
        case .coding: return "In code editors and AI apps"
        case .everywhere: return "Everywhere"
        }
    }
}

public enum RewriterKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case apple, ollama, custom
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .apple: return "Apple Intelligence (on device)"
        case .ollama: return "Ollama (on this Mac)"
        case .custom: return "Custom server (OpenAI-compatible)"
        }
    }
}

public enum AppCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case ai, messages, email, code, other
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .ai: return "AI assistants"
        case .messages: return "Messages"
        case .email: return "Email"
        case .code: return "Code editors and terminals"
        case .other: return "Everything else"
        }
    }

    public static func of(bundleID: String?) -> AppCategory {
        guard let id = bundleID?.lowercased() else { return .other }
        func has(_ parts: [String]) -> Bool { parts.contains { id.contains($0) } }
        // Cursor's identifier does not contain its name.
        if has(["claude", "openai", "chatgpt", "t3tools", "perplexity", "cursor", "todesktop.230313mzl4w4u92", "windsurf", "opencode"]) { return .ai }
        if has(["whatsapp", "slack", "discord", "mobilesms", "telegram", "signal", "teams"]) { return .messages }
        if has(["mail", "outlook", "superhuman", "spark"]) { return .email }
        if has(["vscode", "xcode", "jetbrains", "terminal", "iterm", "ghostty", "warp", "zed", "sublime"]) { return .code }
        return .other
    }
}

/// A saved instruction for selected text, run with Option and its number.
public struct Transform: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var name: String
    public var prompt: String
    public init(name: String, prompt: String) { self.name = name; self.prompt = prompt }

    public static let defaults = [
        Transform(name: "Polish", prompt: "Make this clear and concise. Fix grammar, cut repetition, keep my tone and every fact."),
        Transform(name: "AI prompt", prompt: "Rewrite this as a clear instruction for an AI assistant: the goal first, then context, then requirements as a list. Add nothing I did not say."),
    ]
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var hotkey: HotkeyChoice = .fn
    public var model: SpeechModel = .nano
    public var language: String? = nil
    /// Listen for German words inside English sentences. On by default when the Mac is also set to German.
    public var mixesGerman = Locale.preferredLanguages.contains { $0.hasPrefix("de") }
    public var codeWords: CodeScope = .coding
    /// Listen for names in the code that is on screen while dictating into a code editor or an AI app.
    public var screenNames = true
    public var cleanup: CleanupLevel = .smart
    public var rewriter: RewriterKind = .apple
    public var ollamaModel = ""
    public var customURL = ""
    public var customModel = ""
    /// Smart cleanup gives up and uses the rules result after this long.
    public var smartBudget = 1.5
    public var spokenPunctuation = true
    public var smartLists = true
    /// Write spoken formulas as formulas.
    public var formulas = true
    public var styles: [AppCategory: WritingStyle] = [:]
    public var livePreview = true
    public var sounds = true
    public var muteWhileDictating = false
    public var avoidBluetoothMic = true
    public var microphoneID: String? = nil
    public var learnWords = true
    public var voiceFixes = true
    public var carryText = true
    /// Refuse all network access once the models are installed.
    public var seal = true
    public var transformKeys = false
    public var transforms = Transform.defaults
    public var useCursorContext = true
    public var pressEnterCommand = false
    public var keepHistory = true
    /// 0 keeps no audio at all.
    public var audioDays = 7
    public var blockedApps: [String] = []
    public var onboarded = false
    /// Raised when a default improves enough that existing users should get it too.
    public var version = 2

    public init() {}

    public func style(for category: AppCategory) -> WritingStyle {
        styles[category] ?? .automatic
    }

    // Missing keys fall back to defaults, so new versions can read old files.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func get<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback
        }
        hotkey = get(.hotkey, d.hotkey)
        model = get(.model, d.model)
        language = (try? c.decodeIfPresent(String.self, forKey: .language)) ?? nil
        mixesGerman = get(.mixesGerman, d.mixesGerman)
        codeWords = get(.codeWords, d.codeWords)
        screenNames = get(.screenNames, d.screenNames)
        cleanup = get(.cleanup, d.cleanup)
        rewriter = get(.rewriter, d.rewriter)
        ollamaModel = get(.ollamaModel, d.ollamaModel)
        customURL = get(.customURL, d.customURL)
        customModel = get(.customModel, d.customModel)
        smartBudget = get(.smartBudget, d.smartBudget)
        spokenPunctuation = get(.spokenPunctuation, d.spokenPunctuation)
        smartLists = get(.smartLists, d.smartLists)
        formulas = get(.formulas, d.formulas)
        styles = get(.styles, d.styles)
        livePreview = get(.livePreview, d.livePreview)
        sounds = get(.sounds, d.sounds)
        muteWhileDictating = get(.muteWhileDictating, d.muteWhileDictating)
        avoidBluetoothMic = get(.avoidBluetoothMic, d.avoidBluetoothMic)
        microphoneID = (try? c.decodeIfPresent(String.self, forKey: .microphoneID)) ?? nil
        learnWords = get(.learnWords, d.learnWords)
        voiceFixes = get(.voiceFixes, d.voiceFixes)
        carryText = get(.carryText, d.carryText)
        seal = get(.seal, d.seal)
        transformKeys = get(.transformKeys, d.transformKeys)
        transforms = get(.transforms, d.transforms)
        useCursorContext = get(.useCursorContext, d.useCursorContext)
        pressEnterCommand = get(.pressEnterCommand, d.pressEnterCommand)
        keepHistory = get(.keepHistory, d.keepHistory)
        audioDays = get(.audioDays, d.audioDays)
        blockedApps = get(.blockedApps, d.blockedApps)
        onboarded = get(.onboarded, d.onboarded)
        if get(.version, 1) < 2 { model = d.model }
    }
}

/// Two words that were confused once.
public struct Mixup: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var phrase: String
    public var replacement: String
    /// How far the recording leaned towards the wrong word when the right one was said, in log units. It is the
    /// line for this word in this voice: "ether" said on purpose leans much further. See `SpeechEngine.leaning`.
    public var sound: Double?
    public init(phrase: String, replacement: String, sound: Double? = nil) {
        self.phrase = phrase; self.replacement = replacement; self.sound = sound
    }
}

public struct Lexicon: Codable, Equatable, Sendable {
    /// Words the speech model should prefer.
    public var words: [String] = []
    public var replacements: [Replacement] = []
    public var snippets: [Replacement] = []
    /// Words heard wrongly before, with what was meant. Unlike a replacement, one is only used where the
    /// meant word suits the sentence, because the heard one is a word too.
    public var mixups: [Mixup] = []
    public init() {}

    // Files from before a list existed do not have it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        words = try c.decodeIfPresent([String].self, forKey: .words) ?? []
        replacements = try c.decodeIfPresent([Replacement].self, forKey: .replacements) ?? []
        snippets = try c.decodeIfPresent([Replacement].self, forKey: .snippets) ?? []
        mixups = try c.decodeIfPresent([Mixup].self, forKey: .mixups) ?? []
    }

    /// Takes in a correction. Returns whether there was something new in it.
    ///
    /// An unusual word joins the dictionary. A mistake is only replaced outright from then on when what was heard
    /// is not a word at all, like "Quen". "Ether" for "iter" is remembered as a mix-up.
    public mutating func learn(heard: String?, meant: String, sound: Double? = nil, isEnglish: (String) -> Bool) -> Bool {
        func ordinary(_ s: String) -> Bool { s.split(separator: " ").allSatisfy { isEnglish($0.lowercased()) } }
        let before = self
        let unusual = meant.dropFirst().contains(where: \.isUppercase) || !ordinary(meant) || CodeWords.contains(meant)
        if unusual { add(word: meant) }
        guard let heard, heard.lowercased() != meant.lowercased() else { return self != before }
        // Taking a correction back forgets it.
        if mixups.contains(where: { $0.phrase.lowercased() == meant.lowercased() && $0.replacement.lowercased() == heard.lowercased() }) {
            mixups.removeAll { $0.phrase.lowercased() == meant.lowercased() }
            return false
        }
        if !ordinary(heard) {
            if unusual, !replacements.contains(where: { $0.phrase.lowercased() == heard.lowercased() }) {
                replacements.append(Replacement(phrase: heard, replacement: meant))
            }
        } else if unusual || WordLearner.soundsLikeAMistake(heard, meant) {
            // Corrected again, although the word was known: the line was too strict.
            let known = mixups.filter { $0.phrase.lowercased() == heard.lowercased() && $0.replacement == meant }.compactMap(\.sound)
            mixups.removeAll { $0.phrase.lowercased() == heard.lowercased() }
            mixups.append(Mixup(phrase: heard, replacement: meant, sound: (known + [sound].compactMap { $0 }).max()))
            if mixups.count > 200 { mixups.removeFirst() }
        }
        return self != before
    }

    /// Undoes `learn`. What `old` had for the same words comes back.
    public mutating func takeBack(heard: String?, meant: String, to old: Lexicon) {
        func same(_ a: String, _ b: String?) -> Bool { a.lowercased() == b?.lowercased() }
        if !old.words.contains(where: { same($0, meant) }) { words.removeAll { same($0, meant) } }
        mixups.removeAll { same($0.phrase, heard) && same($0.replacement, meant) }
        mixups += old.mixups.filter { o in same(o.phrase, heard) && !mixups.contains { same($0.phrase, heard) } }
        if !old.replacements.contains(where: { same($0.phrase, heard) }) { replacements.removeAll { same($0.phrase, heard) && same($0.replacement, meant) } }
    }

    @discardableResult
    public mutating func add(word: String) -> Bool {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !words.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) else { return false }
        words.append(w)
        return true
    }

    /// Dictionary words also fix casing, so "github" always comes out as "GitHub".
    public var allReplacements: [Replacement] {
        replacements + words.filter { $0 != $0.lowercased() }.map { Replacement(phrase: $0, replacement: $0) }
    }
}

public enum Folders {
    public static let root: URL = {
        let base = ProcessInfo.processInfo.environment["UNDERTONE_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Undertone")
        try? FileManager.default.createDirectory(
            at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return base
    }()
    public static let models: URL = {
        // Shared by every copy of the app, whatever UNDERTONE_HOME says.
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Undertone/models")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    public static var audio: URL {
        let u = root.appendingPathComponent("audio")
        try? FileManager.default.createDirectory(
            at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return u
    }
}

public enum JSONFile {
    public static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        let url = Folders.root.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            // Keep an unreadable file instead of overwriting it with defaults.
            try? FileManager.default.moveItem(
                at: url, to: url.appendingPathExtension("bad-\(Int(Date().timeIntervalSince1970))"))
            return nil
        }
    }
    public static func save<T: Encodable>(_ value: T, _ name: String) {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? e.encode(value) else { return }
        let url = Folders.root.appendingPathComponent(name)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

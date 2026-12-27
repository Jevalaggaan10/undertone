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
        if has(["claude", "openai", "chatgpt", "t3tools", "perplexity", "cursor"]) { return .ai }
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
    public var cleanup: CleanupLevel = .smart
    public var rewriter: RewriterKind = .apple
    public var ollamaModel = ""
    public var customURL = ""
    public var customModel = ""
    /// Smart cleanup gives up and uses the rules result after this long.
    public var smartBudget = 1.5
    public var spokenPunctuation = true
    public var smartLists = true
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
        cleanup = get(.cleanup, d.cleanup)
        rewriter = get(.rewriter, d.rewriter)
        ollamaModel = get(.ollamaModel, d.ollamaModel)
        customURL = get(.customURL, d.customURL)
        customModel = get(.customModel, d.customModel)
        smartBudget = get(.smartBudget, d.smartBudget)
        spokenPunctuation = get(.spokenPunctuation, d.spokenPunctuation)
        smartLists = get(.smartLists, d.smartLists)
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

public struct Lexicon: Codable, Equatable, Sendable {
    /// Words the speech model should prefer.
    public var words: [String] = []
    public var replacements: [Replacement] = []
    public var snippets: [Replacement] = []
    public init() {}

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

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

public enum RewriteError: LocalizedError {
    case unavailable(String)
    public var errorDescription: String? {
        if case .unavailable(let why) = self { return why }
        return nil
    }
}

/// Changes selected text on request, with a general language model of the user's choice.
public struct Rewriter: Sendable {
    public var kind: RewriterKind
    public var ollamaModel: String
    public var customURL: String
    public var customModel: String
    public var apiKey: String?

    public init(settings: AppSettings, apiKey: String? = nil) {
        kind = settings.rewriter
        ollamaModel = settings.ollamaModel
        customURL = settings.customURL
        customModel = settings.customModel
        self.apiKey = apiKey
    }

    /// Applies a spoken instruction to selected text, or writes from scratch if nothing is selected.
    public func edit(selection: String, instruction: String) async throws -> String {
        let system = """
            You edit text. Apply the instruction to the text and return only the finished text: no preamble, no \
            quotes, no explanation. Change only what the instruction asks for. If there is no text, write what \
            the instruction asks for.
            """
        let user = selection.isEmpty
            ? "Instruction: \(instruction)" : "Instruction: \(instruction)\n\nText:\n\(selection)"
        let out = try await withTimeout(45) { try await complete(system: system, messages: [("user", user)]) }
        let t = Self.stripWrapping(out)
        guard !t.isEmpty else { throw RewriteError.unavailable("The language model returned nothing.") }
        return t
    }

    static func stripWrapping(_ s: String) -> String {
        var t = s.replacing(#"(?s)<think>.*?</think>"#, "").trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["Transcript:", "Tidied:", "Text:"] where t.hasPrefix(p) {
            t = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if t.count > 2, t.first == "\"", t.last == "\"", !t.dropFirst().dropLast().contains("\"") {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }

    // MARK: Backends

    private func complete(system: String, messages: [(String, String)]) async throws -> String {
        switch kind {
        case .apple:
            return try await Self.appleRespond(system: system, prompt: messages.last?.1 ?? "")
        case .ollama:
            guard !ollamaModel.isEmpty else { throw RewriteError.unavailable("Pick an Ollama model in Settings.") }
            return try await chat(
                URL(string: "http://127.0.0.1:11434/v1/chat/completions")!, model: ollamaModel, key: nil,
                system: system, messages: messages)
        case .custom:
            guard let base = URL(string: customURL), let host = base.host, !customModel.isEmpty else {
                throw RewriteError.unavailable("Add a server address and model in Settings.")
            }
            // Dictated text and the key only travel in the clear to this Mac.
            guard base.scheme == "https" || ["localhost", "127.0.0.1", "::1"].contains(host) else {
                throw RewriteError.unavailable("Custom servers need an https address.")
            }
            return try await chat(
                base.appendingPathComponent("chat/completions"), model: customModel, key: apiKey,
                system: system, messages: messages)
        }
    }

    private func chat(_ url: URL, model: String, key: String?, system: String, messages: [(String, String)]) async throws
        -> String
    {
        struct Reply: Decodable {
            struct Choice: Decodable { struct Message: Decodable { let content: String? }; let message: Message }
            let choices: [Choice]
        }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key, !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let all = [["role": "system", "content": system]] + messages.map { ["role": $0.0, "content": $0.1] }
        var body: [String: Any] = ["model": model, "messages": all, "temperature": 0, "stream": false]
        if kind == .ollama { body["reasoning_effort"] = "none"; body["keep_alive"] = "30m" }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw RewriteError.unavailable("The language model server answered with error \(code).") }
        return try JSONDecoder().decode(Reply.self, from: data).choices.first?.message.content ?? ""
    }

    public static func ollamaModels() async -> [String] {
        struct Tags: Decodable { struct M: Decodable { let name: String }; let models: [M] }
        var r = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/tags")!)
        r.timeoutInterval = 2
        guard let (data, _) = try? await URLSession.shared.data(for: r) else { return [] }
        return ((try? JSONDecoder().decode(Tags.self, from: data))?.models.map(\.name) ?? []).filter { !$0.contains("embed") }
    }

    public static var appleStatus: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in System Settings."
            case .unavailable(.modelNotReady): return "Apple Intelligence is still downloading."
            case .unavailable: return "This Mac does not support Apple Intelligence."
            }
        }
        #endif
        return "Needs macOS 26 or later."
    }

    /// Loads the on-device model early, so the first rewrite is not slow.
    public func warmUp() {
        #if canImport(FoundationModels)
        if #available(macOS 26, *), kind == .apple, Self.appleStatus == nil {
            LanguageModelSession(model: Self.appleModel).prewarm()
        }
        #endif
    }

    private static func appleRespond(system: String, prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            if let why = appleStatus { throw RewriteError.unavailable(why) }
            let s = LanguageModelSession(model: appleModel, instructions: system)
            return try await s.respond(to: prompt, options: GenerationOptions(sampling: .greedy)).content
        }
        #endif
        throw RewriteError.unavailable("Needs macOS 26 or later.")
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    private static var appleModel: SystemLanguageModel {
        SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    }
    #endif
}

/// Races work against a clock. Returns as soon as time is up even if the work ignores cancellation,
/// which a task group would not do.
func withTimeout<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let once = Once<T>()
    return try await withCheckedThrowingContinuation { c in
        once.set(c)
        let job = Task {
            do { once.resume(.success(try await work())) } catch { once.resume(.failure(error)) }
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            once.resume(.failure(RewriteError.unavailable("The language model took too long.")))
            job.cancel()
        }
    }
}

private final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    func set(_ c: CheckedContinuation<T, Error>) { lock.withLock { continuation = c } }
    func resume(_ r: Result<T, Error>) {
        let c = lock.withLock { () -> CheckedContinuation<T, Error>? in
            defer { continuation = nil }
            return continuation
        }
        c?.resume(with: r)
    }
}

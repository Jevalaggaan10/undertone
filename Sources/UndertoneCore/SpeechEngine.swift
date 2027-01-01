import AVFoundation
import FluidAudio
import Foundation

/// Speech models Undertone can run. All of them run locally on the Neural Engine.
public enum SpeechModel: String, CaseIterable, Codable, Sendable, Identifiable {
    case ultra
    case nano
    case clean
    case english

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ultra: return "Parakeet Ultra (25 languages)"
        case .nano: return "Cohere Transcribe 2.0 Nano (14 languages)"
        case .clean: return "Bark 3 Clean (English, drops fillers)"
        case .english: return "Parakeet v2 (English)"
        }
    }

    var version: AsrModelVersion? {
        switch self {
        case .ultra: return .ultra
        case .nano: return nil
        case .clean: return .bark3Clean
        case .english: return .v2
        }
    }

    /// Only the v3 family can bias decoding towards dictionary words.
    public var supportsVocabulary: Bool { self == .ultra || self == .clean }
}

public struct Transcript: Sendable {
    public let text: String
    public let confidence: Float
    public let seconds: Double
}

public enum SpeechError: LocalizedError {
    case notLoaded
    public var errorDescription: String? { "The speech model is not loaded yet." }
}

/// Decoded audio shared between the previews and the final pass of one recording.
public final class PreviewSession: Sendable {
    let context = BatchWindowReuseContext(maximumEntries: 32)
    let cohere = CohereWindowReuseContext(maximumEntries: 32)
    /// Only touched on the engine's own actor.
    nonisolated(unsafe) var checked: MixedSpeech.Checked?
    nonisolated(unsafe) var checkedTerms: MixedSpeech.Checked?
    public init() {}
}

/// Owns the speech model. An actor, so preview and final passes never overlap.
public actor SpeechEngine {
    private var manager: AsrManager?
    private var cohere: (pipeline: CoherePipeline, models: CoherePipeline.LoadedModels)?
    public private(set) var model: SpeechModel?
    private var vocabulary: [String] = []
    private var mixed: MixedSpeech?
    private var german = false
    private var isRealWord: (@MainActor @Sendable (String) -> Bool)?
    private var pieces: [String: Int] = [:]
    /// The same models with word times, loaded when a formula needs them.
    private var timed: CoherePipeline.LoadedModels?
    private var terms: (hints: Hints, speech: CodeSpeech)?
    /// Answers of `isRealWord`, which is slow.
    private var real: [String: Bool] = [:]

    public init() {}

    public var isReady: Bool { manager != nil || cohere != nil }

    public func load(_ model: SpeechModel, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        if self.model == model, isReady { return }
        if let version = model.version {
            let models = try await AsrModels.downloadAndLoad(version: version) { progress?($0.fractionCompleted) }
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            self.manager = manager
            cohere = nil
        } else {
            let folder = Self.nanoFolder
            if !Self.isInstalled(model) {
                try await ModelHub.download(.cohereTranscribe2NanoCoreml, to: Self.modelsRoot) {
                    progress?($0.fractionCompleted)
                }
                FileManager.default.createFile(atPath: folder.appendingPathComponent(Self.nanoMarker).path, contents: nil)
            }
            cohere = (CoherePipeline(), try await CoherePipeline.loadModels(
                encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano, wordTimestamps: false))
            manager = nil
            pieces = MixedSpeech.ids(cohere!.models.vocabulary)
            terms = nil
        }
        self.model = model
        timed = nil
        await applyVocabulary()
        // The first prediction after a load is slow; spend it on silence.
        _ = try? await transcribe([Float](repeating: 0, count: 16_000 * 2))
    }

    public func setVocabulary(_ words: [String]) async {
        vocabulary = words
        await applyVocabulary()
    }

    /// Listen for German words inside English speech. `isRealWord` says whether a word is English.
    public func setGerman(_ on: Bool, isRealWord: (@MainActor @Sendable (String) -> Bool)?) async {
        german = on
        self.isRealWord = isRealWord
        await applyVocabulary()
    }

    private func applyVocabulary() async {
        mixed = german ? cohere.map { MixedSpeech(vocabulary: $0.models.vocabulary, words: GermanWords.all + vocabulary.filter { $0.count >= 4 }, names: Set(vocabulary), ids: pieces) } : nil
        await manager?.setCustomVocabulary(vocabulary.map { CustomVocabularyTerm(text: $0) })
    }

    /// Pass the same `session` for every preview and the final pass of one recording: audio already
    /// decoded for a preview is not decoded again, so long dictations finish as fast as short ones.
    /// `hints` are words to expect. Only the Cohere model can look for them.
    public func transcribe(_ samples: [Float], language: String? = nil, session: PreviewSession? = nil, hints: Hints = Hints()) async throws
        -> Transcript
    {
        let start = Date()
        // One window of the model holds 35 seconds. Longer recordings only get here in one piece when someone
        // never pauses, and then go without the check for German words and programming terms.
        let german = language == nil ? mixed : nil, isEnglish = language == nil || language == "en"
        // The check for German words looks for the dictionary as well.
        let wanted = isEnglish && (german == nil || hints.isCode || !hints.mixups.isEmpty) ? hints : Hints()
        if let cohere, isRealWord != nil, german != nil || !wanted.isEmpty, samples.count < 35 * 16_000, samples.count > 8_000,
            let text = try await transcribeMixed(samples, cohere.models, german, wanted, language, session)
        {
            return Transcript(text: text, confidence: 1, seconds: Date().timeIntervalSince(start))
        }
        if let cohere {
            let r = try await cohere.pipeline.transcribeLong(
                audio: samples, models: cohere.models,
                language: language.flatMap { CohereAsrConfig.Language(rawValue: $0) }, transcriptMode: .verbatim,
                reuse: session?.cohere)
            return Transcript(text: r.text, confidence: 1, seconds: Date().timeIntervalSince(start))
        }
        guard let manager else { throw SpeechError.notLoaded }
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(
            samples, decoderState: &state, language: language.flatMap { Language(rawValue: $0) },
            reuse: session?.context)
        return Transcript(
            text: result.text, confidence: result.confidence, seconds: Date().timeIntervalSince(start))
    }

    /// Nil when the normal path should do it: no words, or a recording too dense for one window.
    private func transcribeMixed(
        _ samples: [Float], _ models: CoherePipeline.LoadedModels, _ mixed: MixedSpeech?, _ hints: Hints, _ language: String?,
        _ session: PreviewSession?
    ) async throws -> String? {
        let decoder = try ScoredDecoder(models: models, audio: samples), limit = models.cacheLength
        let tokens = try MixedSpeech.greedy(
            decoder, prompt: models.model.promptSequence(language: language.flatMap { CohereAsrConfig.Language(rawValue: $0) }), limit: limit)
        guard !tokens.isEmpty, tokens.count + 10 < limit else { return nil }
        let plain = MixedSpeech.text(tokens, models.vocabulary)
        guard TextPipeline.isEnglish(plain, setting: language) else { return plain }
        let real = await realWords(plain.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init))
        var swaps: [MixedSpeech.Swap] = []
        if let mixed {
            let found = try mixed.swaps(
                in: tokens, decoder: decoder, prompt: models.model.promptSequence(language: .german), limit: limit,
                isReal: { real.contains($0) }, after: session?.checked)
            session?.checked = .init(tokens: tokens, swaps: found)
            swaps = MixedSpeech.choose(found, of: plain.split(separator: " ").count, names: Set(vocabulary), isRealWord: { real.contains($0) })
        }
        if !hints.isEmpty {
            let taken = Set(swaps.flatMap { $0.first...$0.last })
            swaps += try await termSwaps(tokens, decoder, models, hints, real, session).filter { taken.isDisjoint(with: $0.first...$0.last) }
        }
        return swaps.isEmpty ? plain : MixedSpeech.apply(swaps, to: tokens, models.vocabulary)
    }

    /// Terms from `hints` that were heard as something else.
    private func termSwaps(
        _ tokens: [Int], _ decoder: ScoredDecoder, _ models: CoherePipeline.LoadedModels, _ hints: Hints, _ real: Set<String>, _ session: PreviewSession?
    ) async throws -> [MixedSpeech.Swap] {
        let speech: CodeSpeech
        if let terms, terms.hints == hints { speech = terms.speech } else {
            let known = await realWords(hints.terms.map(\.text) + hints.names + hints.mixups.map(\.replacement))
            speech = CodeSpeech(hints: hints, vocabulary: models.vocabulary, ids: pieces, isReal: { known.contains($0) })
            terms = (hints, speech)
        }
        let words = MixedSpeech.words(tokens, models.vocabulary), isReal = { (w: String) in real.contains(w) }
        let direct = speech.matches(in: words, isReal: isReal)
        let found = try speech.mixed.swaps(
            in: tokens, decoder: decoder, prompt: models.model.promptSequence(language: .english), limit: models.cacheLength,
            isReal: isReal, after: session?.checkedTerms)
        session?.checkedTerms = .init(tokens: tokens, swaps: found)
        var all = direct.found + speech.soundalikes(found, of: words.count, settled: direct.settled, isReal: isReal).sorted { $0.swap.cost < $1.swap.cost }.prefix(8)
        guard hints.canJudge, !all.isEmpty else { return CodeSpeech.choose(all, judged: false) }
        for (i, c) in all.enumerated() {
            guard let line = c.line else { continue }
            all[i].toll += CodeSpeech.soundToll(leaning: try leaning(tokens, decoder, models, from: c.swap.first, to: c.swap.last, heard: c.swap.heard, meant: c.swap.word), line: line)
        }
        let versions = all.map { CodeSpeech.versions($0, among: Array(all), in: words) }
        let texts = Array(Set(versions.flatMap { [$0.old, $0.new] }))
        guard let odds = await LocalModel.shared.likelihoods(texts, after: CodeSpeech.lead(Array(all), hints: hints)) else {
            return CodeSpeech.choose(all, judged: false)
        }
        let table = Dictionary(uniqueKeysWithValues: zip(texts, odds))
        for (i, v) in versions.enumerated() { all[i].gain = (table[v.new]! - table[v.old]!) / Double(v.count) }
        return CodeSpeech.choose(all, judged: true)
    }

    /// How far a recording leans towards `heard` over `meant`, where one of them was written. Nil if neither was, or
    /// with a model that cannot tell.
    public func leaning(_ samples: [Float], heard: String, meant: String) async throws -> Double? {
        guard let models = cohere?.models, samples.count < 35 * 16_000, samples.count > 8_000 else { return nil }
        let decoder = try ScoredDecoder(models: models, audio: samples)
        let tokens = try MixedSpeech.greedy(decoder, prompt: models.model.promptSequence(language: nil), limit: models.cacheLength)
        let words = MixedSpeech.words(tokens, models.vocabulary).map(CodeSpeech.letters)
        for wanted in [heard, meant].map(CodeSpeech.letters) {
            for n in 1...5 where n <= words.count && tokens.count + 24 < models.cacheLength {
                for i in 0...(words.count - n) where words[i..<(i + n)].joined() == wanted {
                    return try leaning(tokens, decoder, models, from: i, to: i + n - 1, heard: heard, meant: meant)
                }
            }
        }
        return nil
    }

    /// Reads the sentence to the decoder twice, with `heard` and with `meant` in place of the words `from` to `to`.
    private func leaning(_ tokens: [Int], _ d: ScoredDecoder, _ models: CoherePipeline.LoadedModels, from: Int, to: Int, heard: String, meant: String) throws -> Double {
        let prompt = try models.model.promptSequence(language: .english), end = CohereAsrConfig.SpecialTokens.eosToken
        var starts = tokens.indices.filter { models.vocabulary[tokens[$0]]?.hasPrefix("▁") == true }
        if starts.first != 0 { starts.insert(0, at: 0) }
        guard to < starts.count else { return 0 }
        let first = starts[from], next = to + 1 < starts.count ? starts[to + 1] : tokens.count
        let marks = tokens[first..<next].reversed().prefix { t in models.vocabulary[t].map { p in !p.contains { $0.isLetter || $0.isNumber } } ?? false }.reversed()
        // A few words after it are enough to notice what no longer fits.
        let after = marks + tokens[next..<min(tokens.count, next + 8)] + (next + 8 >= tokens.count ? [end] : [])
        func spelled(_ s: String) -> [Int] { MixedSpeech.pieces("▁" + s.replacingOccurrences(of: " ", with: "▁"), pieces) + after }
        let old = spelled(heard), new = spelled(meant)
        let before = prompt + tokens[..<first]
        guard before.count + max(old.count, new.count) < models.cacheLength else { return 0 }
        var odds: [Float] = []
        for (i, t) in before.enumerated() { odds = try d.step(t, at: i) }
        func fit(_ rest: [Int]) throws -> Double {
            var lp = odds, sum = 0.0
            for (i, t) in rest.enumerated() {
                sum += Double(lp[t])
                if i + 1 < rest.count { lp = try d.step(t, at: before.count + i) }
            }
            return sum
        }
        let fitOfOld = try fit(old)
        return fitOfOld - (try fit(new))
    }

    private func realWords(_ words: [String]) async -> Set<String> {
        guard let isRealWord else { return [] }
        let new = Set(words).filter { real[$0] == nil }
        if !new.isEmpty {
            if real.count > 20_000 { real = [:] }
            for (w, r) in await MainActor.run(body: { new.map { ($0, isRealWord($0)) } }) { real[w] = r }
        }
        return Set(words.filter { real[$0] == true })
    }

    private static let nanoMarker = ".complete-with-word-times"
    private static var modelsRoot: URL { AsrModels.defaultCacheDirectory().deletingLastPathComponent() }
    private static var nanoFolder: URL {
        modelsRoot.appendingPathComponent(Repo.cohereTranscribe2NanoCoreml.folderName)
    }

    /// Whether a model can be loaded without going online.
    public static func isInstalled(_ model: SpeechModel) -> Bool {
        guard let version = model.version else {
            return FileManager.default.fileExists(atPath: nanoFolder.appendingPathComponent(nanoMarker).path)
        }
        return AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }

    /// Every word with the moment it was spoken. Slower than `transcribe`, so only used on request.
    public func words(_ samples: [Float], language: String? = nil) async throws -> [SpokenWord] {
        if cohere != nil {
            let folder = Self.nanoFolder
            let models = try await CoherePipeline.loadModels(
                encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano, wordTimestamps: true)
            let r = try await CoherePipeline().transcribeLong(
                audio: samples, models: models, language: language.flatMap { CohereAsrConfig.Language(rawValue: $0) })
            return (r.wordTimings ?? []).map { SpokenWord(text: $0.word, start: $0.startTime, end: $0.endTime) }
        }
        guard let manager else { throw SpeechError.notLoaded }
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let r = try await manager.transcribe(samples, decoderState: &state)
        return buildWordTimings(from: r.tokenTimings ?? []).map { SpokenWord(text: $0.word, start: $0.startTime, end: $0.endTime) }
    }

    /// Gets the models for `gaps` ready. The first time after an update macOS takes half a minute for this, so nothing waits for it.
    public func prepareGaps() async {
        guard cohere != nil, timed == nil else { return }
        let folder = Self.nanoFolder
        let loaded = await Task.detached(priority: .utility) {
            try? await CoherePipeline.loadModels(encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano, wordTimestamps: true)
        }.value
        guard cohere != nil else { return }
        timed = loaded
        _ = await gaps([Float](repeating: 0, count: 32_000), text: "")
    }

    /// The silence before each word of `text`, which was heard in `samples`. Nil with a model that has no word times.
    public func gaps(_ samples: [Float], text: String, language: String? = nil) async -> [Double]? {
        guard cohere != nil, let timed, let r = try? await CoherePipeline().transcribeLong(
            audio: samples, models: timed, language: language.flatMap { CohereAsrConfig.Language(rawValue: $0) }, transcriptMode: .verbatim),
            let times = r.wordTimings, !times.isEmpty
        else { return nil }
        return Self.gaps(of: text, times: times.map { ($0.word, $0.startTime, $0.endTime) })
    }

    /// `text` can differ a little from what was timed, because words from the dictionary have been put in.
    static func gaps(of text: String, times: [(word: String, start: Double, end: Double)]) -> [Double] {
        var out: [Double] = [], at = 0
        for (said, timed) in WordLearner.align(text.split(whereSeparator: \.isWhitespace).map(String.init), times.map(\.word)) {
            if said != nil { out.append(timed == nil || at == 0 ? 0 : max(0, times[at].start - times[at - 1].end)) }
            if timed != nil { at += 1 }
        }
        return out
    }

    public static var languages: [(code: String, name: String)] {
        Language.allCases.map { l in
            (l.rawValue, Locale.current.localizedString(forLanguageCode: l.rawValue) ?? l.rawValue)
        }.sorted { $0.name < $1.name }
    }

    public static func loadAudio(_ url: URL) throws -> [Float] {
        try AudioConverter().resampleAudioFile(url)
    }
}

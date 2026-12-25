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
    public init() {}
}

/// Owns the speech model. An actor, so preview and final passes never overlap.
public actor SpeechEngine {
    private var manager: AsrManager?
    private var cohere: (pipeline: CoherePipeline, models: CoherePipeline.LoadedModels)?
    public private(set) var model: SpeechModel?
    private var vocabulary: [String] = []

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
            let root = AsrModels.defaultCacheDirectory().deletingLastPathComponent()
            let repo = Repo.cohereTranscribe2NanoCoreml
            let folder = root.appendingPathComponent(repo.folderName)
            let variant = "base"
            if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(".complete").path) {
                try await ModelHub.download(repo, to: root, variant: variant) { progress?($0.fractionCompleted) }
                FileManager.default.createFile(atPath: folder.appendingPathComponent(".complete").path, contents: nil)
            }
            cohere = (CoherePipeline(), try await CoherePipeline.loadModels(
                encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano, wordTimestamps: false))
            manager = nil
        }
        self.model = model
        await applyVocabulary()
        // The first prediction after a load is slow; spend it on silence.
        _ = try? await transcribe([Float](repeating: 0, count: 16_000 * 2))
    }

    public func setVocabulary(_ words: [String]) async {
        vocabulary = words
        await applyVocabulary()
    }

    private func applyVocabulary() async {
        await manager?.setCustomVocabulary(vocabulary.map { CustomVocabularyTerm(text: $0) })
    }

    /// Pass the same `session` for every preview and the final pass of one recording: audio already
    /// decoded for a preview is not decoded again, so long dictations finish as fast as short ones.
    public func transcribe(_ samples: [Float], language: String? = nil, session: PreviewSession? = nil) async throws
        -> Transcript
    {
        let start = Date()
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

    public static var languages: [(code: String, name: String)] {
        Language.allCases.map { l in
            (l.rawValue, Locale.current.localizedString(forLanguageCode: l.rawValue) ?? l.rawValue)
        }.sorted { $0.name < $1.name }
    }

    public static func loadAudio(_ url: URL) throws -> [Float] {
        try AudioConverter().resampleAudioFile(url)
    }
}

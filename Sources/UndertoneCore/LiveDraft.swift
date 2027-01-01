import Foundation

/// Finishes the text during natural pauses, so it is usually ready before the key is released.
///
/// People stop talking a moment before letting go. Each pause triggers a full pass; if nothing more is
/// said, that pass is the final answer.
public actor LiveDraft {
    public struct Output: Sendable, Equatable {
        public var raw: String
        public var result: Finisher.Result
    }

    private let engine: SpeechEngine
    private var finisher: Finisher
    private let category: AppCategory
    private let language: String?
    /// Collected while the first words are spoken.
    public struct Preparation: Sendable {
        public var hints: Hints
        /// Includes what was learned from the text before.
        public var lexicon: Lexicon
        public var mathStyle: MathStyle
        public init(hints: Hints, lexicon: Lexicon, mathStyle: MathStyle = .pretty) { self.hints = hints; self.lexicon = lexicon; self.mathStyle = mathStyle }
    }
    private let preparation: Task<Preparation, Never>?
    private let session = PreviewSession()
    /// Text and position that later audio can no longer change.
    private var settled = (text: "", sample: 0, gaps: [Double]())
    private var previous: (text: String, speechEnd: Int)?
    private var latest: (speechEnd: Int, task: Task<Output, Error>)?

    /// A pause this long is worth a draft.
    public static let pause = 0.2

    public init(engine: SpeechEngine, finisher: Finisher, category: AppCategory, preparation: Task<Preparation, Never>? = nil) {
        self.engine = engine
        self.finisher = finisher
        self.category = category
        self.preparation = preparation
        language = finisher.settings.language
    }

    private func hints() async -> Hints {
        guard let p = await preparation?.value else { return Hints() }
        finisher.lexicon = p.lexicon
        finisher.mathStyle = p.mathStyle
        return p.hints
    }

    /// Starts a draft if the speaker has paused and said something new. Returns it for the live preview.
    public func consider(_ samples: @Sendable () -> [Float], voice: VoiceActivity) async -> Output? {
        guard voice.heardSpeech, voice.silence >= Self.pause, voice.speechEnd != latest?.speechEnd else { return nil }
        return try? await start(samples(), speechEnd: voice.speechEnd).value
    }

    /// Words so far, for the preview while someone talks without pausing.
    public func preview(_ samples: [Float]) async -> String? {
        let from = min(settled.sample, samples.count)
        guard samples.count - from > 8_000 else { return settled.text }
        guard let t = try? await engine.transcribe(Array(samples[from...]), language: language, session: session, hints: await hints()) else { return nil }
        let words = Self.join(settled.text, t.text)
        Task { [finisher] in await finisher.warm(words) }
        return words
    }

    public func final(_ samples: [Float], voice: VoiceActivity) async throws -> Output {
        if let latest, latest.speechEnd == voice.speechEnd, let done = try? await latest.task.value { return done }
        return try await start(samples, speechEnd: voice.speechEnd).value
    }

    private func start(_ samples: [Float], speechEnd: Int) -> Task<Output, Error> {
        let t = Task {
            let from = min(settled.sample, samples.count), before = settled, part = Array(samples[from...])
            let heard = try await engine.transcribe(part, language: language, session: session, hints: await hints()).text
            var gaps = [Double](repeating: 0, count: heard.split(whereSeparator: \.isWhitespace).count)
            if finisher.needsPauses(heard), let g = await engine.gaps(part, text: heard, language: language), g.count == gaps.count { gaps = g }
            settle(heard, gaps, from: from, speechEnd: speechEnd)
            let raw = Self.join(before.text, heard)
            return Output(raw: raw, result: await finisher.finish(raw, gaps: before.gaps + gaps, category: category))
        }
        latest = (speechEnd, t)
        return t
    }

    /// If the last draft's sentences came out the same with more speech after them, full stop included,
    /// they are done. From then on only the audio after that pause is transcribed.
    private func settle(_ heard: String, _ gaps: [Double], from: Int, speechEnd: Int) {
        guard from == settled.sample else { return }
        if let p = previous, p.speechEnd < speechEnd, p.text.count >= 40, let last = p.text.last, ".?!".contains(last),
            heard.count > p.text.count, heard.hasPrefix(p.text)
        {
            // Cut inside the pause, a little after the last sound.
            settled = (Self.join(settled.text, p.text), p.speechEnd + 1_600, settled.gaps + gaps.prefix(p.text.split(whereSeparator: \.isWhitespace).count))
            previous = nil
        } else {
            previous = (heard, speechEnd)
        }
    }

    private static func join(_ a: String, _ b: String) -> String {
        a.isEmpty ? b : b.isEmpty ? a : a + " " + b
    }
}

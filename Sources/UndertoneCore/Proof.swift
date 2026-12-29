import Foundation

/// Tries a correction on recordings made earlier before it is kept.
///
/// Learning one word must not cost another. So the last recordings are transcribed again, as Undertone is now and
/// as it would be with the new word, and wherever the two differ the difference has to be that word.
public struct Proof: Sendable, Equatable {
    /// See `Mixup.sound`.
    public var sound: Double?
    public var replayed = 0
    /// Recordings that would have come out differently.
    public var changed = 0
    /// What else would have changed, as "old → new".
    public var broken: [String] = []

    public struct Recording: Sendable {
        public var audio: URL
        public var category: AppCategory
        public init(audio: URL, category: AppCategory) { self.audio = audio; self.category = category }
    }

    /// `clip` is the recording that was corrected. `pause` is called before every recording and returns once nobody is dictating.
    public static func run(
        heard: String?, meant: String, old: Lexicon, clip: [Float], recordings: [Recording], settings: AppSettings, engine: SpeechEngine,
        isEnglish: @MainActor @Sendable (String) -> Bool, pause: @Sendable () async -> Void
    ) async -> Proof {
        var proof = Proof()
        await pause()
        if let heard { proof.sound = (try? await engine.leaning(clip, heard: heard, meant: meant)) ?? nil }
        let sound = proof.sound, new = await MainActor.run { () -> Lexicon in
            var l = old
            _ = l.learn(heard: heard, meant: meant, sound: sound, isEnglish: isEnglish)
            return l
        }
        for r in recordings {
            await pause()
            guard let audio = try? SpeechEngine.loadAudio(r.audio), audio.count < 35 * 16_000,
                let before = try? await engine.transcribe(audio, language: settings.language, hints: Hints(settings: settings, lexicon: old, category: r.category)),
                let after = try? await engine.transcribe(audio, language: settings.language, hints: Hints(settings: settings, lexicon: new, category: r.category))
            else { continue }
            proof.replayed += 1
            proof.changed += before.text == after.text ? 0 : 1
            proof.broken += damage(before: before.text, after: after.text, heard: heard ?? meant, meant: meant)
        }
        return proof
    }

    /// Differences that are not the new word taking the place of something that sounds like it.
    static func damage(before: String, after: String, heard: String, meant: String) -> [String] {
        func sound(_ s: String) -> [UInt8] { Sound.key(s) }
        let wanted = CodeSpeech.letters(meant)
        return WordLearner.align(WordLearner.words(before), WordLearner.words(after)).split { $0.0 == $0.1 }.compactMap { run in
            let x = run.compactMap(\.0).joined(separator: " "), y = run.compactMap(\.1).joined(separator: " ")
            let a = CodeSpeech.letters(x), b = CodeSpeech.letters(y)
            if a == b || a == CodeSpeech.letters(heard) && b == wanted { return nil }
            if b == wanted, max(Sound.similarity(sound(x), sound(meant)), Sound.similarity(sound(x), sound(heard))) >= 0.7 { return nil }
            return "\(x) → \(y)"
        }
    }
}

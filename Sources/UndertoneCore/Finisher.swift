import Foundation

/// Takes raw recogniser output to final text: rules, optional model pass, style, snippets.
public struct Finisher: Sendable {
    public var settings: AppSettings
    public var lexicon: Lexicon
    public var tidier: Tidier
    public var mathStyle = MathStyle.pretty
    public var isRealWord: (@MainActor @Sendable (String) -> Bool)?

    public struct Result: Sendable, Equatable {
        public var text: String
        public var usedModel = false
        public var pressReturn = false
    }

    /// Rich version of a finished text, or nil when it has no list.
    public static func html(_ text: String) -> String? { Layout.html(text) }

    public init(settings: AppSettings, lexicon: Lexicon, tidier: Tidier = Tidier(), isRealWord: (@MainActor @Sendable (String) -> Bool)? = nil) {
        self.settings = settings
        self.lexicon = lexicon
        self.tidier = tidier
        self.isRealWord = isRealWord
    }

    /// Tidies the sentences that are already complete while the speaker carries on.
    public func warm(_ raw: String) async {
        guard settings.cleanup == .smart, TextPipeline.isEnglish(raw, setting: settings.language) else { return }
        var o = TextPipeline.Options()
        o.spokenPunctuation = settings.spokenPunctuation
        let text = TextPipeline.prepare(raw, options: o)
        guard let last = Tidier.pieces(text).last, last.count < text.count else { return }
        _ = await tidier.tidy(String(text.dropLast(last.count)), budget: 1)
    }

    /// Whether the pauses between the words of `raw` are worth measuring.
    func needsPauses(_ raw: String) -> Bool {
        settings.formulas && settings.cleanup != .verbatim && MathText.needsPauses(raw) && TextPipeline.isEnglish(raw, setting: settings.language)
    }

    /// `gaps` holds the silence before each word of `raw`, in seconds.
    public func finish(_ raw: String, gaps: [Double] = [], category: AppCategory) async -> Result {
        var said = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var r = Result(text: "")
        if settings.pressEnterCommand {
            let stripped = said.replacing(#"(?i)[\s,.]*\bpress (?:enter|return)[.!]?$"#, "")
            if stripped != said { r.pressReturn = true; said = stripped }
        }
        guard settings.cleanup != .verbatim else {
            r.text = TextPipeline.expandSnippets(TextPipeline.applyReplacements(said, lexicon.allReplacements), lexicon.snippets)
            return r
        }
        var o = TextPipeline.Options()
        o.spokenPunctuation = settings.spokenPunctuation
        o.smartLists = settings.smartLists
        o.replacements = lexicon.allReplacements
        guard TextPipeline.isEnglish(said, setting: settings.language) else {
            let text = await Spelling.fix(TextPipeline.isGerman(said, setting: settings.language) ? German.clean(said) : TextPipeline.tidy(said), words: lexicon.words, strict: true, isRealWord: isRealWord)
            r.text = TextPipeline.expandSnippets(TextPipeline.applyReplacements(text, o.replacements), lexicon.snippets)
            return r
        }
        // Formulas are kept out of everything that follows, so that nothing can change them.
        let math = settings.formulas ? MathText().replace(said, gaps: gaps) : (text: said, formulas: [])
        var text = TextPipeline.prepare(math.text, options: o)
        if settings.cleanup == .smart {
            var better = await tidier.tidy(text, budget: settings.smartBudget)
            if !CleanupGuard.hasCorrectionCue(text), math.formulas.contains(where: { text.contains($0.standIn) && !better.contains($0.standIn) }) { better = text }
            r.usedModel = better != text
            // The model can expose a new opener or doubled word; the rules are cheap to repeat.
            text = r.usedModel ? TextPipeline.prepare(better, options: o) : better
        }
        // The speech engine has weighed these already, see `CodeSpeech`.
        let decided = settings.model == .nano && LocalModel.isInstalled ? lexicon.mixups.map(\.phrase) : []
        text = await Spelling.fix(text, words: lexicon.words, decided: decided, isRealWord: isRealWord)
        text = TextPipeline.finish(text, options: o)
        text = TextPipeline.apply(style: settings.style(for: category), to: text, inMessages: category == .messages)
        for f in math.formulas {
            let written = f.formula.write(mathStyle)
            text = text.replacingOccurrences(of: f.standIn, with: mathStyle == .latex ? "$\(written)$" : written, options: .caseInsensitive)
        }
        r.text = TextPipeline.expandSnippets(text, lexicon.snippets)
        return r
    }
}

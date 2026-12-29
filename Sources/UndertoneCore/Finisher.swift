import Foundation

/// Takes raw recogniser output to final text: rules, optional model pass, style, snippets.
public struct Finisher: Sendable {
    public var settings: AppSettings
    public var lexicon: Lexicon
    public var tidier: Tidier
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

    public func finish(_ raw: String, category: AppCategory) async -> Result {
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
        var text = TextPipeline.prepare(said, options: o)
        if settings.cleanup == .smart {
            let better = await tidier.tidy(text, budget: settings.smartBudget)
            r.usedModel = better != text
            // The model can expose a new opener or doubled word; the rules are cheap to repeat.
            text = r.usedModel ? TextPipeline.prepare(better, options: o) : better
        }
        // The speech engine has weighed these already, see `CodeSpeech`.
        let decided = settings.model == .nano && LocalModel.isInstalled ? lexicon.mixups.map(\.phrase) : []
        text = await Spelling.fix(text, words: lexicon.words, decided: decided, isRealWord: isRealWord)
        text = TextPipeline.finish(text, options: o)
        text = TextPipeline.apply(style: settings.style(for: category), to: text, inMessages: category == .messages)
        r.text = TextPipeline.expandSnippets(text, lexicon.snippets)
        return r
    }
}

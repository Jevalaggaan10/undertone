import Foundation
import NaturalLanguage

/// How finished text should read. Chosen per app category.
public enum WritingStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case automatic, formal, casual, relaxed, excited
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: return "Automatic: no final full stop in short messages"
        case .formal: return "Formal: full punctuation"
        case .casual: return "Casual: no final full stop on short messages"
        case .relaxed: return "Very casual: lowercase, light punctuation"
        case .excited: return "Excited: ends with an exclamation mark"
        }
    }
}

public struct Replacement: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var phrase: String
    public var replacement: String
    public init(phrase: String, replacement: String) {
        self.phrase = phrase
        self.replacement = replacement
    }
}

/// Text around the insertion point. `nil` fields mean the app would not say.
public struct CursorContext: Sendable, Equatable {
    public var before: String?
    public var after: String?
    public init(before: String? = nil, after: String? = nil) {
        self.before = before
        self.after = after
    }
}

/// Deterministic cleanup. Every step is a pure function, runs in well under a millisecond
/// and only ever removes or reformats what was said.
public enum TextPipeline {
    public struct Options: Sendable {
        public var removeFillers = true
        public var spokenPunctuation = true
        public var smartLists = true
        public var numbers = true
        public var replacements: [Replacement] = []
        public var snippets: [Replacement] = []
        public init() {}
    }

    public static func clean(_ raw: String, options: Options = Options()) -> String {
        finish(prepare(raw, options: options), options: options)
    }

    static func prepare(_ raw: String, options: Options) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        if options.removeFillers {
            t = removeFillers(t)
            t = collapseStutters(t)
        }
        t = applyScratchThat(t)
        t = applyTypedCorrections(t)
        if options.removeFillers {
            t = dropFillerLike(t)
            t = dropOpeners(t)
            t = spellOutSlang(t)
        }
        if options.spokenPunctuation { t = applySpokenLayout(t) }
        if options.numbers { t = Numbers.apply(t) }
        t = joinAddresses(t)
        return tidy(t)
    }

    /// Second half: lists, paragraphs and the user's own spellings. Runs after the cleanup model, which
    /// only ever sees running text.
    static func finish(_ s: String, options: Options) -> String {
        var t = options.smartLists ? Layout.apply(s) : s
        t = applyReplacements(t, options.replacements)
        return tidy(t)
    }

    /// Languages other than English only get spacing and the user's own words. The rest would do harm:
    /// "um" is an article in Portuguese.
    static func isEnglish(_ s: String, setting: String?) -> Bool {
        if let setting { return setting == "en" }
        guard s.split(separator: " ").count >= 4 else { return s.unicodeScalars.allSatisfy { $0.value < 0x250 || !$0.properties.isAlphabetic } }
        let r = NLLanguageRecognizer()
        r.processString(s)
        return r.dominantLanguage == .english || (r.languageHypotheses(withMaximum: 3)[.english] ?? 0) > 0.3
    }

    static func isGerman(_ s: String, setting: String?) -> Bool {
        if let setting { return setting == "de" }
        let r = NLLanguageRecognizer()
        r.processString(s)
        return r.dominantLanguage == .german
    }

    // MARK: Steps

    static func removeFillers(_ s: String) -> String {
        var t = s
        t = t.replacing(#"(?i),\s*(?:u+m+|u+h+m*|e+r+m+|h+m+|mm+),\s*"#, " ")
        // Pure hesitation sounds, with the comma the recogniser tends to attach.
        t = t.replacing(#"(?i)(^|[\s,.!?;:])(?:u+m+|u+h+m*|e+r+m+|h+m+|mm+)\b(?:\s*[,.…]+(?=\s|$))?"#, "$1")
        // Phrases that are filler only when set off by commas.
        t = t.replacing(#"(?i),\s*(?:you know|i mean|like|sort of|kind of),\s*"#, " ")
        t = t.replacing(#"(?i)^(?:you know|like|okay so|ok so),\s+"#, "")
        t = t.replacing(#"\s+([,.!?;:])"#, "$1")
        t = t.replacing(#"([,;:])\s*(?=[,.!?;:])"#, "")
        t = t.replacing(#"([.!?])\s*[,;:](?=\s|$)"#, "$1")
        t = t.replacing(#"^[\s,.;:]+"#, "")
        return capitaliseSentences(t.replacing(#"[ \t]{2,}"#, " "), original: s)
    }

    private static let likeBefore: Set<String> = [
        "something", "anything", "nothing", "everything", "things", "stuff", "look", "looks", "looked", "looking", "feel",
        "feels", "felt", "sound", "sounds", "sounded", "seem", "seems", "smell", "smells", "taste", "tastes", "act", "acts",
        "work", "works", "would", "i'd", "you'd", "we'd", "they'd", "i", "you", "we", "they", "don't", "doesn't", "didn't",
        "really", "also", "not", "it", "more", "much", "just", "exactly", "people", "who", "he", "she", "be", "being", "never",
        "always", "actually", "shaped", "nothing's", "to", "if", "whatever", "do", "still", "that", "this", "is",
    ]
    private static let likeAfter: Set<String> = [
        "the", "a", "an", "how", "for", "all", "in", "i", "i'm", "it", "it's", "so", "because", "can", "what", "if", "when",
        "we", "you", "to", "is", "just", "on", "at", "with", "from", "they", "he", "she", "there", "there's", "why", "where",
        "my", "our", "your", "some", "do", "does", "are", "was", "of", "really", "very", "maybe", "um", "uh", "kind", "related",
        "at", "every", "each", "whatever", "let's", "as", "then", "and", "or", "also", "actually", "basically", "completely",
    ]

    /// "Like" stays where it compares or means "enjoy", and goes where it only fills time.
    static func dropFillerLike(_ s: String) -> String {
        var words = s.components(separatedBy: " ")
        func bare(_ w: String) -> String { w.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        var i = words.count - 1
        while i >= 0 {
            defer { i -= 1 }
            guard bare(words[i]) == "like" else { continue }
            let before = i > 0 ? words[i - 1] : "", after = i + 1 < words.count ? words[i + 1] : ""
            let next = bare(after), previous = bare(before)
            if ["this", "that", "these", "those"].contains(next) { continue }
            let opens = i == 0 || ".!?".contains(before.last ?? " ")
            let setOff = before.last == "," && (words[i].last == "," || likeAfter.contains(next))
            let trailing = words[i].last == "?" && !likeBefore.contains(previous)
            let loose = !likeBefore.contains(previous) && likeAfter.contains(next) && before.last != ","
            // "is like the", "do like the": filler only before an article or a clause.
            // "I also like the" is the verb.
            let subject = i > 1 && ["i", "we", "you", "they", "people", "would"].contains(bare(words[i - 2]))
            let weak = !subject && ["is", "do", "be", "to", "if", "just", "also"].contains(previous) && ["the", "a", "an", "how", "for", "if", "because", "all"].contains(next)
            guard opens || setOff || trailing || loose || weak || words[i].last == "," else { continue }
            if trailing { words[i - 1] += "?" }
            words.remove(at: i)
            if opens, i < words.count { words[i] = capitaliseFirst(words[i]) }
        }
        return words.joined(separator: " ")
    }

    /// Conversational openers. "Okay" and "but" carry meaning and stay.
    static func dropOpeners(_ s: String) -> String {
        var t = s
        t = t.replacing(#"(?i)(^|[.!?]\s+)(okay|ok|yeah|wait|no|but),?\s+so(?:\s+(?:like|basically|yeah))?,?\s+"#, "$1$2, ")
        t = t.replacingMatches(
            #"(?i)(?:^|(?<=[.!?]\s))(?:(?:and|so)(?:\s+(?:so|like|yeah|basically|then|um|uh))*|like|yeah so|basically)(?:,\s+|\s+)(?!that\b|far\b|long\b|as\b|much\b|many\b)\S"#
        ) { m in m.last.map { $0.uppercased() } ?? "" }
        t = t.replacing(#"(?i),?\s+(?:and yeah|so yeah|you know)(?=[.?!]|$)"#, "")
        t = t.replacing(#"(?i),\s+so\s+(?:like|basically),?\s+"#, ", so ")
        return t
    }

    static func spellOutSlang(_ s: String) -> String {
        var t = s
        for (slang, plain) in [("gonna", "going to"), ("wanna", "want to"), ("gotta", "have to"), ("kinda", "kind of"), ("'cause", "because"), ("lemme", "let me"), ("gimme", "give me")] {
            t = t.replacingMatches("(?i)(?<![\\p{L}'])\(slang)\\b") { $0.first!.isUppercase ? capitaliseFirst(plain) : plain }
        }
        return t
    }

    private static let stutterWords =
        "the|a|an|i|i'm|to|and|of|in|is|it|it's|we|so|but|if|my|can|for|on|with|this|you|he|she|they|at|be|are|was|what|how|when|or|as|from|your|our|their|then|because|just"

    static func collapseStutters(_ s: String) -> String {
        s.replacing("(?i)\\b(\(stutterWords))(?:,?\\s+\\1\\b)+", "$1")
            // Whole phrases said twice: "what's the, what's the difference".
            .replacing(#"(?i)\b((?:[\p{L}\p{N}']+\s+){1,4}[\p{L}\p{N}']+)(?:,?\s+\1\b)+"#, "$1")
    }

    /// "scratch that" removes the sentence before it.
    static func applyScratchThat(_ s: String) -> String {
        var t = s
        let pattern = #"(?i)[\s,.!?;:]*\b(?:scratch that|delete that last bit|forget that last bit)\b[\s,.!?;:]*"#
        while let r = t.range(of: pattern, options: .regularExpression) {
            let head = t[..<r.lowerBound]
            let tail = String(t[r.upperBound...])
            var keep = ""
            if let stop = head.lastIndex(where: { ".!?\n".contains($0) }) { keep = String(head[...stop]) }
            t = [keep, capitaliseFirst(tail)].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return t
    }

    private static let numberWord =
        "(?:\\d[\\d,.:]*\\d|\\d|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)"
    private static let dayWord = "(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|today|tomorrow|tonight)"
    private static let monthWord =
        "(?:january|february|march|april|may|june|july|august|september|october|november|december)"
    private static let correction = "[,.…]?\\s+(?:no,? wait|wait,? no|no,? sorry|sorry|no,? actually|actually,? no|i mean|or rather|make that|no,? make that)[,.]?\\s+"

    /// "at two, no wait, three pm": same kind of thing on both sides, so the second one wins.
    static func applyTypedCorrections(_ s: String) -> String {
        var t = s
        for kind in [numberWord, dayWord, monthWord] {
            t = t.replacing(
                "(?i)\\b\(kind)(?:\\s?(?:am|pm|a\\.m\\.|p\\.m\\.))?\(correction)(?:at |on |in )?(\(kind))\\b", "$1")
        }
        return t
    }

    static func applySpokenLayout(_ s: String) -> String {
        // Skip "a new line of code", "the new paragraph is".
        let guardBefore = "(?<!\\ba )(?<!\\bthe )(?<!\\beach )(?<!\\bper )(?<!\\bevery )(?<!\\bthis )(?<!\\bthat )(?<!\\bone )(?<!\\ban )"
        let guardAfter = "(?!\\s+(?:of|in|is|was|character|characters|item|items|for|that|which)\\b)"
        var t = s
        t = t.replacing("(?i)[ ,]*\(guardBefore)\\b(?:start a )?new paragraph\\b\(guardAfter)[ ,.]*", "\n\n")
        t = t.replacing("(?i)[ ,]*\(guardBefore)\\b(?:new line|newline|next line|line break|skip a line)\\b\(guardAfter)[ ,.]*", "\n")
        t = t.replacing(#"(?i)[ ,]*\bbullet point\b[ ,.:]*"#, "\n- ")
        t = t.replacing(#"(?i)[ ,]*\b(?:open quote|begin quote)\b[ ,.]*"#, " “")
        t = t.replacing(#"(?i)[ ,]*\b(?:close quote|end quote|unquote)\b"#, "”")
        t = t.replacing(#"(?i)[ ,.]*\bquestion mark\b[.?]?"#, "?")
        t = t.replacing(#"(?i)[ ,.]*\bexclamation (?:mark|point)\b[.!]?"#, "!")
        t = t.replacing(#"(?i)[ ,.]*\bfull stop\b[.]?"#, ".")
        // Talking about a mark ("remove the comma") is not the same as dictating one.
        let naming = #"(?<!\bthe )(?<!\ba )(?<!\ban )(?<!\bthis )(?<!\bthat )(?<!\bevery )(?<!\bone )(?<!\bno )(?<!\bof )(?<!\badd )(?<!\bremove )(?<!\bwith )(?<!\bwithout )(?<!\buse )(?<!\bdouble )"#
        t = t.replacing("(?i)[ ,.]+\(naming)\\bsemi ?colon\\b[,.]?(?=\\s|$)", ";")
        t = t.replacing("(?i)[ ,.]+\(naming)\\bcolon\\b[,.]?(?=\\s|$)", ":")
        t = t.replacing("(?i)[ ,.]+\(naming)\\bcomma\\b[,.]?(?=\\s|$)", ",")
        t = t.replacing("(?i)[ ,.]+\(naming)\\bem ?-?dash\\b[,.]?\\s*", "—")
        t = t.replacing("(?i)[ ,]*\(naming)\\bdash dash\\s+(?=[a-z])", " --")
        t = t.replacing("(?i)\(naming)\\bopen (?:bracket|paren|parenthesis)[ ,]*", "(")
        t = t.replacing("(?i)[ ,]*\(naming)\\bclose (?:bracket|paren|parenthesis)\\b", ")")
        t = t.replacing("(?i)(?<!than)(?<!or)\\s+(?:is )?equals? to\\s+(?=[\\p{L}\\p{N}]+)", " = ")
        t = t.replacing("(?i)\\b([\\p{L}\\p{N}_.]+) underscore ([\\p{L}\\p{N}_.]+)", "$1_$2")
        return t.contains("\n") ? capitaliseLines(t) : t
    }

    private static let topDomains = "com|org|net|io|ai|dev|co|app|edu|gov|uk|me"

    private static let fileTypes = "ts|tsx|js|jsx|py|swift|md|json|html|css|txt|pdf|csv|ml|rs|go|java|cpp|sh|yml|yaml|toml|xml|sql|rb|php|kt"

    static func joinAddresses(_ s: String) -> String {
        var t = s
        t = t.replacing("(?i)\\b([a-z0-9._-]+) at ([a-z0-9-]+) dot (\(topDomains))\\b", "$1@$2.$3")
        t = t.replacing("(?i)\\b([a-z0-9-]+) dot (\(topDomains)|\(fileTypes))\\b", "$1.$2")
        return t
    }

    static func applyReplacements(_ s: String, _ list: [Replacement]) -> String {
        var t = s
        // Longest first, so "claude code" wins over "claude".
        for r in list.sorted(by: { $0.phrase.count > $1.phrase.count }) where !r.phrase.isEmpty {
            let p = "(?i)(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: r.phrase) + "(?![\\p{L}\\p{N}])"
            t = t.replacing(p, NSRegularExpression.escapedTemplate(for: r.replacement))
        }
        return t
    }

    /// Snippets run last and verbatim, so style changes never touch a saved signature or link.
    public static func expandSnippets(_ s: String, _ list: [Replacement]) -> String {
        let bare = s.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?\n")).lowercased()
        if let whole = list.first(where: { $0.phrase.lowercased() == bare }) { return whole.replacement }
        return applyReplacements(s, list)
    }

    static func tidy(_ s: String) -> String {
        s.replacing(#"[ \t]+\n"#, "\n")
            .replacing(#"\n[ \t]+"#, "\n")
            .replacing(#"\n{3,}"#, "\n\n")
            .replacing(#"[ \t]{2,}"#, " ")
            .replacing(#"[ \t]+([,.!?;:])(?=\s|$)"#, "$1")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Style and fitting

    public static func apply(style: WritingStyle, to s: String, inMessages: Bool = false) -> String {
        switch style {
        case .formal: return s
        case .automatic: return inMessages ? dropFinalStop(s, upTo: 2) : s
        case .casual: return dropFinalStop(s, upTo: 10)
        case .excited:
            guard s.hasSuffix("."), !s.hasSuffix(".."), !s.contains("\n") else { return s }
            return s.dropLast() + "!"
        case .relaxed:
            let words = s.components(separatedBy: " ").map { w -> String in
                let core = w.trimmingCharacters(in: .punctuationCharacters)
                // Leave acronyms, camelCase, links and code alone.
                if w.contains("/") || w.contains("@") || w.contains("_") { return w }
                if core.dropFirst().contains(where: \.isUppercase) { return w }
                return w.lowercased()
            }
            return dropFinalStop(words.joined(separator: " "), upTo: .max)
        }
    }

    private static func dropFinalStop(_ s: String, upTo limit: Int) -> String {
        guard s.hasSuffix("."), !s.hasSuffix(".."), !s.contains("\n"), Text.sentences(s).count <= limit else { return s }
        return String(s.dropLast())
    }

    /// Makes text fit where the cursor is: spacing, capital letter and closing stop.
    public static func fit(_ s: String, into context: CursorContext, followsOwnText: Bool = false) -> String {
        guard !s.isEmpty else { return s }
        var t = s
        if let before = context.before {
            let trimmed = before.trimmingCharacters(in: .whitespaces)
            if let last = trimmed.last, !".!?:\n\"“(-•>".contains(last), last != "\n" {
                t = lowercaseFirstIfOrdinary(t)
            }
            if let last = before.last, !last.isWhitespace, !"([{“\"'/@#".contains(last),
                let first = t.first, !",.!?;:)".contains(first)
            {
                t = " " + t
            }
        } else if followsOwnText {
            t = " " + t
        }
        if let after = context.after, let next = after.first {
            let rest = after.trimmingCharacters(in: .whitespaces)
            if let r = rest.first, r.isLowercase || ",.!?;:".contains(r), t.hasSuffix("."), !t.hasSuffix("..") {
                t = String(t.dropLast())
            }
            if next.isLetter || next.isNumber { t += " " }
        }
        return t
    }

    // MARK: Helpers

    static func lowercaseFirstIfOrdinary(_ s: String) -> String {
        let first = s.prefix { !$0.isWhitespace && !",.!?;:".contains($0) }
        guard ordinaryOpeners.contains(first.lowercased()) else { return s }
        return first.lowercased() + s.dropFirst(first.count)
    }

    /// Words that are safe to lowercase mid-sentence. Names are never on this list.
    private static let ordinaryOpeners: Set<String> = [
        "the", "a", "an", "and", "but", "or", "so", "because", "that", "this", "these", "those", "it", "it's", "we",
        "we're", "you", "you're", "they", "they're", "he", "she", "is", "are", "was", "were", "to", "of", "in", "on",
        "at", "for", "with", "from", "by", "as", "if", "when", "while", "where", "which", "who", "what", "how", "why",
        "then", "than", "also", "just", "not", "maybe", "please", "can", "could", "would", "should", "will", "do",
        "does", "did", "have", "has", "had", "my", "your", "our", "their", "there", "here", "some", "any", "all",
        "right", "now", "first", "next", "there's", "that's", "again", "sometimes", "every", "each", "no", "yes", "good", "sure",
        "make", "let's", "let", "get", "put", "use", "add", "after", "before", "about", "into", "until", "since",
    ]

    static func capitaliseFirst(_ s: String) -> String {
        guard let i = s.firstIndex(where: { !$0.isWhitespace }) else { return s }
        guard s[i].isLowercase else { return s }
        return s.replacingCharacters(in: i...i, with: s[i].uppercased())
    }

    private static func capitaliseLines(_ s: String) -> String {
        s.components(separatedBy: "\n").map { line in
            line.hasPrefix("- ") ? "- " + capitaliseFirst(String(line.dropFirst(2))) : capitaliseFirst(line)
        }.joined(separator: "\n")
    }

    /// Removing "Um," can expose a lowercase sentence start. Repair only if the source used capitals.
    private static func capitaliseSentences(_ s: String, original: String) -> String {
        guard original.first?.isUppercase == true else { return s }
        var out = "", atStart = true
        for c in s {
            if atStart, c.isLetter {
                out += c.uppercased()
                atStart = false
            } else {
                out.append(c)
                if c.isNumber { atStart = false }
            }
            if c == "!" || c == "?" { atStart = true }
        }
        return out.replacingMatches(#"[.] ([a-z])"#) { $0.uppercased() }
    }
}

extension String {
    func replacing(_ pattern: String, _ template: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else {
            assertionFailure("bad pattern \(pattern)")
            return self
        }
        return re.stringByReplacingMatches(
            in: self, range: NSRange(startIndex..., in: self), withTemplate: template)
    }

    func replacingMatches(_ pattern: String, _ transform: (String) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return self }
        var out = self
        for m in re.matches(in: self, range: NSRange(startIndex..., in: self)).reversed() {
            guard let r = Range(m.range, in: out) else { continue }
            out.replaceSubrange(r, with: transform(String(out[r])))
        }
        return out
    }
}

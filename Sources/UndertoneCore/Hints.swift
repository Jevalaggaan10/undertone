import Foundation

/// A word to listen for: how it is written, and the ways it is said.
public struct Term: Hashable, Sendable {
    public var text: String
    public var said: [String]
    public init(_ text: String, said: [String] = []) { self.text = text; self.said = said }
}

/// What one dictation is likely to mention.
public struct Hints: Hashable, Sendable {
    /// Where two terms sound the same, the earlier one wins.
    public var terms: [Term]
    /// Names in the code on screen, most frequent first.
    public var names: [String]
    /// Words that were written wrongly before, with what was meant.
    public var mixups: [Mixup]
    /// Said into a code editor, a terminal or an AI assistant.
    public var isCode: Bool
    /// Whether the cleanup model may weigh how well a word suits its sentence.
    public var canJudge: Bool

    public init(terms: [Term] = [], names: [String] = [], mixups: [Mixup] = [], isCode: Bool = false, canJudge: Bool = false) {
        self.terms = terms; self.names = names; self.mixups = mixups; self.isCode = isCode; self.canJudge = canJudge
    }

    /// Words the user added or corrected. The judge may never have seen them.
    public var taught: [String] = []

    public var isEmpty: Bool { terms.isEmpty && names.isEmpty && mixups.isEmpty }

    public init(settings: AppSettings, lexicon: Lexicon, category: AppCategory, names: [String] = []) {
        let coding = category == .code || category == .ai
        let listens = settings.codeWords == .everywhere || settings.codeWords == .coding && coding
        self.init(
            terms: lexicon.words.map { Term($0) } + (listens ? CodeWords.all : []), names: names,
            mixups: lexicon.mixups, isCode: coding || listens, canJudge: settings.cleanup == .smart && LocalModel.isInstalled)
        taught = lexicon.words + lexicon.mixups.map(\.replacement)
    }
}

/// Finds the names a programmer gave to things: `fetchUserProfile`, `session_token`.
public enum CodeNames {
    /// The most frequent ones first. Ordinary words are left out, whatever they stand for in the code.
    public static func find(in text: String, limit: Int = 40) -> [String] {
        var count: [String: Int] = [:], order: [String] = []
        for w in text.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "_") }) where (4...40).contains(w.count) {
            let name = String(w)
            if let n = count[name] { count[name] = n + 1; continue }
            count[name] = 1
            order.append(name)
        }
        return Array(order.enumerated().filter { isName($0.element) }
            .sorted { (count[$0.element]!, -$0.offset) > (count[$1.element]!, -$1.offset) }.map(\.element).prefix(limit))
    }

    /// Several words run together, each of them long enough to be one. Keys and hashes are not.
    private static func isName(_ s: String) -> Bool {
        let p = parts(s)
        guard (2...5).contains(p.count), s.first?.isNumber == false, s.filter(\.isNumber).count <= 2 else { return false }
        return p.filter { $0.count < 2 }.count <= 1 && p.contains { $0.count >= 3 }
            && p.allSatisfy { w in w.count <= 3 || w.count <= 5 && w == w.uppercased() || w.contains { "aeiouyAEIOUY".contains($0) } }
    }

    static func parts(_ s: String) -> [String] {
        s.replacing("([a-z0-9])([A-Z])", "$1 $2").replacing("([A-Z]+)([A-Z][a-z])", "$1 $2")
            .split { $0 == "_" || $0 == " " }.map(String.init)
    }

    static func spoken(_ name: String) -> String { parts(name).joined(separator: " ").lowercased() }
}

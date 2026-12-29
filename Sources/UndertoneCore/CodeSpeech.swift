import Foundation

/// Puts programming words, names and learned words where something else was heard.
///
/// Three things have to agree: the word is one to expect, it fits the sound, and it suits the sentence. The last
/// part is what keeps "the ether" and "the local host showed us around" as they are.
struct CodeSpeech {
    struct Candidate: Sendable {
        var swap: MixedSpeech.Swap
        /// What was heard are all real words.
        var plain: Bool
        /// How much harder this one has to convince the judge, on top of how it sounds.
        var toll = 0.0
        /// How much likelier the sentence gets, in log units.
        var gain = 0.0
        /// The line the sound has to stay below, for words confused before.
        var line: Double?
    }

    let mixed: MixedSpeech
    private let written: [String: String]
    /// Ways to say a term, as letters only.
    private let sayings: [String: String]
    private let longest: Int
    private let mixups: [String: Mixup]
    /// Names on screen made of just two words.
    private let pairs: Set<String>

    init(hints: Hints, vocabulary: [Int: String], ids: [String: Int], isReal: (String) -> Bool) {
        var written: [String: String] = [:], sayings: [String: String] = [:]
        for t in hints.names.map({ Term($0, said: [CodeNames.spoken($0)]) }) + hints.terms {
            for form in [t.text] + t.said where written[form] == nil {
                written[form] = t.text
                let key = Self.letters(form)
                if sayings[key] == nil { sayings[key] = t.text }
            }
        }
        for m in hints.mixups {
            if written[m.replacement] == nil { written[m.replacement] = m.replacement }
            // Said again, the word is often heard as something close to the first mistake.
            if written[m.phrase] == nil { written[m.phrase] = m.replacement }
        }
        self.written = written
        small = Set(written.values.filter { $0 == $0.lowercased() && isReal($0) })
        self.sayings = sayings
        pairs = Set(hints.names.filter { CodeNames.parts($0).count == 2 })
        mixups = Dictionary(hints.mixups.map { (Self.letters($0.phrase), $0) }, uniquingKeysWith: { $1 })
        longest = max(written.keys.map { $0.split(separator: " ").count }.max() ?? 1, 2)
        let words = written.keys.filter { $0.count >= 3 && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " } }
        mixed = MixedSpeech(vocabulary: vocabulary, words: words, names: Set(words), ids: ids, slack: 4, worst: -13)
    }

    /// "kubectl" stays small at the start of a sentence, "async" does not have to.
    private let small: Set<String>
    private func keepsCase(_ word: String) -> Bool { !small.contains(word) }

    static func letters(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Places where the words are the ones someone says for a term, or were a mistake before. No need to ask the sound.
    func matches(in words: [String], isReal: (String) -> Bool) -> (found: [Candidate], settled: Set<Int>) {
        var found: [Candidate] = [], settled = Set<Int>()
        let bare = words.map { $0.trimmingCharacters(in: .punctuationCharacters) }
        for n in 1...longest where n <= words.count {
            for i in 0...(words.count - n) {
                // A term does not run across a comma or a full stop.
                guard !words[i..<(i + n - 1)].contains(where: { $0.last?.isPunctuation == true }) else { continue }
                let heard = bare[i..<(i + n)].joined(separator: " "), key = Self.letters(heard)
                let plain = bare[i..<(i + n)].allSatisfy { isReal($0.lowercased()) }
                func add(_ word: String, _ toll: Double, line: Double? = nil) {
                    found.append(.init(swap: .init(first: i, last: i + n - 1, word: word, heard: heard, cost: 0, asWritten: keepsCase(word)), plain: plain, toll: toll, line: line))
                }
                if let m = mixups[key], heard != m.replacement { add(m.replacement, Self.learnedToll, line: m.sound) }
                guard let word = sayings[key] else { continue }
                if heard == word { settled.formUnion(i..<(i + n)); continue }
                // Only capitals differ. "Tailwind" is also a word, so there the sentence decides.
                if n == 1, heard.lowercased() == word.lowercased() {
                    settled.insert(i)
                    if !isReal(heard.lowercased()) { add(word, -100) } else if heard == heard.lowercased() { add(word, Self.plainToll) }
                    continue
                }
                add(word, !plain ? 0 : pairs.contains(word) ? Self.pairToll : Self.plainToll)
            }
        }
        return (found, settled)
    }

    /// Terms that sound like what was heard. `swaps` come from the sound check.
    func soundalikes(_ swaps: [MixedSpeech.Swap], of words: Int, settled: Set<Int>, isReal: (String) -> Bool) -> [Candidate] {
        swaps.compactMap { s in
            let heard = Self.letters(s.heard), said = Self.letters(s.word)
            // Words confused before are left to `matches`, which knows more about them.
            guard let word = written[s.word], heard != said, mixups[heard]?.replacement != word, settled.isDisjoint(with: s.first...s.last) else { return nil }
            let ratio = Double(heard.count) / Double(max(1, said.count))
            guard ratio >= 0.6, ratio <= 1 / 0.6 else { return nil }
            let old = s.heard.lowercased().split { !$0.isLetter && $0 != "'" }, plain = old.allSatisfy { isReal(String($0)) }
            guard !plain || old.count <= s.word.split(separator: " ").count + 1 && s.last - s.first + 1 < words else { return nil }
            // On foreign words every guess improves the sentence, so several of them have to sound right as text too.
            guard plain || old.count < 2 || Sound.similarity(Sound.key(s.heard), Sound.key(s.word)) >= 0.55 else { return nil }
            return .init(swap: .init(first: s.first, last: s.last, word: word, heard: s.heard, cost: s.cost, asWritten: keepsCase(word)), plain: plain, toll: pairs.contains(word) ? Self.plainToll : 0)
        }
    }

    /// Extra proof the sentence has to give when a recording leans further towards the old word than the one that was
    /// corrected. The same word said twice differs by a few units, a different word usually by ten or more.
    static func soundToll(leaning: Double, line: Double) -> Double { max(0, leaning - line - 3) }

    /// The sentence around a candidate, as heard and with the term in it.
    ///
    /// Where the same mistake was made twice, both are replaced. Otherwise the one left over makes the other look right.
    static func versions(_ c: Candidate, among all: [Candidate] = [], in words: [String]) -> (old: String, new: String, count: Int) {
        let from = max(0, c.swap.first - 15), to = min(words.count, c.swap.last + 9)
        var new = Array(words[from..<to]), count = 0, free = to
        let same = all.map(\.swap).filter { $0.word == c.swap.word && letters($0.heard) == letters(c.swap.heard) && $0.first >= from && $0.last < to } + [c.swap]
        // From the end, so earlier positions stay valid.
        for s in same.sorted(by: { $0.first > $1.first }) where s.last < free {
            let marks = String(words[s.last].reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
            new.replaceSubrange((s.first - from)...(s.last - from), with: [s.word + marks])
            free = s.first
            count += 1
        }
        return (words[from..<to].joined(separator: " "), new.joined(separator: " "), count)
    }

    /// Ordinary words like "front end" are only joined where that makes the sentence likelier, and words mixed up
    /// before only swapped where it does so clearly, because the judge has just been told about them. "Due date" is said about invoices far more often than about `dueDate`.
    static let learnedToll = 7.5, plainToll = 4.5, pairToll = 10.5
    /// What the judge reads before the sentence. It cannot know the names in someone's code, or the words they
    /// taught Undertone, so it is told.
    static func lead(_ found: [Candidate], hints: Hints) -> String {
        let names = Set(hints.names + hints.taught).intersection(found.map(\.swap.word)).sorted().joined(separator: ", ")
        guard hints.isCode else { return "Someone writes a message\(names.isEmpty ? "" : " and may mention \(names)"). " }
        return "A developer talks to a coding assistant about a program\(names.isEmpty ? "" : " with the names \(names)"). "
    }

    static let weight = 1.5, limit = 3.0

    /// The best candidates without overlaps.
    static func choose(_ all: [Candidate], judged: Bool) -> [MixedSpeech.Swap] {
        func score(_ c: Candidate) -> Double { Double(c.swap.cost) + c.toll - (judged ? weight * c.gain : 0) }
        var taken = Set<Int>(), out: [MixedSpeech.Swap] = []
        for c in all.sorted(by: { score($0) < score($1) }) where taken.isDisjoint(with: c.swap.first...c.swap.last) {
            // Without a judge, real words always stay.
            let fits = judged ? score(c) <= limit && c.swap.cost <= (c.plain ? 8 : 10) : !c.plain && c.swap.cost <= 6 || c.toll < 0
            guard fits else { continue }
            taken.formUnion(c.swap.first...c.swap.last)
            out.append(c.swap)
        }
        return out
    }
}

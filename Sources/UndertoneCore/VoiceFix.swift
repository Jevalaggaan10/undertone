import Foundation

/// Repairs the text just typed when the next thing said is a correction of it.
public enum VoiceFix {
    public struct Change: Equatable, Sendable {
        public var text: String
        /// A spelling worth remembering, when the fix was "I said …".
        public var learned: String?
        /// What the speech model wrote instead.
        public var misheard: String?
    }

    /// Returns nil unless the whole utterance is a correction that fits the last text.
    public static func apply(_ said: String, to last: String) -> Change? {
        let s = said.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?\n")).replacingOccurrences(of: "’", with: "'")
        guard !last.isEmpty, s.split(separator: " ").count <= 14 else { return nil }
        if match(s, #"^(?:scratch|undo|delete|remove) (?:that|it)(?: please)?$"#) != nil { return Change(text: "") }
        if let m = match(s, #"^(?:please )?(?:change|replace) (.+?) (?:to|with|by) (.+)$"#) {
            return swap(m[1], for: m[2], in: last, atLeast: 0.8).map { Change(text: $0.text) }
        }
        if let m = match(s, #"^(?:no,? )?(?:not|it's not|it was not) (.+?),? (?:but|it's|i said|it was) (.+)$"#) {
            return swap(m[1], for: m[2], in: last, atLeast: 0.8).map { Change(text: $0.text, learned: m[2], misheard: $0.heard) }
        }
        if let m = match(s, #"^(?:no,? |sorry,? )?i (?:said|meant) (.+)$"#) {
            // Nothing names the wrong word, so look for what sounds like the right one.
            return swap(m[1], for: m[1], in: last, atLeast: 0.5).map { Change(text: $0.text, learned: m[1], misheard: $0.heard) }
        }
        return nil
    }

    /// How many characters to delete from the end, and what to type instead.
    public static func edit(from old: String, to new: String) -> (delete: Int, insert: String) {
        let a = Array(old), b = Array(new)
        var same = 0
        while same < a.count, same < b.count, a[same] == b[same] { same += 1 }
        return (a.count - same, String(b[same...]))
    }

    private static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: "(?i)" + pattern),
            let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
        else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }

    /// Replaces the closest-sounding run of words. The latest one wins a tie.
    private static func swap(_ wrong: String, for right: String, in text: String, atLeast floor: Double) -> (text: String, heard: String)? {
        let parts = text.components(separatedBy: " ")
        let size = wrong.split(separator: " ").count
        func bare(_ s: String) -> String { CleanupGuard.tokens(s).joined() }
        let target = bare(wrong)
        let wanted = wrong.split(separator: " ").map { bare(String($0)) }
        guard !target.isEmpty else { return nil }
        var best: (score: Double, at: Int, n: Int)?
        for n in Set([max(1, size - 1), size, size + 1]) where n <= parts.count {
            for i in 0...(parts.count - n) {
                let heard = bare(parts[i..<(i + n)].joined(separator: " "))
                // Saying the word that is already there changes nothing.
                guard !heard.isEmpty, !(wrong == right && heard == target) else { continue }
                var score = WordLearner.similarity(heard, target) - (n == size ? 0 : 0.05)
                if n == size, size > 1 {
                    // Every word has to have a counterpart, or "Marcus about" would give way to "Markus Weber".
                    let weakest = zip(parts[i..<(i + n)], wanted).map { WordLearner.similarity(bare($0), $1) }.min() ?? 0
                    if weakest < 0.4 { continue }
                } else if n < size, wrong == right {
                    // Part of a name was heard: compare it with that part.
                    let part = max(WordLearner.similarity(heard, wanted.prefix(n).joined()), WordLearner.similarity(heard, wanted.suffix(n).joined()))
                    score = max(score, min(part - 0.1, 0.5 + part / 100))
                }
                if score >= floor, score >= (best?.score ?? 0) { best = (score, i, n) }
            }
        }
        guard let b = best else { return nil }
        let first = parts[b.at], last = parts[b.at + b.n - 1]
        let head = String(first.prefix { "\"“(".contains($0) }), tail = String(last.reversed().prefix { ".,!?;:)\"”".contains($0) }.reversed())
        var new = right.trimmingCharacters(in: .whitespaces)
        let opens = b.at == 0 || ".!?".contains(parts[b.at - 1].last ?? " ")
        if opens { new = TextPipeline.capitaliseFirst(new) }
        let heard = parts[b.at..<(b.at + b.n)].joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
        return ((parts[..<b.at] + [head + new + tail] + parts[(b.at + b.n)...]).joined(separator: " "), heard)
    }
}

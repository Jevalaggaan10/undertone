import Foundation

/// Checks a language model's rewrite against what was actually said.
///
/// Small models sometimes answer a dictated question, or carry out a dictated request, instead of
/// tidying it. A rewrite is accepted only if it is made of the speaker's own words, in order.
public enum CleanupGuard {
    public enum Verdict: Equatable, Sendable {
        case accept
        case reject(String)
    }

    private static let digits: [String: String] = [
        "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7",
        "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "fifteen": "15", "twenty": "20",
        "thirty": "30", "forty": "40", "fifty": "50", "hundred": "100",
        "first": "1", "second": "2", "third": "3", "fourth": "4", "fifth": "5", "sixth": "6", "seventh": "7",
        "eighth": "8", "ninth": "9", "tenth": "10", "twelfth": "12", "twentieth": "20", "thirtieth": "30",
    ]
    private static let glue: Set<String> = ["a", "an", "the", "and", "to", "of", "is", "that", "i", "it"]
    private static let negations: Set<String> = [
        "not", "never", "don't", "doesn't", "didn't", "can't", "cannot", "won't", "isn't", "aren't", "wasn't",
        "shouldn't", "wouldn't", "couldn't", "without",
    ]
    private static let correctionCues = [
        "no wait", "wait no", "i mean", "actually", "sorry", "scratch that", "or rather", "make that", "never mind",
    ]

    public static func tokens(_ s: String) -> [String] {
        let flat = s.lowercased().replacingOccurrences(of: "’", with: "'")
        let words = flat.split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
        // "Third", "3rd" and "3" are the same thing said.
        return words.map { w in
            digits[w] ?? (w.first?.isNumber == true ? w.replacing(#"^(\d+)(?:st|nd|rd|th)$"#, "$1") : w)
        }
    }

    public static func hasCorrectionCue(_ s: String) -> Bool {
        let flat = " " + tokens(s).joined(separator: " ") + " "
        return correctionCues.contains { flat.contains(" \($0) ") }
    }

    public static func check(original: String, candidate: String) -> Verdict {
        let a = tokens(original), b = tokens(candidate)
        guard !b.isEmpty else { return .reject("empty") }
        guard candidate.contains("```") == original.contains("```") else { return .reject("code block") }

        let spoken = Set(a)
        let novel = b.filter { !spoken.contains($0) && !glue.contains($0) }
        if novel.contains(where: { $0.contains(where: \.isNumber) }) { return .reject("new number") }
        if Double(novel.count) > max(1, Double(b.count) * 0.06) { return .reject("new words") }

        let corrected = hasCorrectionCue(original)
        // A correction can discard most of a short sentence, but not most of a long one.
        let floor = !corrected ? 0.7 : a.count <= 20 ? 0.25 : 0.5
        if Double(b.count) < Double(a.count) * floor { return .reject("too much removed") }
        if b.count > a.count + 3 { return .reject("longer") }

        // Order: nearly every kept word has to line up with the original sequence.
        if Double(commonSubsequence(a, b)) < Double(b.count) * 0.85 { return .reject("reordered") }

        if !corrected {
            let before = a.filter(negations.contains).count, after = b.filter(negations.contains).count
            if before != after { return .reject("negation changed") }
        }
        return .accept
    }

    static func commonSubsequence(_ a: [String], _ b: [String]) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var row = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var diagonal = 0
            for j in 1...b.count {
                let up = row[j]
                row[j] = x == b[j - 1] ? diagonal + 1 : max(up, row[j - 1])
                diagonal = up
            }
        }
        return row[b.count]
    }
}

import Foundation

/// Spots spelling fixes the user makes after a dictation, so the word can join the dictionary.
public enum WordLearner {
    public struct Fix: Equatable, Sendable {
        public let heard: String
        public let corrected: String
    }

    /// Compares inserted text with the same field later. Only swaps that sound alike count, word for word or
    /// a few words for one ("cube control" for "kubectl"). Rewording, additions and deletions are ignored.
    public static func fixes(inserted: String, field: String) -> [Fix] {
        let a = words(inserted), all = words(field)
        guard a.count >= 2, let b = bestWindow(a, in: all) else { return [] }
        var found: [Fix] = []
        for (x, y) in joined(align(a, b)) {
            guard x != y else { continue }
            guard y.count >= 3, y.contains(where: \.isLetter), !y.contains("@"), !y.contains("/") else { continue }
            let lx = x.lowercased(), ly = y.lowercased()
            if lx == ly {
                // Case-only fixes matter for names inside a word ("github" -> "GitHub").
                guard y.dropFirst().contains(where: \.isUppercase) else { continue }
            } else if similarity(lx, ly) < 0.5 {
                continue
            }
            found.append(Fix(heard: x, corrected: y))
        }
        // Many swaps at once means the sentence was rewritten.
        return found.count <= 2 ? found : []
    }

    /// Pairs of words, with neighbours put together where one side has more words than the other.
    private static func joined(_ pairs: [(String?, String?)]) -> [(String, String)] {
        func alike(_ x: String, _ y: String) -> Double {
            func flat(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace } }
            return similarity(flat(x), flat(y))
        }
        var out: [(String, String)] = []
        for run in pairs.split(whereSeparator: { $0.0 == $0.1 }) {
            let single = run.compactMap { p in p.0.flatMap { x in p.1.map { (x, $0) } } }
            let x = run.compactMap(\.0), y = run.compactMap(\.1)
            let phrase = (x.joined(separator: " "), y.joined(separator: " "))
            if x.count != y.count, 1...3 ~= x.count, 1...3 ~= y.count, alike(phrase.0, phrase.1) > (single.map { alike($0.0, $0.1) }.max() ?? 0) {
                out.append(phrase)
            } else { out += single }
        }
        return out
    }

    /// Whether two ordinary words were mixed up by ear. "Files" for "file" or "walked" for "walk" is a change of mind.
    static func soundsLikeAMistake(_ heard: String, _ meant: String) -> Bool {
        let a = heard.lowercased(), b = meant.lowercased(), same = zip(a, b).prefix { $0 == $1 }.count
        let endings: Set<String> = ["", "s", "es", "d", "ed", "r", "er", "ing", "ly", "n", "y", "'s"]
        if same >= 2, endings.contains(String(a.dropFirst(same))), endings.contains(String(b.dropFirst(same))) { return false }
        return Sound.similarity(Sound.key(a), Sound.key(b)) >= 0.6
    }

    static func words(_ s: String) -> [String] {
        s.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
    }

    private static func bestWindow(_ a: [String], in all: [String]) -> [String]? {
        guard !all.isEmpty else { return nil }
        let n = a.count
        if all.count <= n { return score(a, all) >= 0.5 ? all : nil }
        // Long documents: the insertion is near the end or near the cursor, so cap the scan.
        let pool = all.count > 4000 ? Array(all.suffix(4000)) : all
        let target = Set(a.map { $0.lowercased() })
        var best = 0, at = 0
        var hits = pool.prefix(n).filter { target.contains($0.lowercased()) }.count
        best = hits
        if pool.count > n {
            for i in n..<pool.count {
                if target.contains(pool[i].lowercased()) { hits += 1 }
                if target.contains(pool[i - n].lowercased()) { hits -= 1 }
                if hits > best { best = hits; at = i - n + 1 }
            }
        }
        guard Double(best) >= Double(n) * 0.5 else { return nil }
        return Array(pool[at..<min(pool.count, at + n)])
    }

    private static func score(_ a: [String], _ b: [String]) -> Double {
        let s = Set(b.map { $0.lowercased() })
        return Double(a.filter { s.contains($0.lowercased()) }.count) / Double(a.count)
    }

    /// Word alignment by edit distance. `nil` marks an insertion or deletion.
    static func align(_ a: [String], _ b: [String]) -> [(String?, String?)] {
        let n = a.count, m = b.count
        var d = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { d[i][0] = Double(i) }
        for j in 0...m { d[0][j] = Double(j) }
        func cost(_ i: Int, _ j: Int) -> Double {
            if a[i] == b[j] { return 0 }
            return 1.5 - similarity(a[i].lowercased(), b[j].lowercased())
        }
        if n > 0, m > 0 {
            for i in 1...n { for j in 1...m {
                d[i][j] = min(d[i - 1][j - 1] + cost(i - 1, j - 1), d[i - 1][j] + 1, d[i][j - 1] + 1)
            } }
        }
        var i = n, j = m
        var out: [(String?, String?)] = []
        while i > 0 || j > 0 {
            if i > 0, j > 0, abs(d[i][j] - d[i - 1][j - 1] - cost(i - 1, j - 1)) < 1e-9 {
                out.append((a[i - 1], b[j - 1])); i -= 1; j -= 1
            } else if i > 0, abs(d[i][j] - d[i - 1][j] - 1) < 1e-9 {
                out.append((a[i - 1], nil)); i -= 1
            } else {
                out.append((nil, b[j - 1])); j -= 1
            }
        }
        return out.reversed()
    }

    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var row = Array(0...y.count)
        for i in 0..<x.count {
            var prev = row[0]
            row[0] = i + 1
            for j in 0..<y.count {
                let cur = row[j + 1]
                row[j + 1] = min(prev + (x[i] == y[j] ? 0 : 1), row[j] + 1, cur + 1)
                prev = cur
            }
        }
        return 1 - Double(row[y.count]) / Double(max(x.count, y.count))
    }
}

/// Follows a text field after a dictation and says when a correction is finished.
public struct EditWatch {
    public enum Event: Equatable, Sendable {
        case learn(WordLearner.Fix)
        /// A correction that was itself corrected.
        case forget(WordLearner.Fix)
    }

    private let inserted: String
    private var last: String?
    private var still = 0
    private var known: [WordLearner.Fix] = []
    /// So many equal looks in a row mean that nobody is typing.
    static let calm = 3

    public init(inserted: String) { self.inserted = inserted }

    /// Call with the text of the field at regular intervals.
    public mutating func see(_ field: String) -> [Event] {
        still = field == last ? still + 1 : 0
        last = field
        return still == Self.calm ? settle() : []
    }

    /// Call when the field can no longer be watched, for example because the text was sent.
    public mutating func finish() -> [Event] { settle() }

    private mutating func settle() -> [Event] {
        guard let last else { return [] }
        let now = WordLearner.fixes(inserted: inserted, field: last)
        // An empty list can also mean that the text was sent and something else is being typed.
        let undone = known.filter { old in now.contains { $0.heard == old.heard && $0 != old } || now.isEmpty && last.contains(inserted) }
        let new = now.filter { !known.contains($0) }
        known = known.filter { !undone.contains($0) } + new
        return undone.map(Event.forget) + new.map(Event.learn)
    }
}

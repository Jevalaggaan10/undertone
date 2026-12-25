import Foundation

/// Spots spelling fixes the user makes after a dictation, so the word can join the dictionary.
public enum WordLearner {
    public struct Fix: Equatable, Sendable {
        public let heard: String
        public let corrected: String
    }

    /// Compares inserted text with the same field later. Only one-for-one word swaps that sound
    /// alike count; rewording, additions and deletions are ignored.
    public static func fixes(inserted: String, field: String) -> [Fix] {
        let a = words(inserted), all = words(field)
        guard a.count >= 2, let b = bestWindow(a, in: all) else { return [] }
        var found: [Fix] = []
        for (x, y) in align(a, b) {
            guard let x, let y, x != y else { continue }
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

import Foundation

public struct SpokenWord: Sendable, Equatable {
    public var text: String
    public var start: Double
    public var end: Double
    public init(text: String, start: Double, end: Double) { self.text = text; self.start = start; self.end = end }
}

/// Accounts for every word that was said: kept, changed or left out, and when it was spoken.
public struct Receipt: Sendable, Equatable {
    public enum Fate: Sendable, Equatable { case kept, removed, changed(String) }
    public struct Line: Sendable, Equatable, Identifiable {
        public var id: Int
        public var word: SpokenWord
        public var fate: Fate
    }

    public var lines: [Line]
    public var removed: Int { lines.filter { $0.fate == .removed }.count }
    public var changed: Int { lines.filter { if case .changed = $0.fate { return true }; return false }.count }

    public init(said: [SpokenWord], typed: String) {
        let written = typed.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.range(of: #"^(?:\d+\.|-)$"#, options: .regularExpression) == nil }
        func key(_ s: String) -> String { CleanupGuard.tokens(s).joined() }
        let a = said.map { key($0.text) }, b = written.map(key)
        // Longest common run of words.
        var d = [[Int32]](repeating: [Int32](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                d[i][j] = a[i] == b[j] ? d[i + 1][j + 1] + 1 : max(d[i + 1][j], d[i][j + 1])
            }
        }
        var fates: [Fate] = [], i = 0, j = 0
        while i < a.count {
            if j < b.count, a[i] == b[j] { fates.append(.kept); i += 1; j += 1; continue }
            // A gap: some spoken words on one side, some written ones on the other.
            var i2 = i, j2 = j
            while i2 < a.count || j2 < b.count {
                if i2 < a.count, j2 < b.count, a[i2] == b[j2] { break }
                if j2 >= b.count || (i2 < a.count && d[i2 + 1][j2] >= d[i2][j2 + 1]) { i2 += 1 } else { j2 += 1 }
            }
            let new = written[j..<j2].joined(separator: " ")
            // The replacement belongs to the last spoken words of the gap: "twenty five dollars" to "$25".
            for k in i..<i2 { fates.append(!new.isEmpty && k == i2 - 1 ? .changed(new) : .removed) }
            i = i2; j = j2
        }
        lines = zip(said, fates).enumerated().map { Line(id: $0.offset, word: $0.element.0, fate: $0.element.1) }
    }
}

import Foundation

/// Pulls near misses towards the user's dictionary: "Quen" becomes "Qwen", "Unizaland" becomes "Uni Saarland".
/// Words are compared by sound as well as by letters, because that is how a speech model gets a name wrong.
enum Spelling {
    private struct Name {
        let text: String, letters: [UInt8], sound: [UInt8], size: Int
    }

    /// The word without punctuation around it or a possessive ending.
    private static func core(_ token: String) -> String {
        let w = token.trimmingCharacters(in: .punctuationCharacters)
        return w.hasSuffix("'s") || w.hasSuffix("’s") ? String(w.dropLast(2)) : w
    }

    /// `strict` is for text whose real words cannot be told apart from misheard ones. `decided` are words that were
    /// already weighed against their sentence and left as they are.
    static func fix(_ s: String, words: [String], decided: [String] = [], strict: Bool = false, isRealWord: (@MainActor @Sendable (String) -> Bool)?) async -> String {
        guard let isRealWord, !words.isEmpty else { return s }
        let names = words.map {
            Name(text: $0, letters: Array($0.lowercased().filter { !$0.isWhitespace }.utf8), sound: Sound.key($0), size: $0.split(separator: " ").count)
        }.filter { n in n.letters.count >= 4 && n.text.allSatisfy { $0.isLetter || $0.isWhitespace } }
        guard let longest = names.map(\.size).max() else { return s }
        var tokens = s.components(separatedBy: " ")
        // Words that already are a dictionary name. Another name must not take them.
        var settled = Set<Int>()
        let bare = tokens.map(core)
        for name in names where name.size <= tokens.count {
            for i in 0...(tokens.count - name.size) where bare[i..<(i + name.size)].joined(separator: " ").lowercased() == name.text.lowercased() {
                settled.formUnion(i..<(i + name.size))
            }
        }
        for phrase in decided.map({ $0.lowercased().split(separator: " ").map(String.init) }) where !phrase.isEmpty && phrase.count <= tokens.count {
            for i in 0...(tokens.count - phrase.count) where zip(bare[i...], phrase).allSatisfy({ $0.lowercased() == $1 }) { settled.formUnion(i..<(i + phrase.count)) }
        }
        var known: [String: Bool] = [:]
        func isReal(_ w: String) async -> Bool {
            if let k = known[w] { return k }
            let r = await isRealWord(w)
            known[w] = r
            return r
        }
        var found: [(score: Double, name: Name, at: Int, n: Int)] = []
        for n in 1...(longest + 1) where n <= tokens.count {
            // One spoken name is often heard as two words, and the other way round.
            let fitting = names.filter { abs($0.size - n) <= 1 }
            guard !fitting.isEmpty else { continue }
            for i in 0...(tokens.count - n) where settled.isDisjoint(with: i..<(i + n)) {
                let slice = bare[i..<(i + n)], heard = slice.joined().lowercased()
                // A name does not run across a comma or a full stop.
                guard !slice.contains(""), !tokens[i..<(i + n - 1)].contains(where: { $0.last?.isPunctuation == true }),
                    !heard.contains(where: \.isNumber)
                else { continue }
                let letters = Array(heard.utf8), sound = Sound.key(heard)
                let before = i > 0 && tokens[i - 1].last?.isLetter == true ? Sound.key(tokens[i - 1]).last : nil
                for name in fitting where abs(letters.count - name.letters.count) <= 4 {
                    // More words than the name has need a closer match, or a neighbour gets swallowed.
                    let alike = Sound.similarity(sound, name.sound, after: before)
                    let close = strict ? 0 : Sound.spelledAlike(letters, name.letters)
                    let near = close >= (letters.first == name.letters.first ? 0.72 : 0.84)
                    guard near || alike >= (strict ? 0.9 : n > name.size ? 0.88 : 0.8) else { continue }
                    var real = true, famous = true
                    for w in slice {
                        let plain = await isReal(w.lowercased())
                        real = real && plain
                        if !plain { let asWritten = await isReal(w); famous = famous && asWritten }
                    }
                    // Real words only give way when they sound the same: "tail scale" for "Tailscale".
                    // Names macOS knows, like Hawaii or Zealand, need to be close as well, most of all on their own.
                    if real ? alike >= 0.95 && name.sound.count >= 5 : !famous || alike >= (n == 1 ? 0.9 : 0.845) {
                        found.append((max(alike, close), name, i, n))
                    }
                }
            }
        }
        // The best matches win where two overlap.
        var chosen: [(name: Name, at: Int, n: Int)] = []
        for f in found.sorted(by: { ($0.score, -$0.n) > ($1.score, -$1.n) }) where settled.isDisjoint(with: f.at..<(f.at + f.n)) {
            settled.formUnion(f.at..<(f.at + f.n))
            chosen.append((f.name, f.at, f.n))
        }
        // From the end, so earlier positions stay valid.
        for c in chosen.sorted(by: { $0.at > $1.at }) {
            let first = tokens[c.at], last = tokens[c.at + c.n - 1]
            let head = String(first.prefix { $0.isPunctuation })
            // Keeps what followed the name: "Unizaland's." becomes "Uni Saarland's."
            let tail = last.range(of: core(last)).map { String(last[$0.upperBound...]) } ?? ""
            tokens.replaceSubrange(c.at..<(c.at + c.n), with: [head + c.name.text + tail])
        }
        return tokens.joined(separator: " ")
    }
}

/// A rough idea of how a word sounds, across English and German spelling.
enum Sound {
    private static let rules: [([UInt8], [UInt8])] = [
        ("tsch", "$"), ("sch", "$"), ("tch", "$"), ("sh", "$"), ("ph", "f"), ("gh", "g"), ("ck", "k"), ("qu", "kv"), ("th", "t"),
        ("ce", "se"), ("ci", "si"), ("cy", "si"), ("ch", "k"), ("ee", "i"), ("ie", "i"), ("oo", "u"),
        ("x", "ks"), ("z", "s"), ("c", "k"), ("q", "k"), ("w", "v"), ("y", "i"), ("j", "i"),
    ].map { (Array($0.0.utf8), Array($0.1.utf8)) }
    private static let vowel: [Bool] = (0..<128).map { "aeiou".utf8.contains(UInt8($0)) }
    private static let r = UInt8(ascii: "r"), h = UInt8(ascii: "h")
    private static let pairs: Set<UInt16> = Set(["bp", "dt", "gk", "fv", "s$", "mn"].flatMap { p -> [UInt16] in
        let a = UInt16(p.utf8.first!), b = UInt16(p.utf8.last!)
        return [a << 8 | b, b << 8 | a]
    })

    static func key(_ s: String) -> [UInt8] {
        let lower = s.lowercased()
        let folded = lower.utf8.allSatisfy { $0 < 128 } ? lower : lower.replacingOccurrences(of: "ß", with: "s").folding(options: .diacriticInsensitive, locale: nil)
        var t = folded.utf8.filter { $0 >= 97 && $0 <= 122 }
        if t.first == UInt8(ascii: "x") { t[0] = UInt8(ascii: "s") }
        var c: [UInt8] = [], i = 0
        while i < t.count {
            if let (from, to) = rules.first(where: { t[i...].starts(with: $0.0) }) {
                // "ce" only changes the c; the vowel is read again.
                if from.count == 2, to.count == 2, from[1] == to[1] { c.append(to[0]); i += 1 } else { c += to; i += from.count }
            } else { c.append(t[i]); i += 1 }
        }
        var out: [UInt8] = []
        for (i, x) in c.enumerated() {
            // An r or h that only lengthens the vowel before it is easy to miss.
            if x == r || x == h, let p = out.last, vowel[Int(p)], i + 1 >= c.count || !vowel[Int(c[i + 1])] { continue }
            if out.last != x { out.append(x) }
        }
        return out
    }

    /// `after` is the last sound of the word before. "from Uni" runs together and is heard as "from Muni".
    static func similarity(_ heard: [UInt8], _ wanted: [UInt8], after: UInt8? = nil) -> Double {
        guard heard.count >= 3, wanted.count >= 3 else { return 0 }
        func cost(_ x: UInt8, _ y: UInt8) -> Double {
            if vowel[Int(x)], vowel[Int(y)] { return 0.5 }
            return pairs.contains(UInt16(x) << 8 | UInt16(y)) ? 0.4 : 1
        }
        let whole = compare(heard[...], wanted, gap: { vowel[Int($0)] ? 0.5 : 1 }, swap: cost)
        guard let after, heard.first == after, wanted.first != after, heard.count > 4 else { return whole }
        return max(whole, compare(heard.dropFirst(), wanted, gap: { vowel[Int($0)] ? 0.5 : 1 }, swap: cost))
    }

    static func spelledAlike(_ a: [UInt8], _ b: [UInt8]) -> Double {
        compare(a[...], b, gap: { _ in 1 }, swap: { _, _ in 1 })
    }

    /// 1 when equal, 0 when nothing matches. Weighted edit distance.
    private static func compare(_ a: ArraySlice<UInt8>, _ b: [UInt8], gap: (UInt8) -> Double, swap: (UInt8, UInt8) -> Double) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return withUnsafeTemporaryAllocation(of: Double.self, capacity: b.count + 1) { row in
            row.initializeElement(at: 0, to: 0)
            for j in b.indices { row.initializeElement(at: j + 1, to: row[j] + gap(b[j])) }
            for x in a {
                var diagonal = row[0]
                let g = gap(x)
                row[0] += g
                for j in b.indices {
                    let up = row[j + 1]
                    row[j + 1] = min(diagonal + (x == b[j] ? 0 : swap(x, b[j])), row[j] + gap(b[j]), up + g)
                    diagonal = up
                }
            }
            return 1 - row[b.count] / Double(max(a.count, b.count))
        }
    }
}

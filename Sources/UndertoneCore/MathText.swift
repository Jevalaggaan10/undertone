import Foundation

/// Finds formulas in ordinary talk and writes them as formulas: "n plus 1 to the power of 2n" becomes (n + 1)²ⁿ.
///
/// Only where there is one clear way to read them. Everything else keeps the words that were said, because a wrong
/// formula is worse than none.
struct MathText {
    struct Found {
        var words: Range<Int>, formula: MathExpr
        /// How much odder the next different reading is.
        var margin: Double
        /// "The top is …, the bottom is …", told as a picture.
        var isPicture = false
    }

    /// Readings closer together than this are left as words. Chosen on 123 formulas of the Speech2Latex set.
    static let clear = 1.2

    private static let after: Set<String> = [
        "and", "or", "then", "else", "but", "if", "because", "right", "so", "for", "is", "in", "with", "as", "when", "where", "that", "which", "not", "to", "just",
    ]
    private static let nouns: Set<String> = ["in", "to", "of", "square", "half", "hundred", "power", "product", "limit", "root", "sum", "thousand"]

    /// "a" and "I" are mostly not variables.
    private func isWord(_ w: [MathWord], _ t: [[MathToken]?], _ i: Int) -> Bool {
        let b = w[i].bare
        guard b == "a" || b == "i", !(w[i].text.last.map { ",.?!;:".contains($0) } ?? false), i + 1 < w.count else { return false }
        if isBase(w, t, i) { return false }
        let next = w[i + 1].bare
        // "From a to the n-th element"
        if b == "a", next == "to", case .sup? = t[i + 1]?.first?.kind { return true }
        if MathWords.phrases[next] != nil, !Self.nouns.contains(next) { return false }
        // "4 a c"
        if b == "a", next.count == 1, next != "i", next.first!.isLetter, i > 0, MathLexer.tokens([w[i - 1]])[0]?.isEmpty == false { return false }
        return !Self.after.contains(next) || w[i].text == "I" || i == 0 || MathLexer.tokens([w[i - 1]])[0] == nil
    }

    /// Whether the "a" at `i` is raised to a power. "a to the power of n" can only be that. "A power of n" can also be a
    /// thing ("8 is a power of 2"), so there it has to stand alone or next to an operator.
    private func isBase(_ w: [MathWord], _ t: [[MathToken]?], _ i: Int) -> Bool {
        guard let p = t[i + 1]?.first else { return false }
        let said = w[p.words].map(\.bare), isTo = said[0] == "to" || said[0] == "raised"
        var end = p.words.upperBound, letter = false
        switch p.kind {
        case .sup: guard isTo else { return false }
        case .pow:
            guard !w[end - 1].stops, end < w.count, var e = t[end]?.first else { return false }
            switch e.kind {
            case .infix("-"), .neg:
                guard e.words.upperBound < w.count, let n = t[e.words.upperBound]?.first else { return false }
                e = n
            default: break
            }
            switch e.kind {
            case .atom(.num): break
            case .atom, .open: letter = true
            default: return false
            }
            end = e.words.upperBound
        default: return false
        }
        if isTo, said.contains("power") { return true }
        guard w[i].bare == "a" else { return false }
        func joins(_ k: Int) -> Bool {
            guard w.indices.contains(k), let x = t[k]?.first else { return false }
            switch x.kind { case .infix("∈"): return false; case .infix, .frac, .next: return true; default: return false }
        }
        let ends = end >= w.count || w[end - 1].stops
        if isTo {
            // "From a to the second one" is a way, not a power.
            return !w[max(0, i - 3)..<i].contains { $0.bare == "from" } && (ends || joins(end) || Self.after.contains(w[end].bare))
        }
        let starts = i == 0 || w[i - 1].stops
        // The operator before it may be several words long.
        var before = i - 1
        while before > 0, t[before]?.isEmpty == true { before -= 1 }
        // "x equals a power of 2" says what kind of number x is.
        if !starts, joins(before), case .infix(let o)? = t[before]?.first?.kind, !["+", "-", "±", "·", "×"].contains(o), !letter { return false }
        return (starts || joins(before)) && (joins(end) || (ends && (letter || !starts)))
    }

    /// Whether something that can be read as a formula was meant as one.
    private func isMeant(_ e: MathExpr, _ said: Set<String>) -> Bool {
        let all = e.all, names = Set(all.compactMap { x -> String? in if case .sym(let s) = x { return s }; return nil })
        let strong = all.contains { x in
            switch x {
            case .pow, .root, .big, .abs, .sub, .post: return true
            case .call(let f, _): return !["max", "min", "mod", "log"].contains(f)
            case .infix(let o, _, _): return ["≤", "≥", "<", ">", "=", "≠", "±", "≈", "⊂", "→"].contains(o)
            default: return false
            }
        }
        // "K in 2003" and "Vitamin C 5" only look like one.
        if all.contains(where: { x in
            switch x { case .infix("∈", _, .num), .infix("", .num, .num), .infix("", .sym, .num): return true; default: return false }
        }) { return false }
        if names.isEmpty {
            return strong && !said.contains("square") && all.contains { x in
                switch x { case .infix("+", _, _), .infix("-", _, _), .infix("=", _, _), .infix("·", _, _), .pow, .root: return true; default: return false }
            }
        }
        if names.isSubset(of: ["a", "i", "d"]), !strong { return false }
        return strong || all.contains { x in switch x { case .infix(let o, _, _): return !o.isEmpty; case .frac, .apply: return true; default: return false } }
    }

    private func margin(_ r: [MathParser.Read]) -> Double {
        guard let best = r.first else { return 0 }
        return (r.dropFirst().first { !$0.e.isSame(as: best.e) }?.cost ?? 99) - best.cost
    }

    // MARK: Echoes

    /// Factors that can only be read one way show how the doubtful ones nearby are meant.
    private func lessons(_ w: [MathWord], _ tokens: [[MathToken]?]) -> Set<MathExpr> {
        var out = Set<MathExpr>(), part: [MathToken] = []
        func end() {
            defer { part = [] }
            guard part.count > 2, part.count < 14 else { return }
            let r = MathParser(t: part, known: [], spokenIndex: false).parse()
            guard let best = r.first, margin(r) > Self.clear else { return }
            for x in best.e.all {
                guard case .pow(let a, _) = x else { continue }
                out.insert(x)
                if case .infix("+", .sym(let v), .num) = a { out.insert(MathParser.shape(v)) }
            }
        }
        for i in w.indices {
            guard let t = tokens[i] else { end(); continue }
            for x in t { switch x.kind { case .frac, .next, .infix("·"), .infix("="): end(); default: part.append(x) } }
            if w[i].text.count > 1, ",.?!;:".contains(w[i].text.last!) { end() }
        }
        end()
        return out
    }

    // MARK: Finding

    private func find(_ w: [MathWord], _ tokens: [[MathToken]?], _ known: Set<MathExpr>) -> [Found] {
        var out: [Found] = [], i = 0
        while i < w.count {
            guard tokens[i] != nil else { i += 1; continue }
            var j = i
            while j < w.count, tokens[j] != nil { j += 1; if w[j - 1].stops { break } }
            let run = (i..<j).flatMap { tokens[$0]! }
            var from = 0
            while from < run.count {
                let part = Array(run[from..<min(run.count, from + 44)])
                guard let f = longest(part, w, known) else { break }
                out.append(f)
                from = run.firstIndex { $0.words.lowerBound >= f.words.upperBound } ?? run.count
            }
            i = j
        }
        return out
    }

    private func longest(_ part: [MathToken], _ w: [MathWord], _ known: Set<MathExpr>) -> Found? {
        guard part.count > 1 else { return nil }
        let table = MathParser(t: part, known: known, spokenIndex: false).table()
        for size in stride(from: part.count, to: 1, by: -1) {
            for a in 0...(part.count - size) {
                let r = table[a][a + size]
                guard let best = r.first, best.cost < 4.5 else { continue }
                // A comma ends a formula, unless it is inside brackets.
                let commas = (a..<(a + size - 1)).contains { k in
                    // Nor does one right before an operator: "minus b, plus or minus the root of c, all over 2a".
                    switch part[k + 1].kind {
                    case .frac(true), .next, .infix("+"), .infix("-"), .infix("±"): return false
                    default: break
                    }
                    return w[part[k].words.upperBound - 1].text.last == ","
                }
                if commas, !best.e.all.contains(where: { x in switch x { case .group, .apply: return true; default: return false } }) { continue }
                let words = part[a].words.lowerBound..<part[a + size - 1].words.upperBound
                guard isMeant(best.e, Set(w[words].map(\.bare))) else { continue }
                return Found(words: words, formula: best.e, margin: margin(r))
            }
        }
        return nil
    }

    // MARK: Pictures

    private static let up: Set<String> = ["up", "upwards", "upward", "top", "numerator", "above"]
    private static let down: Set<String> = ["bottom", "down", "downwards", "below", "denominator", "underneath"]
    private static let having: Set<String> = [
        "i", "have", "we", "you", "is", "it's", "got", "there's", "there", "a", "had", "get", "the", "in", "at", "on", "and", "then", "has", "um", "uh",
    ]

    /// "The top is 4, and the bottom is k plus 7" is a fraction told as a picture.
    private func picture(_ w: [MathWord], _ known: Set<MathExpr>) -> Found? {
        guard let below = w.lastIndex(where: { Self.down.contains($0.bare) }), let above = w[..<below].lastIndex(where: { Self.up.contains($0.bare) }) else { return nil }
        var a = above + 1, b = below, c = below + 1, start = above
        while a < b, Self.having.contains(w[a].bare) { a += 1 }
        while b > a, Self.having.contains(w[b - 1].bare) { b -= 1 }
        while c < w.count, Self.having.contains(w[c].bare) { c += 1 }
        var end = c
        while end < w.count, !w[end].stops { end += 1 }
        end = min(w.count, end + 1)
        while start > 0, !w[start - 1].stops, Self.up.contains(w[start - 1].bare) || ["the", "on", "at"].contains(w[start - 1].bare) { start -= 1 }
        func read(_ r: Range<Int>) -> (MathExpr, Double)? {
            let said = w[r].filter { !["and", "then", "um", "uh"].contains($0.bare) }, t = MathLexer.tokens(said)
            guard !said.isEmpty, !t.contains(where: { $0 == nil }) else { return nil }
            let reads = MathParser(t: t.flatMap { $0! }, known: known).parse()
            return reads.first.map { ($0.e, margin(reads)) }
        }
        guard a < b, c < end, let x = read(a..<b), let y = read(c..<end) else { return nil }
        // Where one half is clear and shows how the other is meant, less proof will do.
        let taught = !known.isEmpty && max(x.1, y.1) >= Self.clear
        return Found(words: start..<end, formula: .frac(x.0, y.0), margin: min(x.1, y.1) + (taught ? 1.15 : 0), isPicture: true)
    }

    // MARK: Writing

    /// `text` with a stand-in for every clear formula, and what the stand-ins are for. The rest of the clean-up then
    /// cannot change a formula. `gaps` holds the silence before each word.
    func replace(_ text: String, gaps: [Double] = []) -> (text: String, formulas: [(standIn: String, formula: MathExpr)]) {
        var w = MathLexer.words(text, gaps: gaps)
        var tokens = MathLexer.tokens(w)
        for i in w.indices where tokens[i]?.count == 1 && isWord(w, tokens, i) { tokens[i] = nil }
        guard tokens.contains(where: { $0?.isEmpty == false }) else { return (text, []) }
        lowerFirst(&w, &tokens)
        let known = lessons(w, tokens)
        var found = find(w, tokens, known)
        if let p = picture(w, known) {
            found.removeAll { $0.words.overlaps(p.words) }
            found.append(p)
            found.sort { $0.words.lowerBound < $1.words.lowerBound }
        }
        found.removeAll { $0.margin < Self.clear }
        guard !found.isEmpty else { return (text, []) }
        // Words are put back with the spacing the symbols had.
        var out: [String] = [], at = 0, formulas: [(String, MathExpr)] = []
        for f in found {
            out += w[at..<f.words.lowerBound].map(\.text)
            let last = w[f.words.upperBound - 1].text
            let marks = last.count > 1 ? String(last.reversed().prefix { ".,?!;:".contains($0) }.reversed()) : ""
            let name = Self.standIn(formulas.count)
            formulas.append((name, Self.small(f.formula)))
            out.append((f.isPicture ? "I have " : "") + name + marks)
            at = f.words.upperBound
        }
        out += w[at...].map(\.text)
        return (out.joined(separator: " "), formulas)
    }

    /// Speech models like to write "4AC". With an x, y or n among them, and nothing small, the letters are meant small.
    static func small(_ e: MathExpr) -> MathExpr {
        let names = e.all.compactMap { x -> String? in if case .sym(let s) = x, s.count == 1 { return s }; return nil }
        guard names.contains(where: { "XYZNK".contains($0) }), names.allSatisfy({ $0 == $0.uppercased() }) else { return e }
        return e.renamed { $0.count == 1 ? $0.lowercased() : $0 }
    }

    /// Looks like a name, so that nothing wants to correct it.
    static func standIn(_ n: Int) -> String { "Formula" + String(UnicodeScalar(UInt8(65 + n % 26))) + (n >= 26 ? "X" : "") }

    /// "X squared equals 4" starts a sentence, which is why the x is a capital.
    private func lowerFirst(_ w: inout [MathWord], _ tokens: inout [[MathToken]?]) {
        for i in w.indices where i == 0 || w[i - 1].stops {
            guard w[i].text.count == 1, w[i].text.first!.isUppercase, tokens[i]?.count == 1, i + 1 < w.count else { continue }
            let others = w[(i + 1)...].prefix { !$0.stops }.contains { $0.text.trimmingCharacters(in: .punctuationCharacters).count == 1 && $0.text.first!.isUppercase && $0.text != "I" }
            // F = ma and E = mc² keep theirs.
            var raised = false
            if case .pow? = tokens[i + 1]?.first?.kind { raised = true }
            guard !others, raised || "XYZWNMKIJTUVRSPQGH".contains(w[i].text) || w[i + 1].bare == "of" else { continue }
            tokens[i]![0].kind = .atom(.sym(w[i].text.lowercased()))
        }
    }

    /// Whether knowing where someone paused could change how `text` is read.
    static func needsPauses(_ text: String) -> Bool {
        let t = MathLexer.tokens(MathLexer.words(text)).compactMap { $0 }.flatMap { $0 }
        var sum = false, tight = false
        for x in t {
            switch x.kind {
            case .infix("+"), .infix("-"), .infix("±"): sum = true
            case .infix("·"), .next, .frac, .pow, .sup, .root: tight = true
            default: break
            }
        }
        return sum && tight
    }
}

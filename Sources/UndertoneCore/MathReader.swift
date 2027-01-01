import Foundation

/// One spoken piece of a formula.
struct MathToken {
    enum Kind { case atom(MathExpr), infix(String), frac(Bool), pow, sub, post(String), sup(MathExpr, Bool), neg, root(MathExpr?), fn(String), open, close, big(String), from, to, of, abs, accent(String), comma, half(MathExpr), quantity
        /// "And then multiplied by": times, but never inside what came before.
        case next
    }
    var kind: Kind, words: Range<Int>
    /// Silence before it, in seconds.
    var gap: Double
}

/// What people say for the parts of a formula.
enum MathWords {
    static let greek = ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu", "nu", "xi", "pi", "rho", "sigma", "tau", "phi", "chi", "psi", "omega"]
    static let numbers = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "twenty": "20", "hundred": "100", "a hundred": "100", "thousand": "1000"]
    static let functions = ["sine": "sin", "sin": "sin", "cosine": "cos", "cos": "cos", "tangent": "tan", "tan": "tan", "log": "log", "ln": "ln", "natural log": "ln", "det": "det", "max": "max", "min": "min", "exp": "exp", "arctan": "arctan", "arcsin": "arcsin", "arccos": "arccos", "secant": "sec", "cotangent": "cot", "sinh": "sinh", "cosh": "cosh", "tanh": "tanh", "gcd": "gcd", "mod": "mod"]
    static let phrases: [String: MathToken.Kind] = {
        var t: [String: MathToken.Kind] = [:]
        func put(_ s: String, _ k: MathToken.Kind) { for p in s.split(separator: ",") { t[p.trimmingCharacters(in: .whitespaces)] = k } }
        put("plus, +", .infix("+")); put("minus, -, −", .infix("-")); put("plus or minus, plus minus, ±", .infix("±"))
        put("times, multiplied by, multiplied with, dot, ·, *", .infix("·")); put("cross, ×", .infix("×")); put("and then multiplied with, and then multiplied by, and then times, then multiplied by, then multiplied with, then times", .next)
        put("over, divided by, /, and then divided by", .frac(false)); put("all over, all divided by, the whole thing over, whole thing divided by, everything over", .frac(true))
        put("to the power of, to the power, power of, power, raised to the power of, raised to the power, raised to the, raised to, to the, superscript, ^, to power", .pow)
        put("sub, subscript, _", .sub)
        put("squared, square", .sup(.num("2"), false)); put("cubed", .sup(.num("3"), false)); put("all squared, the whole thing squared, whole squared, the whole squared", .sup(.num("2"), true)); put("all cubed", .sup(.num("3"), true))
        for (w, n) in [("fourth", "4"), ("fifth", "5"), ("sixth", "6"), ("nth", "n"), ("kth", "k"), ("n-th", "n"), ("tenth", "10"), ("third", "3"), ("second", "2")] {
            let e: MathExpr = n.first!.isNumber ? .num(n) : .sym(n)
            put("to the \(w), to the \(w) power, raised to the \(w) power", .sup(e, false)); put("\(w) root of, the \(w) root of", .root(e)) }
        put("inverse", .sup(.neg(.num("1")), false)); put("factorial, !", .post("!")); put("prime, '", .post("'")); put("double prime", .post("''"))
        put("square root of, the square root of, root of, sqrt of, square root, sqrt, root, √", .root(nil)); put("cube root of, the cube root of", .root(.num("3")))
        put("negative", .neg); put("absolute value of, the absolute value of", .abs)
        put("open parenthesis, open bracket, open paren, left parenthesis, left bracket, open parentheses, bracket, (", .open); put("close parenthesis, close bracket, close paren, right parenthesis, right bracket, close parentheses, )", .close)
        put("equals, is equal to, equals to, equal to, are equal to, =, is equals to", .infix("=")); put("is defined as, :=", .infix(":="))
        put("less than, is less than, <, smaller than, is smaller than", .infix("<")); put("greater than, is greater than, >, bigger than, is bigger than, more than, is more than", .infix(">"))
        for a in ["", "is "] { for (w, o) in [("less", "≤"), ("smaller", "≤"), ("greater", "≥"), ("more", "≥"), ("bigger", "≥")] { put("\(a)\(w) than or equal to, \(a)\(w) than or equals to, \(a)\(w) than equal to, \(a)\(w) than equals to, \(a)\(w) or equal to, \(a)\(w) than or equals", .infix(o)) } }
        put("<=, ≤", .infix("≤")); put(">=, ≥", .infix("≥")); put("not equal to, is not equal to, does not equal, ≠", .infix("≠")); put("approximately equal to, is approximately, approximately, approximately equals, is approximately equal to, ≈", .infix("≈"))
        put("belongs to, is in, in, is an element of, element of", .infix("∈")); put("subset of, is a subset of, subset", .infix("⊂")); put("goes to, approaches, tends to, maps to, going to", .infix("→")); put("implies", .infix("⇒")); put("union", .infix("∪")); put("intersection, intersect", .infix("∩"))
        for (w, s) in [("sum", "∑"), ("summation", "∑"), ("integral", "∫"), ("product", "∏"), ("limit", "lim")] { put("\(w), the \(w)", .big(s)) }
        put("from, as", .from); put("to", .to); put("of", .of); put("hat", .accent("hat")); put("bar", .accent("bar")); put("tilde", .accent("tilde")); put("comma, ,", .comma)
        put("one half, 1 half, half", .half(.frac(.num("1"), .num("2")))); put("one third, 1 third", .half(.frac(.num("1"), .num("3")))); put("one fourth, one quarter, 1 fourth, 1 quarter", .half(.frac(.num("1"), .num("4")))); put("two thirds, 2 thirds", .half(.frac(.num("2"), .num("3"))))
        put("quantity, the quantity", .quantity); put("infinity, ∞", .atom(.sym("∞"))); put("partial, ∂", .atom(.sym("∂"))); put("nabla, del", .atom(.sym("∇"))); put("h bar, hbar", .atom(.sym("ℏ"))); put("empty set", .atom(.sym("∅")))
        for (w, f) in functions { put("\(w), \(w) of, the \(w) of", .fn(f)) }
        for g in greek { put(g, .atom(.sym(g))); t["capital \(g)"] = .atom(.sym(g.capitalized)) }
        for (w, n) in numbers { put(w, .atom(.num(n))) }
        return t
    }()
    static let fillers: Set<String> = ["um", "uh", "the", "ähm", "äh"]
}

struct MathWord {
    var text: String, gap = 0.0
    var bare: String { let l = text.lowercased(); return l.count == 1 ? l : l.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:?!\"")) }
    var stops: Bool { text.count > 1 && ".?!;:".contains(text.last!) } }

/// Reads the longest known phrase at each word. Nil where a word is not math.
enum MathLexer {
    /// `gaps` holds the silence before each word of `s`.
    static func words(_ s: String, gaps: [Double] = []) -> [MathWord] {
        s.split(whereSeparator: \.isWhitespace).enumerated().flatMap { i, w in
            var parts = split(String(w))
            if i < gaps.count, !parts.isEmpty { parts[0].gap = gaps[i] }
            return parts
        }
    }
    private static func split(_ s: String) -> [MathWord] {
        var t = s.replacingOccurrences(of: "’", with: "'")
        for c in ["(", ")", "=", "+", "^", "/", "≤", "≥", "·"] { t = t.replacingOccurrences(of: c, with: " \(c) ") }
        t = t.replacingOccurrences(of: "(?i)\\b(one|two|three|minus|n|k)-(half|thirds?|fourths?|quarters?)\\b", with: "$1 $2", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\b(n|k)-th\\b", with: "$1th", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<![A-Za-z0-9])([A-Za-z0-9]{1,2})-(?=[A-Za-z0-9]{1,2}(?![A-Za-z0-9]))", with: "$1 - ", options: .regularExpression)
        return t.split(whereSeparator: \.isWhitespace).map { MathWord(text: String($0)) }
    }
    static func tokens(_ w: [MathWord]) -> [[MathToken]?] {   // indexed by word; nil = prose, [] = part of the phrase before it
        var out = [[MathToken]?](repeating: nil, count: w.count), i = 0
        while i < w.count {
            var hit = 0
            for n in stride(from: min(7, w.count - i), through: 1, by: -1) {
                if n > 1, w[i..<(i + n - 1)].contains(where: { ".,?!;:".contains($0.text.last!) && $0.text.count > 1 }) { continue }
                let p = w[i..<(i + n)].map(\.bare).joined(separator: " ")
                if let k = MathWords.phrases[p] { out[i] = [MathToken(kind: k, words: i..<(i + n), gap: w[i].gap)]; for j in (i + 1)..<(i + n) where n > 1 { out[j] = [] }; hit = n; break }
            }
            if hit > 0 { i += hit; continue }
            let b = w[i].text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:?!\"")); out[i] = atoms(b).map { x in [MathToken(kind: .atom(x.dropFirst().reduce(x[0]) { .infix("", $0, $1) }), words: i..<(i + 1), gap: w[i].gap)] }
            if MathWords.fillers.contains(b.lowercased()) { out[i] = [] }
            i += 1
        }
        return out
    }
    /// "2n", "x", "xy", "3.5", "dx". Whole English words are not math.
    static func atoms(_ s: String) -> [MathExpr]? {
        guard !s.isEmpty, s.count <= 6 else { return nil }
        if Double(s) != nil { return [.num(s)] }
        let digits = s.prefix { $0.isNumber || $0 == "." }, rest = s.dropFirst(digits.count)
        guard rest.allSatisfy({ $0.isLetter }), rest.count <= (digits.isEmpty ? 2 : 3) else { return nil }
        if digits.isEmpty, rest.count == 2, !["dx", "dy", "dt", "du", "dr", "xy", "yx", "uv", "vu", "ba", "ab", "bc", "ac", "yz", "xz", "ax", "bx", "nx", "kx", "px"].contains(rest.lowercased()) { return nil }
        if digits.isEmpty, rest.count == 2, rest.lowercased().hasPrefix("d"), rest.last?.isLetter == true { return [.sym(String(rest).lowercased())] }
        let one = rest.count == 1 && digits.isEmpty && rest == "I" ? "i" : String(rest)
        return (digits.isEmpty ? [] : [.num(String(digits))]) + one.map { .sym(String($0)) }
    }
}

/// Tries every way to put brackets into a spoken formula, and says how odd each one is.
///
/// Speech has no brackets. What helps instead: how tightly operators usually bind, where someone paused, what would be
/// pointless to say (1 to the power of n), and what the same sentence says clearly elsewhere (`known`).
struct MathParser {
    struct Read { var e: MathExpr, cost: Double }
    let t: [MathToken], known: Set<MathExpr>
    static let keep = 6
    /// Take "x one" for x₁. In ordinary talk that is more often something else.
    var spokenIndex = true
    /// Stands for "some power of v plus a number".
    static func shape(_ v: String) -> MathExpr { .text("(\(v)+)^") }

    func parse() -> [Read] { t.isEmpty ? [] : table().first?[t.count] ?? [] }
    func table() -> [[[Read]]] {
        let n = t.count; guard n > 0, n <= 48 else { return [] }
        var table = [[[Read]]](repeating: [[Read]](repeating: [], count: n + 1), count: n)
        for size in 1...n {
            for i in 0...(n - size) {
                // The cheapest few, sorted. The same formula can come up twice.
                var best: [Read] = []
                fill(i, i + size, table) { e, cost in
                    let c = cost + silly(e)
                    guard c < 9, best.count < Self.keep || c < best[best.count - 1].cost, !best.contains(where: { $0.cost <= c && $0.e == e }) else { return }
                    best.removeAll { $0.e == e }
                    best.insert(Read(e: e, cost: c), at: best.firstIndex { $0.cost > c } ?? best.count)
                    if best.count > Self.keep { best.removeLast() }
                }
                table[i][i + size] = best
            }
        }
        return table
    }
    /// The longest silence inside a stretch.
    private func inside(_ i: Int, _ j: Int) -> Double { j - i < 2 ? 0 : t[(i + 1)..<j].map(\.gap).max()! }
    /// Tight operators do not reach across a silence longer than the one next to them.
    private func breath(_ i: Int, _ k: Int, _ j: Int, _ r: Int) -> Double {
        let here = max(t[k].gap, r < j ? t[r].gap : 0)
        return 2.2 * (max(0, inside(i, k) - here - 0.12) + max(0, inside(r, j) - here - 0.12))
    }
    /// Someone who stops before the operator has finished a group.
    private func marked(_ i: Int, _ k: Int) -> Double { t[k].gap > 0.25 && inside(i, k) < t[k].gap * 0.6 ? 0.9 : 0 }
    private func silly(_ e: MathExpr) -> Double {
        var c = 0.0
        switch e {
        case .pow(.num("1"), _): c += 2.5
        case .pow(_, .num("1")), .frac(_, .num("1")): c += 2
        case .pow(let b, let x) where x.all.contains { if case .sym(let d) = $0 { return d.count == 2 && d.hasPrefix("d") }; return false } && !b.all.isEmpty: c += 3
        case .pow(.root, _): c += 1.6
        // The root of b² is b. Someone who says it is not done yet.
        case .root(.pow(_, .num("2")), nil): c += 1
        // aₙ = aₙ − 1 cannot be meant, aₙ = aₙ₋₁ can.
        case .infix("=", let l, let x) where !l.kids.isEmpty && x.all.contains(l): c += 1.6
        case .call(_, let x) where x.all.contains { if case .sym(let d) = $0 { return d.count == 2 && d.hasPrefix("d") }; return false }: c += 3
        case .apply(.sym("O"), _): c -= 0.5
        case .infix("", .apply(.sym("O"), _), _): c += 1.8
        // The square goes with the last thing said, not with the whole sum.
        case .pow(.big, _): c += 1.4
        case .infix("", let l, _) where { if case .sym(let d) = l { return d.count == 2 && d.hasPrefix("d") }; return false }(): c += 1
        case .infix("", _, .num): c += 1.5
        case .frac(let a, let b) where a == b: c += 2
        case .infix("·", .num("1"), _), .infix("", .num("1"), _): c += 1.5
        case .infix("", .num, .num): c += 2
        default: break
        }
        if case .pow(.infix("+", .sym(let v), .num), _) = e, known.contains(Self.shape(v)) { c -= 1.15 }
        // An earlier aⁿ says nothing about where the exponent in "a to the n plus m" ends.
        if !known.isEmpty, case .pow(let b, let x) = e, b.level < 5 || x.level < 5, known.contains(e) { return c - 1.2 }
        return c
    }
    private func fill(_ i: Int, _ j: Int, _ T: [[[Read]]], _ add: (MathExpr, Double) -> Void) {
        func each(_ a: Int, _ b: Int, _ f: (Read) -> Void) { if a < b { T[a][b].forEach(f) } }
        func both(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ f: (Read, Read) -> Void) { each(a, b) { x in each(c, d) { f(x, $0) } } }
        if j == i + 1 { if case .atom(let e) = t[i].kind { add(e, 0) }; if case .half(let e) = t[i].kind { add(e, 0) }; return }
        // What starts here
        switch t[i].kind {
        case .open: if case .close = t[j - 1].kind { each(i + 1, j - 1) { add(.group($0.e), $0.cost - 0.3) } }
        case .neg: each(i + 1, j) { add(.neg($0.e), $0.cost + ($0.e.level == 1 ? 1.6 : $0.e.level < 1 ? 6 : 0)) }
        case .infix("-"): each(i + 1, j) { add(.neg($0.e), $0.cost + 0.3 + ($0.e.level <= 1 ? 3 : 0)) }
        case .root(let n): each(i + 1, j) { add(.root($0.e, n), $0.cost + loose($0.e, 0) + short(j, $0.e, 0.5) + 0.8 * inside(i + 1, j)) }
        case .abs: each(i + 1, j) { add(.abs($0.e), $0.cost + loose($0.e, 0) + short(j, $0.e, 0.9) + ($0.e.level == 2 ? 0.2 : 0) + ($0.e.all.contains { if case .frac = $0 { return true }; return false } ? 0.5 : 0) + 0.8 * inside(i + 1, j)) }
        case .quantity: each(i + 1, j) { if $0.e.level < 5 { add(.group($0.e), $0.cost + ($0.e.level == 1 ? 0 : 0.6) + 0.5 * inside(i + 1, j)) } }
        case .fn(let f):
            each(i + 1, j) { add(.call(f, $0.e), $0.cost + loose($0.e, 1) + ({ if case .group = $0 { return 0 } else { return 0.05 } })($0.e)) }
            if case .sup(let e, _) = t[i + 1].kind { each(i + 2, j) { add(.call(f + "^" + (e == .num("2") ? "2" : "3"), $0.e), $0.cost + loose($0.e, 1)) } }
        case .half(let h): each(i + 1, j) { add(.infix("", h, $0.e), $0.cost + loose($0.e, 1.5)) }
        case .big(let s): big(s, i, j, T, add)
        default: break
        }
        // What ends here
        switch t[j - 1].kind {
        case .sup(let e, let whole): each(i, j - 1) { add(.pow($0.e, e), $0.cost + base($0.e, whole) + (whole ? 0 : last($0.e)) + 2.2 * max(0, inside(i, j - 1) - t[j - 1].gap - 0.12)) }
        case .post(let p):
            each(i, j - 1) {
                add(.post($0.e, p), $0.cost + base($0.e, false) + last($0.e) + 0.3)
                // The prime in "u v prime" belongs to the v.
                if case .infix("", let a, let b) = $0.e, b.level == 5 { add(.infix("", a, .post(b, p)), $0.cost + 0.3) }
            }
        case .accent(let a): each(i, j - 1) { if $0.e.level == 5 { add(.accent(a, $0.e), $0.cost) } }
        default: break
        }
        for k in (i + 1)..<j {
            // Side by side: 2n, x y, 3 (n+1)
            both(i, k, k, j) { a, b in
                guard a.e.level >= 1, b.e.level >= 1, !(b.e.isJuxtaposed && j - k < 40 && b.e.level == 2) else { return }
                if case .neg = b.e { return }
                var c = 0.05 + (a.e.level == 1 ? 2.5 : 0) + (b.e.level == 1 ? 2.2 : 0)
                // "All over 2 a" means all of it.
                if case .frac = a.e { c += t[i..<k].contains { if case .frac(true) = $0.kind { return true }; return false } ? 1.8 : 0.9 }
                if case .frac = b.e { c += 0.7 }
                if case .call = a.e { c += 0.4 }
                c += 2.2 * max(0, inside(i, k) - t[k].gap - 0.12)
                add(.infix("", a.e, b.e), a.cost + b.cost + c)
                if spokenIndex, case .sym = a.e, case .num = b.e { add(.sub(a.e, b.e), 0.35 + (t[k].gap > 0.4 ? 1 : 0)) }
            }
            guard k + 1 < j else { continue }
            switch t[k].kind {
            case .infix, .next:
                let o: String
                if case .infix(let x) = t[k].kind { o = x } else { o = "·" }
                let level = MathExpr.infix(o, .num(""), .num("")).level
                both(i, k, k + 1, j) { a, b in
                    if level == 0 { if b.e.level >= 1, a.e.level >= 0 { add(.infix(o, a.e, b.e), a.cost + b.cost) }; return }
                    guard a.e.level >= 1, b.e.level >= 1 else { return }
                    if level == 1 {
                        var c = 0.0; if case .infix(let p, _, _) = b.e, ["+", "-", "±"].contains(p) { if o == "+" { return }; c = 1.6 }
                        if case .neg = b.e { c += 0.5 }
                        // "n plus 2 to the power of 2n plus 1": brackets left out below are left out above as well.
                        if case .pow(let x, let y) = a.e, x.level == 1, y.level < 5, case .num = b.e { c += 0.6 }
                        // The longest silence is where the formula falls apart first, so a sum does not reach across one.
                        c += min(1.5, 1.8 * max(0, max(inside(i, k), inside(k + 1, j)) - t[k].gap - 0.3))
                        if o != "±", case .infix("", .num(let x), .sym(let y)) = a.e, case .num = b.e, isRatio, known.contains(.pow(.num(x), .sym(y))) { add(.pow(.num(x), .infix(o, .sym(y), b.e)), -1.3) }
                        add(.infix(o, a.e, b.e), a.cost + b.cost + c)
                    } else {
                        if case .infix("·", _, _) = b.e { return }
                        add(.infix(o, a.e, b.e), a.cost + b.cost + (a.e.level == 1 ? 1.2 - marked(i, k) : 0) + (b.e.level == 1 ? 1.2 : 0) + breath(i, k, j, k + 1))
                    }
                }
            case .frac(let whole):
                both(i, k, k + 1, j) { a, b in
                    guard a.e.level >= 1, b.e.level >= 1 else { return }
                    var c = whole ? (opens(i) ? -0.8 : 1) : a.e.level == 1 ? 0.95 - marked(i, k) : 0
                    c += b.e.level == 1 ? 0.95 : 0
                    if case .infix("·", _, _) = b.e { c += 1 }; if case .infix("·", _, _) = a.e { c += whole ? 0 : 0.35 }
                    if case .frac = b.e { c += 1.2 }; if case .big = a.e { c += 0.9 }; if case .call = a.e { c += 0.15 }
                    if b.e.isJuxtaposed, b.e.all.contains(where: { if case .group = $0 { return true }; return false }) { c += 0.2 }
                    // "All over" says it already, wherever the pauses were.
                    add(.frac(a.e, b.e), a.cost + b.cost + c + (whole ? 0 : breath(i, k, j, k + 1)) + steps(k + 1, j))
                }
            case .pow:
                both(i, k, k + 1, j) { a, b in
                    guard a.e.level >= 1, b.e.level >= 1 else { return }
                    var c = base(a.e, false) - (a.e.level == 1 ? marked(i, k) : 0)
                    c += b.e.level == 1 ? 0.75 : 0
                    if case .neg = b.e { c -= 0.75 }
                    if case .pow(.num, _) = b.e { c += 2 }
                    c += chain(b.e)
                    // "x to the n plus y to the n" is two powers, not one inside the other.
                    if b.e.level == 1, raises(k + 1, j) { c += 1.3 }
                    if a.e.level == 1, raises(i, k), a.e.kids.last != .num("1") { c += 0.6 }
                    if case .pow(let x, _) = b.e, x.level == 1 { c += 1 }
                    // Nobody says 2 plus 1 for 3.
                    if case .infix(_, .num, .num) = b.e, b.e.level == 1 { c += 1.4 }
                    if case .infix("·", _, _) = b.e { c += 1.2 }; if case .frac = b.e { c += 0.35 }
                    if b.e.isJuxtaposed, b.e.all.count > 3 { c += 0.6 }
                    // The sentence ends with the exponent: more of it belongs there.
                    if b.e.level == 1, j == t.count { c -= 0.35 }
                    // Someone who leaves out the brackets below leaves them out above as well.
                    if b.e.level == 1, a.e.level == 1 { c -= 0.5 }
                    add(.pow(a.e, b.e), a.cost + b.cost + c + breath(i, k, j, k + 1) + steps(k + 1, j))
                }
            case .sub: both(i, k, k + 1, j) { a, b in if a.e.level == 5, b.e.level >= 1 { add(.sub(a.e, b.e), a.cost + b.cost + (b.e.level < 5 ? 0.9 : 0) + chain(b.e)) } }
            case .of: both(i, k, k + 1, j) { a, b in
                let f: Bool; switch a.e { case .sym("pi"), .sym("e"), .sym("∞"): f = false; case .sym, .post(_, "'"), .post(_, "''"), .sub, .accent: f = true; default: f = false }
                if f, b.e.level >= -1 { let inner: MathExpr = { if case .group(let x) = $0 { return x }; return $0 }(b.e); add(.apply(a.e, inner), a.cost + b.cost + (b.e.level == 1 ? 1 : b.e.level < 1 ? 4 : b.e.level == 2 ? 0.3 : 0)) } }
            case .comma where k + 1 < j: both(i, k, k + 1, j) { a, b in if a.e.level >= 0 { add(.list(a.e, b.e), a.cost + b.cost + 0.5) } }
            default: break
            }
        }
    }
    private func loose(_ e: MathExpr, _ c: Double) -> Double { e.level < 1 ? 6 : e.level == 1 ? c + (e.kids.last.map { if case .call = $0 { return 0.6 }; return 0 } ?? 0) : { if case .infix("·", _, _) = e { return 0.7 }; if case .frac = e { return 0.3 }; return 0 }() }
    /// "The root of x plus one" rarely stops at x.
    private func short(_ j: Int, _ e: MathExpr, _ c: Double) -> Double {
        // Nor does it stop in the middle of "4 a c".
        if j < t.count, case .atom = t[j].kind, t[j].gap < 0.3 { return 1.3 }
        guard e.level >= 2, j < t.count, case .infix(let o) = t[j].kind, ["+", "-"].contains(o) else { return 0 }
        return max(0, c - 2 * t[j].gap)
    }
    private func steps(_ i: Int, _ j: Int) -> Double { t[i..<j].contains { if case .next = $0.kind { return true }; return false } ? 1.5 : 0 }
    /// Whether a power without brackets is said in a stretch.
    private func raises(_ i: Int, _ j: Int) -> Bool {
        var open = 0
        for x in t[i..<j] {
            switch x.kind { case .open: open += 1; case .close: open -= 1; case .pow where open == 0: return true; default: break }
        }
        return false
    }
    /// Only factors and fractions, nothing compared.
    private var isRatio: Bool {
        var has = false
        for x in t {
            switch x.kind {
            case .frac, .next, .infix("·"): has = true
            case .infix(let o) where !["+", "-", "±", "×"].contains(o): return false
            default: break
            }
        }
        return has
    }
    /// "All over" covers everything from the start, or from the last equals sign or bracket.
    private func opens(_ i: Int) -> Bool {
        guard i > 0 else { return true }
        switch t[i - 1].kind {
        case .open, .of, .from, .quantity, .comma: return true
        case .infix(let o): return !["+", "-", "±", "·", "×"].contains(o)
        default: return false
        }
    }
    /// Indices and exponents with more than one plus or minus are rare.
    private func chain(_ e: MathExpr) -> Double { if case .infix(_, let a, _) = e, e.level == 1, a.level == 1 { return 1.4 }; return 0 }
    /// "x plus y squared" is about the y. With "x plus 3 squared" it is anyone's guess.
    private func last(_ e: MathExpr) -> Double { if e.level == 1, case .num? = e.kids.last { return 0 }; return e.level == 1 ? 0.6 : 0 }
    private func base(_ e: MathExpr, _ whole: Bool) -> Double {
        if whole { return e.level == 1 ? -0.8 : 0 }
        if case .neg = e { return 1.6 }
        switch e.level { case ..<1: return 7; case 1: return 1.15; case 2: return e.isJuxtaposed ? 1.4 : 1.6; case 3: return 0.4; default: if case .pow = e { return 1.2 }; return 0 }
    }
    private func big(_ s: String, _ i: Int, _ j: Int, _ T: [[[Read]]], _ add: (MathExpr, Double) -> Void) {
        func at(_ k: Int, _ f: (MathToken.Kind) -> Bool) -> Bool { k < j && f(t[k].kind) }
        let isFrom = at(i + 1) { if case .from = $0 { return true }; return false }
        if !isFrom { let b = at(i + 1) { if case .of = $0 { return true }; return false } ? i + 2 : i + 1
            if b < j { T[b][j].forEach { add(.big(s, nil, nil, $0.e), $0.cost + loose($0.e, s == "∫" ? 0.1 : 0.8)) } }; return }
        for k in (i + 3)..<max(i + 3, j) where k < j {
            if case .to = t[k].kind { for m in (k + 1)..<j where m > k + 1 {
                var b = m; if case .of = t[m].kind { b = m + 1 }
                guard b < j else { continue }
                for lo in T[i + 2][k] { for hi in T[k + 1][m] { for x in T[b][j] where hi.e.level >= 1 { add(.big(s, lo.e, hi.e, x.e), lo.cost + hi.cost + x.cost + (b == m ? 0.4 : 0) + (hi.e.level == 1 ? 0.5 : hi.e.level == 2 ? 0.9 : 0) + loose(x.e, s == "∫" ? 0.1 : 0.8)) } } } } }
            if s == "lim", case .of = t[k].kind { for lo in T[i + 2][k] { for x in T[k + 1][j] { add(.big(s, lo.e, nil, x.e), lo.cost + x.cost + loose(x.e, 0.5)) } } }
        }
    }
}

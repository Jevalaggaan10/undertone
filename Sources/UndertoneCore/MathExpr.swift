import Foundation

/// A formula, as a tree. Brackets are not stored: each way of writing it adds the ones it needs.
public indirect enum MathExpr: Hashable, Sendable {
    case num(String), sym(String), text(String)
    case infix(String, MathExpr, MathExpr)      // + - ± · juxtaposed "" , relations
    case neg(MathExpr), frac(MathExpr, MathExpr), pow(MathExpr, MathExpr), sub(MathExpr, MathExpr)
    case root(MathExpr, MathExpr?), call(String, MathExpr), apply(MathExpr, MathExpr), group(MathExpr), abs(MathExpr), post(MathExpr, String), accent(String, MathExpr)
    case big(String, MathExpr?, MathExpr?, MathExpr)
    case list(MathExpr, MathExpr)

    /// 0 relation, 1 sum, 2 product or fraction, 3 sign, 4 power, 5 one thing
    var level: Int {
        switch self {
        case .list: return -1
        case .infix(let o, _, _): return ["+", "-", "±"].contains(o) ? 1 : ["", "·", "×"].contains(o) ? 2 : 0
        case .frac: return 2
        case .neg: return 1
        case .call, .big: return 3
        case .pow, .sub, .post: return 4
        default: return 5
        }
    }
    var isJuxtaposed: Bool { if case .infix("", _, _) = self { return true }; return false }
    var kids: [MathExpr] {
        switch self {
        case .infix(_, let a, let b), .frac(let a, let b), .pow(let a, let b), .sub(let a, let b), .apply(let a, let b), .list(let a, let b): return [a, b]
        case .neg(let a), .call(_, let a), .group(let a), .abs(let a), .post(let a, _), .accent(_, let a): return [a]
        case .root(let a, let b): return [a] + (b.map { [$0] } ?? [])
        case .big(_, let a, let b, let c): return [a, b].compactMap { $0 } + [c]
        default: return []
        }
    }
    var all: [MathExpr] { [self] + kids.flatMap(\.all) }

    func renamed(_ f: (String) -> String) -> MathExpr {
        func r(_ e: MathExpr) -> MathExpr { e.renamed(f) }
        switch self {
        case .num, .text: return self
        case .sym(let s): return .sym(f(s))
        case .infix(let o, let a, let b): return .infix(o, r(a), r(b))
        case .neg(let a): return .neg(r(a))
        case .frac(let a, let b): return .frac(r(a), r(b))
        case .pow(let a, let b): return .pow(r(a), r(b))
        case .sub(let a, let b): return .sub(r(a), r(b))
        case .root(let a, let n): return .root(r(a), n.map(r))
        case .call(let n, let a): return .call(n, r(a))
        case .apply(let a, let b): return .apply(r(a), r(b))
        case .group(let a): return .group(r(a))
        case .abs(let a): return .abs(r(a))
        case .post(let a, let p): return .post(r(a), p)
        case .accent(let k, let a): return .accent(k, r(a))
        case .big(let o, let lo, let hi, let a): return .big(o, lo.map(r), hi.map(r), r(a))
        case .list(let a, let b): return .list(r(a), r(b))
        }
    }

    /// What the formula comes to when every name in it has some fixed, odd value. Two ways to put brackets that give
    /// the same number are the same formula, like a·(b/c) and (a·b)/c. Nil for what has no simple value.
    var value: [Double]? {
        func one(_ e: MathExpr) -> Double? { e.value.flatMap { $0.count == 1 ? $0[0] : nil } }
        func name(_ s: String) -> Double { 1.1 + Double(s.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 9_973 }) / 6_000 }
        switch self {
        case .num(let n): return Double(n).map { [$0] }
        case .sym(let s), .text(let s): return [name(s)]
        case .group(let a): return a.value
        case .neg(let a): return one(a).map { [-$0] }
        case .abs(let a): return one(a).map { [Swift.abs($0)] }
        case .frac(let a, let b): return one(a).flatMap { x in one(b).map { [x / $0] } }
        case .pow(let a, let b): return one(a).flatMap { x in one(b).map { [Foundation.pow(x, $0)] } }
        case .root(let a, let n): return one(a).flatMap { x in (n.map(one) ?? 2).map { [Foundation.pow(x, 1 / $0)] } }
        case .sub(let a, let b): return one(a).flatMap { x in b.value.map { [x + $0.reduce(0.37) { $0 * 1.7 + $1 }] } }
        case .call(let f, let a): return a.value.map { [name(f) + $0.reduce(0.11) { $0 * 1.3 + $1 * 0.77 }] }
        case .apply(let f, let a): return one(f).flatMap { x in a.value.map { [x * 1.91 + $0.reduce(0.23) { $0 * 1.9 + $1 * 0.59 }] } }
        case .post(let a, let p): return one(a).map { [$0 * 1.37 + name(p)] }
        case .accent(let k, let a): return one(a).map { [$0 * 1.53 + name(k)] }
        case .list(let a, let b): return a.value.flatMap { x in b.value.map { x + $0 } }
        case .infix(let o, let a, let b):
            if level == 0 { return a.value.flatMap { x in b.value.map { x + [name(o)] + $0 } } }
            guard let x = one(a), let y = one(b) else { return nil }
            switch o { case "+": return [x + y]; case "-": return [x - y]; case "", "·": return [x * y]; default: return [x + 3.3 * y, x - 3.3 * y] }
        // A factor can stand inside or outside.
        case .big(let o, let lo, let hi, let x):
            let range = [lo, hi].reduce(name(o)) { r, e in (e?.value ?? [0.5]).reduce(r * 1.3) { $0 * 1.21 + $1 * 0.83 } }
            return one(x).map { [$0 * range] }
        }
    }

    func isSame(as other: MathExpr) -> Bool {
        guard let a = value, let b = other.value, a.count == b.count else { return self == other }
        return zip(a, b).allSatisfy { Swift.abs($0 - $1) <= 1e-9 * max(1, Swift.abs($0), Swift.abs($1)) }
    }
}

/// How a formula is written: for LaTeX, with raised and lowered signs, or with plain keys only.
public enum MathStyle: Sendable {
    case latex, pretty, plain

    /// LaTeX where that is what people type, plain keys in code, and raised signs everywhere else.
    public static func of(bundleID: String?, title: String = "", document: String = "") -> MathStyle {
        let id = bundleID?.lowercased() ?? ""
        if title.contains("Overleaf") || document.lowercased().hasSuffix(".tex") { return .latex }
        if ["texshop", "texifier", "texpad", "texstudio", "texmaker", "obsidian", "typora"].contains(where: id.contains) { return .latex }
        return AppCategory.of(bundleID: bundleID) == .code ? .plain : .pretty
    }
}

extension MathExpr {
    static let rel: [String: String] = ["≤": "\\le", "≥": "\\ge", "≠": "\\ne", "≈": "\\approx", "∈": "\\in", "⊂": "\\subset", "→": "\\to", "⇒": "\\Rightarrow", "∪": "\\cup", "∩": "\\cap", "±": "\\pm", "·": "\\cdot", "×": "\\times"]
    static let ascii = ["≤": "<=", "≥": ">=", "≠": "!=", "≈": "~=", "→": "->", "·": "*", "±": "+-", "∞": "inf", "√": "sqrt"]
    static let up: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ", "x": "ˣ", "y": "ʸ", "k": "ᵏ", "a": "ᵃ", "b": "ᵇ", "c": "ᶜ", "d": "ᵈ", "e": "ᵉ", "m": "ᵐ", "p": "ᵖ", "t": "ᵗ", "j": "ʲ", "r": "ʳ", "s": "ˢ", "u": "ᵘ", "v": "ᵛ", "w": "ʷ", "z": "ᶻ"]
    static let down: [Character: Character] = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉", "+": "₊", "-": "₋", "=": "₌", "n": "ₙ", "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "m": "ₘ", "x": "ₓ", "a": "ₐ", "p": "ₚ", "t": "ₜ"]
    static let letters = Dictionary(uniqueKeysWithValues: zip(MathWords.greek, "αβγδεζηθικλμνξπρστφχψω".map(String.init)))
    static let big: [String: String] = ["∑": "\\sum", "∫": "\\int", "∏": "\\prod", "lim": "\\lim"]
    static let signs: [String: String] = ["∞": "\\infty", "∂": "\\partial", "∇": "\\nabla", "ℏ": "\\hbar", "∅": "\\emptyset"]

    func write(_ s: MathStyle) -> String {
        func p(_ e: MathExpr, _ need: Int) -> String { let x = e.write(s); return e.level < need ? "(\(x))" : x }
        switch self {
        case .num(let n), .text(let n): return n
        case .sym(let n):
            if let l = Self.letters[n.lowercased()] { let cap = n.first!.isUppercase; return s == .latex ? "\\" + n : s == .pretty ? (cap ? l.uppercased() : l) : n }
            return s == .latex ? Self.signs[n] ?? n : s == .plain ? Self.ascii[n] ?? n : n
        case .infix("", let a, let b):
            let x = p(a, 2), y = p(b, 2), tight = !(x.last!.isLetter && y.first!.isLetter && (x.count > 2 || y.count > 2)); if y.first!.isNumber, x.last!.isNumber { return x + (s == .latex ? " \\cdot " : "·") + y }
            if s == .plain, case .sym(let v) = a, v.count > 1 { return x + " " + y }
            if s == .latex { return x + (x.hasPrefix("\\") && y.first!.isLetter ? " " : "") + y }
            return x + (tight || s == .pretty && !y.first!.isASCII ? "" : " ") + y
        case .infix(let o, let a, let b):
            let l = level, sign = s == .latex ? Self.rel[o] ?? o : s == .plain ? Self.ascii[o] ?? o : o
            // A fraction needs no brackets after a dot.
            if case .frac = b, l == 2 { return p(a, l) + " \(sign) " + b.write(s) }
            return p(a, l) + " \(sign) " + p(b, l + 1)
        case .list(let a, let b): return a.write(s) + ", " + b.write(s)
        case .neg(let a): return "-" + p(a, 2)
        case .frac(let a, let b):
            if s == .latex { return "\\frac{\(a.write(s))}{\(b.write(s))}" }
            let top = a.level <= 1 ? { if case .neg(let x) = a, x.level >= 3 { return a.write(s) }; return "(\(a.write(s)))" }() : a.write(s), needs = b.level < 4 && !(b.level == 3), long = top.count > 3 || b.write(s).count > 3
            return top + (long ? " / " : "/") + (needs ? "(\(b.write(s)))" : b.write(s))
        case .pow(let a, let b):
            let x = p(a, 5), y = b.write(s); if s == .latex { return "\(x)^{\(y)}" }
            if s == .pretty { let u = y.filter { $0 != " " }.compactMap { Self.up[$0] }; if u.count == y.filter({ $0 != " " }).count { return x + String(u) } }
            return x + "^" + (b.level < 5 || y.count > 1 && !y.allSatisfy(\.isNumber) ? "(\(y))" : y)
        case .sub(let a, let b):
            let y = b.write(s); if s == .latex { return "\(a.write(s))_{\(y)}" }
            if s == .pretty { let u = y.filter { $0 != " " }.compactMap { Self.down[$0] }; if u.count == y.filter({ $0 != " " }).count { return a.write(s) + String(u) } }
            return a.write(s) + "_" + (y.count > 1 ? "(\(y))" : y)
        case .root(let a, let n):
            let x = a.write(s); if s == .latex { return "\\sqrt" + (n.map { "[\($0.write(s))]" } ?? "") + "{\(x)}" }
            if s == .plain { return n == nil ? "sqrt(\(x))" : "root(\(x), \(n!.write(s)))" }
            let mark = n == nil ? "√" : n == .num("3") ? "∛" : n == .num("4") ? "∜" : MathExpr.pow(.text(""), n!).write(s) + "√"; return mark + (a.level < 5 ? "(\(x))" : x)
        case .call(let f, let a):
            let known = ["sin", "cos", "tan", "log", "ln", "det", "max", "min", "exp", "sec", "cot", "arctan", "arcsin", "arccos", "sinh", "cosh", "tanh", "gcd"]
            let parts = f.components(separatedBy: "^"), name = (s == .latex && known.contains(parts[0]) ? "\\" : "") + parts[0] + (parts.count > 1 ? (s == .pretty ? (parts[1] == "2" ? "²" : "³") : "^" + parts[1]) : "")
            let x = a.write(s); if case .group = a { return name + x }; return name + (a.level < 2 || a.isJuxtaposed && x.count > 2 || s == .plain ? "(\(x))" : " " + x)
        case .apply(let f, let a): return f.write(s) + "(\(a.write(s)))"
        case .group(let a): return a.level == 5 && a.kids.isEmpty ? a.write(s) : "(\(a.write(s)))"
        case .abs(let a): return "|\(a.write(s))|"
        case .post(let a, let q): return p(a, 4) + q
        case .accent(let k, let a): return s == .latex ? "\\\(k == "tilde" ? "tilde" : k){\(a.write(s))}" : a.write(s) + (k == "hat" ? "\u{0302}" : k == "bar" ? "\u{0304}" : "\u{0303}")
        case .big(let o, let lo, let hi, let x):
            let body = x.write(s); if s == .latex { return Self.big[o]! + (lo.map { "_{\($0.write(s))}" } ?? "") + (hi.map { "^{\($0.write(s))}" } ?? "") + " " + (x.level == 1 && o != "∫" ? "(\(body))" : body) }
            let name = s == .plain ? ["∑": "sum", "∫": "integral", "∏": "product", "lim": "lim"][o]! : o
            let range = lo == nil ? "" : hi == nil ? "[\(lo!.write(s))]" : "[\(lo!.write(s))..\(hi!.write(s))]"
            return name + range + " " + (x.level == 1 ? "(\(body))" : body)
        }
    }
}

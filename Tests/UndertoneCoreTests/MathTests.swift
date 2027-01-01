import XCTest
@testable import UndertoneCore

final class MathTests: XCTestCase {
    private func write(_ s: String, gaps: [Double] = [], _ style: MathStyle = .pretty) -> String {
        let r = MathText().replace(s, gaps: gaps)
        return r.formulas.reduce(r.text) { $0.replacingOccurrences(of: $1.standIn, with: $1.formula.write(style)) }
    }
    /// "[0.6] over" has a pause of 0.6 s before it.
    private func spoken(_ s: String) -> (String, [Double]) {
        var words: [String] = [], gaps: [Double] = [], gap = 0.0
        for p in s.split(separator: " ") {
            if p.hasPrefix("["), let g = Double(p.dropFirst().dropLast()) { gap = g } else { words.append(String(p)); gaps.append(gap); gap = 0 }
        }
        return (words.joined(separator: " "), gaps)
    }

    func testWritesFormulasInTalk() {
        for (said, typed) in [
            ("They want m plus 1 power of 3m, not 5 power of m.", "They want (m + 1)³ᵐ, not 5ᵐ."),
            ("Let f of x equals x squared minus four x plus three.", "Let f(x) = x² - 4x + 3."),
            ("Can you check if the sum from n equals one to infinity of one over n squared converges?", "Can you check if ∑[n = 1..∞] 1/n² converges?"),
            ("The runtime is O of n log n in the average case.", "The runtime is O(n log n) in the average case."),
            ("So a sub n equals a sub n minus one plus two.", "So aₙ = aₙ₋₁ + 2."),
            ("sine squared theta plus cosine squared theta equals one", "sin² θ + cos² θ = 1"),
            ("X squared equals four.", "x² = 4."), ("F equals m a.", "F = ma."),
            ("The rule gives AB prime plus BC prime.", "The rule gives AB' + BC'."),
            ("Is alpha less than or equal to beta here?", "Is α ≤ β here?"),
        ] { XCTAssertEqual(write(said), typed) }
    }

    func testQuadraticFormula() {
        for s in [
            "x equals minus b plus or minus the square root of b squared minus four a c, all over two a.",
            "x equals minus b, plus or minus the square root of b squared minus 4ac, all over 2a.",
            "X equals minus B plus or minus the square root of B squared minus 4AC all over 2A.",
            "x equals negative b plus or minus the square root of b squared minus 4ac, all over 2a.",
        ] { XCTAssertEqual(write(s), "x = (-b ± √(b² - 4ac)) / (2a).") }
        let (said, gaps) = spoken("x equals minus b, [0.6] plus or minus the square root of b squared minus 4ac, [0.3] all over 2a.")
        XCTAssertEqual(write(said, gaps: gaps), "x = (-b ± √(b² - 4ac)) / (2a).")
        XCTAssertEqual(write("The integral from zero to one of x squared dx equals 1 third."), "∫[0..1] x²dx = 1/3.")
        XCTAssertEqual(write("A equals B plus C."), "A = B + C.")
        XCTAssertEqual(write("We can write it as x plus 3, all over 2."), "We can write it as (x + 3) / 2.")
    }

    func testTheLetterAIsNotAlwaysAWord() {
        for (said, typed) in [
            ("A power of n.", "aⁿ."), ("a to the power of n", "aⁿ"), ("A to the power of n.", "aⁿ."), ("a to the n", "aⁿ"), ("a to the minus 1", "a⁻¹"),
            ("a to the power of n plus b to the power of n", "aⁿ + bⁿ"), ("A power of n plus b power of n.", "aⁿ + bⁿ."),
            ("a power of 2 plus b power of 2", "a² + b²"), ("I think a to the power of n is big.", "I think aⁿ is big."), ("E to the x.", "eˣ."),
        ] { XCTAssertEqual(write(said), typed) }
        for s in [
            "8 is a power of 2.", "I need a power of n here.", "A power of 2.", "A power of n is always even.", "x is a power of n.", "Use a power of two, please.",
            "a to the power of music", "We went from a to the next one.", "We moved from plan a to the second plan.", "From a to the n-th element.",
            "Give vitamin a to the 5 people.", "I to the store.",
        ] { XCTAssertEqual(write(s), s) }
    }

    func testSumsOfPowers() {
        for (said, typed) in [
            ("x to the power of n plus y to the power of n.", "xⁿ + yⁿ."), ("2 power of n plus 3 power of n.", "2ⁿ + 3ⁿ."),
            ("x to the power of 2 plus y to the power of 2 equals z to the power of 2.", "x² + y² = z²."), ("x to the power of 2 plus 1.", "x² + 1."),
        ] { XCTAssertEqual(write(said), typed) }
        XCTAssertFalse(write("x to the power of n times x to the power of m equals x to the power of n plus m.").contains("xⁿ + m"))
        // Two ways to read it.
        XCTAssertEqual(write("x to the power of n plus 1."), "x to the power of n plus 1.")
    }

    func testLeavesOrdinaryTalkAlone() {
        for s in [
            "The power of music is that it unites people.", "I got a B plus in math.", "Vitamin C is good for you.", "I need a plus one for the party.",
            "It takes three to four hours over the weekend, times two if it rains.", "He was born in K in 2003.", "The top of the hill is up and the bottom is down.",
            "It's a square, not a circle.", "I have a square root of the problem.", "She lives in Zone B in Berlin.",
        ] { XCTAssertEqual(write(s), s) }
    }

    func testDoubtfulFormulasStayWords() {
        for s in ["The limit is n plus one over n here.", "It is x plus three squared.", "e to the x plus one is what I got."] { XCTAssertEqual(write(s), s) }
    }

    func testPausesPutTheBrackets() {
        let (flat, _) = spoken("n plus one over n"), (_, gaps) = spoken("n plus one [0.7] over n")
        XCTAssertEqual(write(flat), flat)
        XCTAssertEqual(MathParser(t: MathLexer.tokens(MathLexer.words(flat, gaps: gaps)).flatMap { $0! }, known: []).parse().first?.e.write(.pretty), "(n + 1) / n")
    }

    func testEchoesAndPictures() {
        let (said, gaps) = spoken("We have [0.9] 5m plus 1 [0.7] over m plus 4 [0.6] power of [0.6] 3m plus 1 [0.9] and then times [0.4] m plus 1 power of 3m divided by [0.4] 5 power of m.")
        XCTAssertEqual(write(said, gaps: gaps), "We have 5ᵐ⁺¹ / (m + 4)³ᵐ⁺¹ · (m + 1)³ᵐ / 5ᵐ.")
        XCTAssertEqual(write("3n plus 1 is bigger than 3 to the n."), "3n + 1 > 3ⁿ.")
        XCTAssertEqual(write("Top is 4 and then m plus 1 power of 3m, and the bottom is m plus 3 power of 3m plus 3."), "I have 4(m + 1)³ᵐ / (m + 3)³ᵐ⁺³.")
        XCTAssertEqual(write("The top is x plus 1, and the bottom is x minus 2."), "I have (x + 1) / (x - 2).")
        // Neither half shows how the other is meant.
        for s in ["Top is 4 and then k plus 3 power of 5k, and the bottom is k plus 7 power of 5k plus 3.", "The top is n plus 1, and the bottom is 2 to the n plus 1."] {
            XCTAssertFalse(write(s).contains("/"), s)
        }
    }

    func testStyles() {
        let s = "x equals minus b over 2a and 2 to the power of n"
        XCTAssertEqual(write(s), "x = -b/(2a) and 2ⁿ")
        XCTAssertEqual(write(s, .plain), "x = -b/(2a) and 2^n")
        XCTAssertEqual(write(s, .latex), "x = -\\frac{b}{2a} and 2^{n}")
        XCTAssertEqual(MathStyle.of(bundleID: "com.google.Chrome", title: "Homework - Online LaTeX Editor Overleaf"), .latex)
        XCTAssertEqual(MathStyle.of(bundleID: "com.microsoft.VSCode", document: "file:///a/thesis.tex"), .latex)
        XCTAssertEqual(MathStyle.of(bundleID: "com.microsoft.VSCode"), .plain)
        XCTAssertEqual(MathStyle.of(bundleID: "com.anthropic.claudefordesktop"), .pretty)
    }

    func testEqualReadingsAreNoDoubt() {
        let a = MathExpr.sym("a"), b = MathExpr.sym("b"), c = MathExpr.sym("c")
        XCTAssertTrue(MathExpr.infix("·", a, .frac(b, c)).isSame(as: .frac(.infix("·", a, b), c)))
        XCTAssertFalse(MathExpr.frac(.infix("+", a, b), c).isSame(as: .infix("+", a, .frac(b, c))))
        XCTAssertFalse(MathExpr.pow(a, b).isSame(as: .pow(b, a)))
    }

    func testCleanupCannotTouchFormulas() async {
        var s = AppSettings(); s.cleanup = .rules; s.language = "en"
        var f = Finisher(settings: s, lexicon: Lexicon())
        let a = await f.finish("So um, I think the derivative is two x plus three, uh, right?", category: .other)
        XCTAssertEqual(a.text, "I think the derivative is 2x + 3 right?")
        f.mathStyle = .latex
        let b = await f.finish("We know that x squared equals four.", category: .other)
        XCTAssertEqual(b.text, "We know that $x^{2} = 4$.")
        s.formulas = false
        let c = await Finisher(settings: s, lexicon: Lexicon()).finish("We know that x squared equals y.", category: .other)
        XCTAssertEqual(c.text, "We know that x squared equals y.")
    }

    func testGapsFollowTheWords() {
        let times = [("I", 0.5, 0.6), ("got", 0.6, 0.9), ("ether", 1.4, 1.8), ("now", 1.8, 2.0)].map { (word: $0.0, start: $0.1, end: $0.2) }
        let g = SpeechEngine.gaps(of: "I got iter now", times: times)
        XCTAssertEqual(g.count, 4); XCTAssertEqual(g[2], 0.5, accuracy: 0.001); XCTAssertEqual(g[3], 0, accuracy: 0.001)
    }

    func testLongFormulasAreQuick() {
        let s = Array(repeating: "n plus 1 over n plus 2 times", count: 6).joined(separator: " ") + " n", t = Date()
        _ = write(s)
        // Generous, because tests run unoptimised.
        XCTAssertLessThan(Date().timeIntervalSince(t), 3)
    }
}

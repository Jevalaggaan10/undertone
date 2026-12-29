import XCTest
@testable import UndertoneCore

final class CodeTests: XCTestCase {
    private let english: Set<String> = [
        "the", "cache", "key", "is", "old", "use", "effect", "hook", "a", "sync", "front", "end", "of", "car", "ether", "in", "lab", "put", "it", "run",
        "cube", "control", "due", "date", "async", "function", "call", "fetch", "user", "profile", "then", "than", "either", "file", "files", "walk", "walked", "good", "great",
    ]
    private func isEnglish(_ w: String) -> Bool { english.contains(w) }

    private func speech(names: [String] = [], mixups: [Mixup] = []) -> CodeSpeech {
        CodeSpeech(hints: Hints(terms: CodeWords.all, names: names, mixups: mixups, isCode: true), vocabulary: [:], ids: [:], isReal: isEnglish)
    }

    func testFindsSpokenForms() {
        let s = speech(names: ["fetchUserProfile", "dueDate"])
        func found(_ text: String) -> [String] { s.matches(in: text.components(separatedBy: " "), isReal: isEnglish).found.map { "\($0.swap.heard)=\($0.swap.word)" } }
        XCTAssertEqual(found("Put it in the use effect hook."), ["use effect=useEffect"])
        XCTAssertEqual(found("Run cube control."), ["cube control=kubectl"])
        XCTAssertEqual(found("Call fetch user profile then."), ["fetch user profile=fetchUserProfile"])
        XCTAssertEqual(found("Put a, sync it."), [], "not across a comma")
        XCTAssertEqual(found("the useEffect hook"), [], "already right")
        XCTAssertEqual(found("push it to github"), ["github=GitHub"])
    }

    private func candidate(_ cost: Float, plain: Bool, toll: Double = 0, gain: Double) -> CodeSpeech.Candidate {
        .init(swap: .init(first: 1, last: 1, word: "iter", heard: "ether", cost: cost), plain: plain, toll: toll, gain: gain)
    }

    func testSoundAndSentenceHaveToAgree() {
        func taken(_ c: CodeSpeech.Candidate, judged: Bool = true) -> Bool { !CodeSpeech.choose([c], judged: judged).isEmpty }
        // Measured on a recording where "iter" was said and "ether" was heard.
        XCTAssertTrue(taken(candidate(3, plain: true, gain: 7.6)))
        XCTAssertFalse(taken(candidate(3, plain: true, gain: -4)), "ether in a lab")
        XCTAssertFalse(taken(candidate(9, plain: true, gain: 20)), "does not sound like it")
        XCTAssertFalse(taken(candidate(0, plain: true, toll: CodeSpeech.plainToll, gain: -0.6)), "the front end of the car")
        XCTAssertFalse(taken(candidate(0, plain: true, toll: CodeSpeech.pairToll, gain: 2.5)), "the due date is in May")
        XCTAssertTrue(taken(candidate(0, plain: true, toll: CodeSpeech.pairToll, gain: 6.6)))
        XCTAssertFalse(taken(candidate(1, plain: true, gain: 0), judged: false), "without a judge real words stay")
        XCTAssertTrue(taken(candidate(1, plain: false, gain: 0), judged: false))
    }

    func testForeignWordsNeedToLookAlike() {
        let s = speech()
        func kept(_ heard: String, _ said: String) -> Bool {
            !s.soundalikes([.init(first: 1, last: heard.split(separator: " ").count, word: said, heard: heard, cost: 3)], of: 9, settled: [], isReal: isEnglish).isEmpty
        }
        XCTAssertFalse(kept("Kann man pas,", "co pilot"))
        XCTAssertTrue(kept("gray doll", "gray dull"))
        XCTAssertTrue(kept("ether", "iter"))
    }

    func testWordListIsClean() {
        XCTAssertGreaterThan(CodeWords.all.count, 200)
        XCTAssertEqual(Set(CodeWords.all.map(\.text)).count, CodeWords.all.count, "listed twice")
        for t in CodeWords.all { XCTAssertFalse(t.text.isEmpty); XCTAssertFalse(t.said.contains("")) }
        XCTAssertTrue(CodeWords.contains("Iter"))
    }

    func testFindsNames() {
        let code = """
        const session_token = await loadSessionToken(userId); // reads the session token
        if (session_token) return parseHTMLBody(API_KEY_PREFIX, "aGVsbG8gd29ybGQgdGhpcw", "x9Kq2LmZ8vTr4WbN", 0xDEADBEEF);
        """
        XCTAssertEqual(CodeNames.find(in: code), ["session_token", "loadSessionToken", "userId", "parseHTMLBody", "API_KEY_PREFIX"])
        XCTAssertEqual(CodeNames.spoken("parseHTMLBody"), "parse html body")
        XCTAssertEqual(CodeNames.find(in: "An ordinary sentence, with nothing in it."), [])
        XCTAssertEqual(CodeNames.find(in: "oneTwo threeFour fiveSix", limit: 2).count, 2)
    }

    func testLearns() {
        var l = Lexicon()
        XCTAssertTrue(l.learn(heard: "ether", meant: "iter", isEnglish: isEnglish))
        XCTAssertEqual(l.words, ["iter"])
        XCTAssertEqual(l.mixups.map(\.phrase), ["ether"])
        XCTAssertEqual(l.replacements, [], "ether is a word, so it is never replaced blindly")
        XCTAssertFalse(l.learn(heard: "ether", meant: "iter", isEnglish: isEnglish) && l.mixups.count > 1)
        XCTAssertTrue(l.learn(heard: "a sync", meant: "async", isEnglish: isEnglish), "an ordinary word to macOS, still worth it")
        XCTAssertTrue(l.words.contains("async"))
        XCTAssertTrue(l.learn(heard: "Quen", meant: "Qwen", isEnglish: isEnglish))
        XCTAssertEqual(l.replacements.map(\.phrase), ["Quen"])
        // Two ordinary words: only the mix-up is kept.
        XCTAssertTrue(l.learn(heard: "then", meant: "than", isEnglish: isEnglish))
        XCTAssertFalse(l.words.contains("than"))
        for (a, b) in [("file", "files"), ("walk", "walked"), ("good", "great")] { XCTAssertFalse(l.learn(heard: a, meant: b, isEnglish: isEnglish), "\(a) to \(b)") }
        XCTAssertFalse(l.learn(heard: "than", meant: "then", isEnglish: isEnglish))
        XCTAssertFalse(l.mixups.contains { $0.phrase == "then" }, "taken back")
    }

    func testLearnsAsSoonAsTypingStops() {
        let said = "You could call the ether function again here.", fixed = "You could call the iter function again here."
        let ether = WordLearner.Fix(heard: "ether", corrected: "iter")
        var w = EditWatch(inserted: said)
        for step in ["ether", "eth", "", "i", "it"] { XCTAssertEqual(w.see(said.replacingOccurrences(of: "ether", with: step)), []) }
        XCTAssertEqual((0..<4).flatMap { _ in w.see(fixed) }, [.learn(ether)], "two seconds of quiet are enough")
        XCTAssertEqual((0..<9).flatMap { _ in w.see(fixed) }, [], "only once")
        XCTAssertEqual(w.finish(), [])
        // Sent right after the correction, before the field was quiet.
        var quick = EditWatch(inserted: said)
        XCTAssertEqual(quick.see(said) + quick.see(fixed), [])
        XCTAssertEqual(quick.finish(), [.learn(ether)])
    }

    /// What is learned when `inserted` went into a field after `before`, and was then changed to `fixed`.
    private func learned(_ inserted: String, _ fixed: String, before: String = "", after: String = "") -> [EditWatch.Event] {
        var w = EditWatch(inserted: inserted)
        return w.see(before + inserted + after) + (0..<4).flatMap { _ in w.see(before + fixed + after) } + w.finish()
    }

    func testFindsTheRightSentenceAmongSimilarOnes() {
        let earlier = "Save the vectors in Qdrant. Quadrant. "
        XCTAssertEqual(learned("The vectors are the pi quadrant.", "The vectors are the pyqdrant.", before: earlier), [.learn(.init(heard: "pi quadrant", corrected: "pyqdrant"))])
        XCTAssertEqual(learned("Save the vectors in quadrant.", "Save the vectors in Qdrant.", before: "Save the vectors in quadrant. ", after: " Save the vectors."), [.learn(.init(heard: "quadrant", corrected: "Qdrant"))])
        // The field was not seen before the change.
        XCTAssertEqual(WordLearner.fixes(inserted: "The vectors are the pi quadrant.", field: earlier + "The vectors are the pyqdrant."), [.init(heard: "pi quadrant", corrected: "pyqdrant")])
    }

    func testJudgesRepeatedMistakesTogether() {
        let words = "It is the pi quadrant, pi quadrant.".components(separatedBy: " ")
        let all = speech(mixups: [Mixup(phrase: "pi quadrant", replacement: "pyqdrant")]).matches(in: words, isReal: { _ in true }).found
        XCTAssertEqual(all.count, 2)
        for c in all {
            let v = CodeSpeech.versions(c, among: all, in: words)
            XCTAssertEqual(v.new, "It is the pyqdrant, pyqdrant."); XCTAssertEqual(v.count, 2)
        }
        XCTAssertEqual(CodeSpeech.versions(all[0], in: words).new, "It is the pyqdrant, pi quadrant.")
    }

    func testLearnsFromVeryShortDictations() {
        XCTAssertEqual(learned("Quadrant.", "Qdrant."), [.learn(.init(heard: "Quadrant", corrected: "Qdrant"))])
        XCTAssertEqual(learned("Pi quadrant.", "PyQdrant.", before: "Save it. "), [.learn(.init(heard: "Pi quadrant", corrected: "PyQdrant"))])
        XCTAssertEqual(learned("Quadrant.", "Something else."), [], "a new thought")
        XCTAssertEqual(learned("Quadrant.", "", before: "Save it. "), [], "deleted")
        XCTAssertEqual(learned("Yes.", "Yes, and tell them that it is done."), [])
    }

    func testFollowsAChangedCorrection() {
        let said = "You could call the ether function again here."
        func text(_ w: String) -> String { said.replacingOccurrences(of: "ether", with: w) }
        var w = EditWatch(inserted: said)
        XCTAssertEqual((0..<4).flatMap { _ in w.see(text("other")) }, [.learn(.init(heard: "ether", corrected: "other"))])
        XCTAssertEqual((0..<4).flatMap { _ in w.see(text("iter")) }, [.forget(.init(heard: "ether", corrected: "other")), .learn(.init(heard: "ether", corrected: "iter"))])
        XCTAssertEqual((0..<4).flatMap { _ in w.see("Something else that is typed after sending it") }, [], "sending is not taking back")
        XCTAssertEqual((0..<4).flatMap { _ in w.see(said) }, [.forget(.init(heard: "ether", corrected: "iter"))])
    }

    func testTakesBackOnlyWhatWasLearned() {
        var l = Lexicon(); l.add(word: "Qwen")
        let old = l
        _ = l.learn(heard: "ether", meant: "iter", isEnglish: isEnglish)
        l.takeBack(heard: "ether", meant: "iter", to: old)
        XCTAssertEqual(l, old)
        _ = l.learn(heard: "Quen", meant: "Qwen", isEnglish: isEnglish)
        l.takeBack(heard: "Quen", meant: "Qwen", to: old)
        XCTAssertEqual(l, old, "the word was there before")
    }

    func testCorrectionsOfSeveralWords() {
        XCTAssertEqual(WordLearner.fixes(inserted: "Then run cube control to list them", field: "Then run kubectl to list them"), [.init(heard: "cube control", corrected: "kubectl")])
        XCTAssertEqual(WordLearner.fixes(inserted: "a function like ether that applies it", field: "a function like iter that applies it"), [.init(heard: "ether", corrected: "iter")])
        XCTAssertEqual(WordLearner.fixes(inserted: "send me the big file now", field: "send me the file now"), [])
    }

    @MainActor func testSpellingLeavesDecidedWordsAlone() async {
        let real: @MainActor @Sendable (String) -> Bool = { ["it", "can", "ingest", "data"].contains($0) }
        let fixed = await Spelling.fix("It can ingest data.", words: ["Inngest"], isRealWord: real)
        XCTAssertEqual(fixed, "It can Inngest data.")
        let left = await Spelling.fix("It can ingest data.", words: ["Inngest"], decided: ["ingest"], isRealWord: real)
        XCTAssertEqual(left, "It can ingest data.")
    }

    func testJudgeIsToldWhatItCannotKnow() {
        var l = Lexicon(); _ = l.learn(heard: "quadrant", meant: "Qdrant", isEnglish: { $0 == "quadrant" })
        let h = Hints(settings: AppSettings(), lexicon: l, category: .ai)
        let c = CodeSpeech.Candidate(swap: .init(first: 0, last: 0, word: "Qdrant", heard: "quadrant", cost: 0), plain: true)
        XCTAssertTrue(CodeSpeech.lead([c], hints: h).contains("Qdrant"))
        XCTAssertFalse(CodeSpeech.lead([], hints: h).contains("Qdrant"))
    }

    func testProofNoticesOtherChanges() {
        func damage(_ a: String, _ b: String) -> [String] { Proof.damage(before: a, after: b, heard: "ether", meant: "iter") }
        XCTAssertEqual(damage("a function like ether here", "a function like iter here"), [])
        XCTAssertEqual(damage("a function like either here", "a function like iter here"), [], "close enough to be the same mistake")
        XCTAssertEqual(damage("the water is cold", "the iter is cold"), ["water → iter"])
        XCTAssertEqual(damage("use ether and copy it", "use iter and Copilot"), ["copy it → Copilot"])
        XCTAssertEqual(damage("same as before", "same as before"), [])
    }

    func testCorrectingTwiceWidensTheLine() {
        var l = Lexicon()
        for sound in [-19.0, -12, -15] { _ = l.learn(heard: "ether", meant: "iter", sound: sound, isEnglish: isEnglish) }
        XCTAssertEqual(l.mixups.map(\.sound), [-12])
    }

    func testSoundLine() {
        // Measured: "iter" said on purpose leans -19 to -13, "ether" -4 to -3.
        XCTAssertEqual(CodeSpeech.soundToll(leaning: -19, line: -19.5), 0)
        XCTAssertGreaterThan(CodeSpeech.soundToll(leaning: -4, line: -19.5), 7)
        let s = speech(mixups: [Mixup(phrase: "ether", replacement: "iter", sound: -19)])
        XCTAssertEqual(s.matches(in: ["use", "ether", "in", "a", "lab"], isReal: isEnglish).found.first?.line, -19)
    }

    func testOldDictionaryStillOpens() throws {
        let l = try JSONDecoder().decode(Lexicon.self, from: Data(#"{"words": ["Uni Saarland"], "replacements": [], "snippets": []}"#.utf8))
        XCTAssertEqual(l.words, ["Uni Saarland"]); XCTAssertEqual(l.mixups, [])
        let s = try JSONDecoder().decode(AppSettings.self, from: Data("{\"version\": 2}".utf8))
        XCTAssertEqual(s.codeWords, .coding); XCTAssertTrue(s.screenNames)
    }

    func testListensOnlyWhereCodeIsWritten() {
        var s = AppSettings(); var l = Lexicon(); l.add(word: "Qwen")
        XCTAssertEqual(Hints(settings: s, lexicon: l, category: .messages).terms.map(\.text), ["Qwen"])
        XCTAssertGreaterThan(Hints(settings: s, lexicon: l, category: .ai).terms.count, 200)
        s.codeWords = .off
        XCTAssertEqual(Hints(settings: s, lexicon: l, category: .code).terms.map(\.text), ["Qwen"])
        s.codeWords = .everywhere
        XCTAssertGreaterThan(Hints(settings: s, lexicon: l, category: .messages).terms.count, 200)
        XCTAssertEqual(AppCategory.of(bundleID: "com.todesktop.230313mzl4w4u92"), .ai)
    }
}

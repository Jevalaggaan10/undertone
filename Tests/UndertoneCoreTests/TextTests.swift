import XCTest
@testable import UndertoneCore

final class TextPipelineTests: XCTestCase {
    func check(_ input: String, _ expected: String, line: UInt = #line) {
        XCTAssertEqual(TextPipeline.clean(input), expected, line: line)
    }

    func testFillers() {
        check("Um, so I think we should, uh, meet.", "I think we should meet.")
        check("Uh the build is broken.", "The build is broken.")
        check("It was, like, really slow.", "It was really slow.")
        check("I like this. You know the answer.", "I like this. You know the answer.")
        check("The umbrella hummed.", "The umbrella hummed.")
    }

    func testStutters() {
        check("I I want the the file.", "I want the file.")
        check("He had had enough and that that was that.", "He had had enough and that that was that.")
    }

    func testCorrections() {
        check("Meet at two, no wait, three pm.", "Meet at 3 PM.")
        check("Ship it on Monday, I mean Tuesday.", "Ship it on Tuesday.")
        check("I'm sorry two people are missing.", "I'm sorry 2 people are missing.")
        check("Keep this. Remove the header. Scratch that. Remove the footer.", "Keep this. Remove the footer.")
    }

    func testLayout() {
        check("Hello. New line. How are you?", "Hello.\nHow are you?")
        check("Intro done. New paragraph. next bit", "Intro done.\n\nNext bit")
        check("Add a new line of code.", "Add a new line of code.")
        check("Is it done question mark", "Is it done?")
    }

    func testLists() {
        check("I need number one, milk. Number two, eggs. Number three, bread.", "I need:\n\n1. Milk\n2. Eggs\n3. Bread")
        check("First, open the app. Second, press the key. Finally, speak.", "1. Open the app\n2. Press the key\n3. Speak")
        check("Check two things. One, the login page. And two, the signup page.", "Check 2 things:\n\n1. The login page\n2. The signup page")
        check("I've been to Rome. I've been to Oslo. I've been to Bern. Where next?", "I've been to:\n\n- Rome\n- Oslo\n- Bern\n\nWhere next?")
        check("I need milk, eggs, bread, butter, and jam.", "I need:\n\n- Milk\n- Eggs\n- Bread\n- Butter\n- Jam")
        check("The steps are first open it, second run it, and finally read it.", "The steps are:\n\n1. Open it\n2. Run it\n3. Read it")
        check("I've been to Rome, I've been to Oslo, I've been to Bern.", "I've been to:\n\n- Rome\n- Oslo\n- Bern")
        // Counting words in ordinary sentences are not lists.
        check("We are number one in the league.", "We are number one in the league.")
        check("First we ate, then we went home.", "First we ate, then we went home.")
        check("I came second in the race and first in the swim.", "I came second in the race and first in the swim.")
        check("I bought milk, eggs, and bread.", "I bought milk, eggs, and bread.")
    }

    func testLikeAndOpeners() {
        check("Like, I want to use like the new one.", "I want to use the new one.")
        check("I like this. It looks like rain, something like that.", "I like this. It looks like rain, something like that.")
        check("I also like the red one and people like the blue one.", "I also like the red one and people like the blue one.")
        check("Okay, so what is it? And also what now?", "Okay, what is it? Also what now?")
        check("So far so good.", "So far so good.")
        check("I'm gonna go because I wanna see it.", "I'm going to go because I want to see it.")
    }

    func testNumbers() {
        check("It costs twenty five dollars and grew ten percent.", "It costs $25 and grew 10%.")
        check("No one knows, but one of them does.", "No one knows, but one of them does.")
        check("There were thirty thousand people and one point five billion cells.", "There were 30,000 people and 1.5 billion cells.")
        check("Come at two thirty pm on the twenty third for example.", "Come at 2:30 PM on the 23rd for example.")
        check("It was made in two thousand twenty five.", "It was made in 2025.")
        check("Give me one second.", "Give me one second.")
    }

    func testMarks() {
        check("Remove the comma please.", "Remove the comma please.")
        check("Dear Sam comma thanks colon see below", "Dear Sam, thanks: see below")
        check("Open index dot ts now.", "Open index.ts now.")
    }

    func testParagraphsOnlyWhenLong() {
        let short = (0..<6).map { "Topic \($0) is a sentence with some more words inside it." }.joined(separator: " ")
        XCTAssertEqual(TextPipeline.clean(short), short)
        let long = (0..<16).map { "Topic \($0) is a sentence with some more words inside it." }.joined(separator: " ")
        let out = TextPipeline.clean(long)
        XCTAssertTrue(out.contains("\n\n"))
        XCTAssertEqual(out.replacingOccurrences(of: "\n\n", with: " "), long)
    }

    func testHTML() {
        XCTAssertNil(Layout.html("plain text"))
        XCTAssertEqual(Layout.html("Buy:\n\n- a < b\n- c"), "<meta charset=\"utf-8\"><p>Buy:</p><ul><li>a &lt; b</li><li>c</li></ul>")
    }

    func testAddresses() {
        check("Mail sam at example dot com today.", "Mail sam@example.com today.")
        check("Connect the dot to the line.", "Connect the dot to the line.")
    }

    func testReplacementsAndSnippets() {
        var o = TextPipeline.Options()
        o.replacements = [.init(phrase: "claud", replacement: "Claude"), .init(phrase: "claud code", replacement: "Claude Code")]
        XCTAssertEqual(TextPipeline.clean("Open claud code and claudia.", options: o), "Open Claude Code and claudia.")
        let s = [Replacement(phrase: "my sign off", replacement: "Best,\n$1 Sam")]
        XCTAssertEqual(TextPipeline.expandSnippets("My sign off.", s), "Best,\n$1 Sam")
        XCTAssertEqual(TextPipeline.expandSnippets("Thanks. my sign off", s), "Thanks. Best,\n$1 Sam")
    }

    func testStyles() {
        XCTAssertEqual(TextPipeline.apply(style: .casual, to: "See you soon."), "See you soon")
        XCTAssertEqual(TextPipeline.apply(style: .automatic, to: "See you soon.", inMessages: true), "See you soon")
        XCTAssertEqual(TextPipeline.apply(style: .automatic, to: "See you soon."), "See you soon.")
        XCTAssertEqual(TextPipeline.apply(style: .excited, to: "See you soon."), "See you soon!")
        XCTAssertEqual(TextPipeline.apply(style: .relaxed, to: "I sent the API docs."), "i sent the API docs")
    }

    func testFit() {
        let f = { (s: String, b: String?, a: String?) in TextPipeline.fit(s, into: CursorContext(before: b, after: a)) }
        XCTAssertEqual(f("The plan works.", "I think", nil), " the plan works.")
        XCTAssertEqual(f("Next step.", "Done.", nil), " Next step.")
        XCTAssertEqual(f("London is big.", "I think ", nil), "London is big.")
        XCTAssertEqual(f("The red.", "We want ", "car"), "the red ")
        XCTAssertEqual(f("Hello.", "", ""), "Hello.")
        XCTAssertEqual(f("Hello.", "line\n", ""), "Hello.")
        XCTAssertEqual(TextPipeline.fit("More.", into: .init(), followsOwnText: true), " More.")
    }
}

final class CleanupGuardTests: XCTestCase {
    func testRejectsAnswers() {
        let said = "can you write me a python function that sorts a list"
        XCTAssertNotEqual(CleanupGuard.check(original: said, candidate: "def sort_list(lst):\n    return sorted(lst)"), .accept)
        XCTAssertNotEqual(CleanupGuard.check(original: "what is the capital of France", candidate: "Paris."), .accept)
        XCTAssertEqual(CleanupGuard.check(original: said, candidate: "Can you write me a Python function that sorts a list?"), .accept)
    }

    func testCorrectionsAndSafety() {
        let said = "so i think we should meet at two no wait three pm on friday and discuss the budget"
        XCTAssertEqual(CleanupGuard.check(original: said, candidate: "I think we should meet at 3 pm on Friday and discuss the budget."), .accept)
        XCTAssertEqual(CleanupGuard.check(
            original: "delete the users table no sorry not the users table the sessions table",
            candidate: "Delete the sessions table."), .accept)
        XCTAssertNotEqual(CleanupGuard.check(
            original: "actually we need to talk about the budget and the hiring plan and the office move and also the launch date before friday",
            candidate: "We need to talk before Friday."), .accept)
        XCTAssertEqual(CleanupGuard.check(original: "it is due on march third", candidate: "It is due on March 3rd."), .accept)
        XCTAssertNotEqual(CleanupGuard.check(original: "do not delete the table", candidate: "Do delete the table."), .accept)
        XCTAssertNotEqual(CleanupGuard.check(original: "send 50 to him please now", candidate: "Send 500 to him please now."), .accept)
    }
}

final class TidierTests: XCTestCase {
    func testPiecesRejoinAndStayStable() {
        let sentence = "This sentence has about ten words in it for the test. "
        let short = String(repeating: sentence, count: 5), long = String(repeating: sentence, count: 9)
        XCTAssertEqual(Tidier.pieces(long).joined(), long)
        XCTAssertEqual(Tidier.pieces(short).first, Tidier.pieces(long).first)
    }
    func testCorrectionStaysWithWhatItCorrects() {
        let t = String(repeating: "one two three four five six seven eight nine ten. ", count: 4) + "Make it blue. Actually no, green."
        XCTAssertTrue(Tidier.pieces(t).contains { $0.contains("blue. Actually") })
    }
    func testOpenerComesBack() {
        XCTAssertEqual(Tidier.keepOpener(of: "Okay, what is it?", in: "What is it?"), "Okay, what is it?")
        XCTAssertEqual(Tidier.keepOpener(of: "What is it?", in: "What is it?"), "What is it?")
    }
    func testPressEnterAndOtherLanguages() async {
        var s = AppSettings(); s.pressEnterCommand = true; s.cleanup = .rules
        let f = Finisher(settings: s, lexicon: Lexicon())
        let r = await f.finish("Run the tests. Press enter.", category: .ai)
        XCTAssertTrue(r.pressReturn); XCTAssertEqual(r.text, "Run the tests")
        let pt = await f.finish("Eu quero um café e um pão para o meu amigo.", category: .other)
        XCTAssertEqual(pt.text, "Eu quero um café e um pão para o meu amigo.")
    }
    @MainActor func testDictionaryNearMisses() async {
        let real: @MainActor @Sendable (String) -> Bool = { ["ask", "about", "the", "quiet", "model", "well"].contains($0) }
        let a = await Spelling.fix("Ask Quen about the model.", words: ["Qwen"], isRealWord: real)
        XCTAssertEqual(a, "Ask Qwen about the model.")
        let b = await Spelling.fix("Ask about the quiet model.", words: ["Quilt"], isRealWord: real)
        XCTAssertEqual(b, "Ask about the quiet model.")
    }
    func testNamesAreQuick() async {
        let letters = "brqutonavelishkomdarwex", endings = ["a", "en", "ov", "is"]
        var names: [String] = []
        for i in 0..<60 { names.append(String(letters.dropFirst(i % 12).prefix(6 + i % 5)) + endings[i % 4]) }
        let text = Array(repeating: "please send the report zabrooken", count: 6).joined(separator: " ")
        let t0 = Date()
        for _ in 0..<5 { _ = await Spelling.fix(text, words: names, isRealWord: { $0 != "zabrooken" }) }
        // Generous, because tests run unoptimised.
        XCTAssertLessThan(Date().timeIntervalSince(t0) / 5, 0.15)
    }
    func testNamesBySound() async {
        let known: Set<String> = ["i", "study", "at", "am", "from", "so", "try", "island", "the", "land", "is", "united", "universal", "a", "we", "met", "in", "ask", "labs", "tail", "scale", "i'm", "Hawaii", "Zealand", "Finland", "pizza"]
        func fix(_ s: String) async -> String {
            await Spelling.fix(s, words: ["Uni Saarland", "Occam Labs", "Siobhan", "Tailscale", "Zalando", "Huawei"], isRealWord: { known.contains($0) })
        }
        // Heard by two speech models from one speaker who said "Uni Saarland" every time.
        for (heard, wanted) in [
            ("I study at Unizaland.", "I study at Uni Saarland."), ("Unizalan", "Uni Saarland"),
            ("I am from Muniz Island, so try", "I am from Uni Saarland, so try"), ("Ask OCAM Labs.", "Ask Occam Labs."),
            ("Try tail scale.", "Try Tailscale."), ("Unizaland's land", "Uni Saarland's land"),
        ] {
            let got = await fix(heard)
            XCTAssertEqual(got, wanted)
        }
        for s in ["We met at Uni Saarland.", "the United Island", "a universal land", "I am from Zealand.", "We met in Finland.", "I'm a Zalando student.", "the Hawaii pizza", "Zalando's land"] {
            let got = await fix(s)
            XCTAssertEqual(got, s)
        }
    }
}

final class VoiceActivityTests: XCTestCase {
    func noise(_ n: Int, _ level: Float) -> [Float] { (0..<n).map { _ in Float.random(in: -level...level) } }
    func testFindsQuietEnding() {
        var v = VoiceActivity()
        v.add(noise(16_000, 0.0003))
        XCTAssertFalse(v.heardSpeech)
        v.add(noise(16_000, 0.1)); v.add(noise(8_000, 0.0003))
        XCTAssertEqual(v.silence, 0.5, accuracy: 0.05)
        v.add(noise(3_200, 0.004)); v.add(noise(3_200, 0.0003))
        XCTAssertEqual(v.silence, 0.2, accuracy: 0.05)
    }
}

final class HotkeyMachineTests: XCTestCase {
    func testHold() {
        var m = HotkeyMachine()
        XCTAssertEqual(m.keyDown(at: 0), .start)
        XCTAssertEqual(m.keyUp(at: 2), .finish)
        XCTAssertEqual(m.state, .idle)
    }
    func testDoubleTapThenFinish() {
        var m = HotkeyMachine()
        XCTAssertEqual(m.keyDown(at: 0), .start)
        XCTAssertEqual(m.keyUp(at: 0.1), .none)
        XCTAssertEqual(m.keyDown(at: 0.25), .lock)
        XCTAssertEqual(m.keyUp(at: 0.3), .none)
        XCTAssertEqual(m.tapExpired(at: 1), .none)
        XCTAssertEqual(m.keyDown(at: 9), .finish)
        XCTAssertEqual(m.keyUp(at: 9.1), .none)
        XCTAssertEqual(m.keyDown(at: 10), .start)
    }
    func testSingleTapCancels() {
        var m = HotkeyMachine()
        _ = m.keyDown(at: 0); _ = m.keyUp(at: 0.1)
        XCTAssertEqual(m.tapExpired(at: 0.45), .cancel)
    }
    func testShortcutCancelsOnlyEarly() {
        var m = HotkeyMachine()
        _ = m.keyDown(at: 0)
        XCTAssertEqual(m.otherKey(at: 0.2), .cancel)
        _ = m.keyDown(at: 5)
        XCTAssertEqual(m.otherKey(at: 7), .none)
        XCTAssertEqual(m.space(), .lock)
        XCTAssertEqual(m.escape(), .cancel)
    }
}

final class WordLearnerTests: XCTestCase {
    func testLearnsSpelling() {
        let f = WordLearner.fixes(inserted: "Please ask Maria Lopez about Quen today",
                                  field: "Hi. Please ask Maria Lopez about Qwen today")
        XCTAssertEqual(f, [.init(heard: "Quen", corrected: "Qwen")])
        XCTAssertEqual(WordLearner.fixes(inserted: "push it to github now", field: "push it to GitHub now").first?.corrected, "GitHub")
    }
    func testIgnoresRewording() {
        XCTAssertEqual(WordLearner.fixes(inserted: "the meeting is good", field: "the meeting is excellent"), [])
        XCTAssertEqual(WordLearner.fixes(inserted: "send the file now", field: "something else entirely here"), [])
    }
}

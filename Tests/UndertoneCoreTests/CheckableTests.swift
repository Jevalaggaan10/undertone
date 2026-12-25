import XCTest
@testable import UndertoneCore

final class BehaviourTests: XCTestCase {
    func testEveryExample() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../spec/behaviour.txt")
        let all = Behaviour.examples(try String(contentsOf: url, encoding: .utf8))
        XCTAssertGreaterThan(all.count, 30)
        for e in all { XCTAssertEqual(e.got, e.typed, "spec/behaviour.txt line \(e.line)") }
    }
}

final class ReceiptTests: XCTestCase {
    func words(_ s: String) -> [SpokenWord] {
        s.split(separator: " ").enumerated().map { SpokenWord(text: String($0.element), start: Double($0.offset), end: Double($0.offset) + 0.5) }
    }
    func testAccountsForEveryWord() {
        let r = Receipt(said: words("Um, I need twenty five dollars, uh, today."), typed: "I need $25 today.")
        XCTAssertEqual(r.lines.count, 8)
        XCTAssertEqual(r.lines.map(\.fate), [.removed, .kept, .kept, .removed, .removed, .removed, .changed("$25"), .kept].enumerated().map { i, f in
            i == 5 ? .removed : f
        })
        XCTAssertEqual(r.removed, 4)
    }
    func testListsAndEmpty() {
        let r = Receipt(said: words("Number one, milk. Number two, eggs."), typed: "1. Milk\n2. Eggs")
        XCTAssertEqual(r.lines.filter { $0.fate == .kept }.map(\.word.text), ["milk.", "eggs."])
        XCTAssertEqual(Receipt(said: words("um uh"), typed: "").removed, 2)
        XCTAssertEqual(Receipt(said: [], typed: "x").lines.count, 0)
    }
}

final class VoiceFixTests: XCTestCase {
    func testFixes() {
        let last = "Ask Quen about the meeting on Tuesday."
        XCTAssertEqual(VoiceFix.apply("No, I said Qwen.", to: last), .init(text: "Ask Qwen about the meeting on Tuesday.", learned: "Qwen", misheard: "Quen"))
        XCTAssertEqual(VoiceFix.apply("Change Tuesday to Friday.", to: last)?.text, "Ask Quen about the meeting on Friday.")
        XCTAssertEqual(VoiceFix.apply("Scratch that.", to: last)?.text, "")
        XCTAssertEqual(VoiceFix.apply("Not Tuesday, but Friday", to: last)?.text, "Ask Quen about the meeting on Friday.")
    }
    func testNamesOfSeveralWords() {
        let last = "Ask Marcus about the meeting."
        XCTAssertEqual(VoiceFix.apply("No, I said Markus Weber.", to: last)?.text, "Ask Markus Weber about the meeting.")
        XCTAssertEqual(VoiceFix.apply("I said cloud code", to: "Open Claude Code now.")?.text, "Open cloud code now.")
        XCTAssertEqual(VoiceFix.apply("Change the meeting to the party", to: last)?.text, "Ask Marcus about the party.")
    }
    func testRemembersWhatWasMisheard() {
        XCTAssertEqual(VoiceFix.apply("No, I said Uni Saarland.", to: "I study at Unizaland."),
                       .init(text: "I study at Uni Saarland.", learned: "Uni Saarland", misheard: "Unizaland"))
    }
    func testLeavesOrdinarySpeechAlone() {
        let last = "Make the button blue."
        for s in ["Change the header to a footer.", "I said that yesterday to everyone in the room and nobody listened to me at all.",
                  "Then move it left.", "I meant every word."] {
            XCTAssertNil(VoiceFix.apply(s, to: last), s)
        }
    }
    func testSmallestEdit() {
        let e = VoiceFix.edit(from: "see you Tuesday.", to: "see you Friday.")
        XCTAssertEqual(e.delete, 8); XCTAssertEqual(e.insert, "Friday.")
        XCTAssertEqual(VoiceFix.edit(from: "abc 👍🏽", to: "").delete, 5)
    }
}

final class SpeechHabitsTests: XCTestCase {
    func testCounts() {
        let d = Dictation(raw: "Um, so I like, like the the red one, you know.", text: "I like the red one.", seconds: 6)
        let h = SpeechHabits([d, Dictation(raw: "Um failed", status: "failed")])
        XCTAssertEqual(h.words, 11); XCTAssertEqual(h.pace, 110, accuracy: 0.1)
        XCTAssertEqual(h.habits.first { $0.phrase == "um" }?.count, 1)
        XCTAssertEqual(h.habits.first { $0.phrase == "like" }?.count, 1)
        XCTAssertEqual(h.rate, 300 / 11, accuracy: 0.1)
        XCTAssertEqual(SpeechHabits([]).rate, 0)
    }
}

import XCTest
@testable import UndertoneCore

final class GermanTests: XCTestCase {
    func testCleansGerman() {
        for (said, typed) in [
            ("Ähm, ich wollte fragen, ob wir uns morgen treffen.", "Ich wollte fragen, ob wir uns morgen treffen."),
            ("Ich habe, äh, die Unterlagen geschickt.", "Ich habe die Unterlagen geschickt."),
            ("Wir treffen uns am Montag, nein, am Dienstag vor der Mensa.", "Wir treffen uns am Dienstag vor der Mensa."),
            ("Der Zug kommt um drei, nein, Entschuldigung, um vier Uhr an.", "Der Zug kommt um vier Uhr an."),
            ("Kannst du mir bitte die die Rechnung schicken?", "Kannst du mir bitte die Rechnung schicken?"),
            ("Er hat gesagt, dass er, ähm, dass er später kommt.", "Er hat gesagt, dass er später kommt."),
            ("Ich brauche, im, drei Sachen im Supermarkt.", "Ich brauche drei Sachen im Supermarkt."),
            ("Ich, ich weiß nicht, ob das klappt.", "Ich weiß nicht, ob das klappt."),
            ("Hallo. Neue Zeile. Wie geht es dir?", "Hallo.\nWie geht es dir?"),
        ] { XCTAssertEqual(German.clean(said), typed) }
    }

    func testLeavesCorrectGermanAlone() {
        for s in [
            "Das sind die Leute, die die Rechnung bezahlt haben.", "Nein, am Montag habe ich keine Zeit.",
            "Kommst du heute oder morgen?", "Ich glaube, dass das das Problem ist.", "Er kommt um drei und sie um vier Uhr.",
        ] { XCTAssertEqual(German.clean(s), s) }
    }

    private func swap(_ first: Int, _ last: Int, _ heard: String, _ word: String, _ cost: Float) -> MixedSpeech.Swap {
        .init(first: first, last: last, word: word, heard: heard, cost: cost)
    }

    func testChoosesOnlyWhatFits() {
        let english: Set<String> = ["animal", "dung", "caution", "yes", "uh", "i", "learned", "my", "laptop", "this", "part"]
        func chosen(_ s: MixedSpeech.Swap, of words: Int = 9) -> Bool {
            !MixedSpeech.choose([s], of: words, names: ["Uni Saarland"]) { english.contains($0) }.isEmpty
        }
        XCTAssertTrue(chosen(swap(5, 6, "animal dung", "Anmeldung", 3.5)))
        XCTAssertTrue(chosen(swap(3, 3, "Kandigang", "Kündigung", 5.5)))
        XCTAssertFalse(chosen(swap(3, 3, "caution", "Kaution", 5.5)), "a real word needs a closer match")
        XCTAssertFalse(chosen(swap(0, 0, "Yes.", "Käse", 1), of: 1), "no sentence around it")
        XCTAssertFalse(chosen(swap(2, 2, "uh,", "ich weiß nicht", 1)), "too short for a phrase")
        XCTAssertFalse(chosen(swap(0, 3, "I learned my laptop.", "Fernbedienung", 1)), "four words are not one")
        XCTAssertFalse(chosen(swap(0, 1, "this part.", "bis bald", 3.4)), "phrases need the closest match")
        XCTAssertTrue(chosen(swap(4, 5, "Unis Island.", "Uni Saarland", 2.9)), "a dictionary name is not a phrase")
    }

    func testBestSwapWinsWhereTwoOverlap() {
        let s = MixedSpeech.choose([swap(2, 3, "Kandi gang", "Kundgebung", 4), swap(3, 3, "gang", "Gang", 0), swap(2, 3, "Kandi gang", "Kündigung", 1)], of: 8, names: []) { _ in false }
        XCTAssertEqual(s.map(\.word), ["Kündigung"])
    }

    func testPutsWordsBackWithTheirMarks() {
        let m = MixedSpeech(vocabulary: [10: "▁The", 11: "▁clo", 12: "ser", 13: "▁is", 14: "▁here", 15: "."], words: [])
        let tokens = [10, 11, 12, 13, 14, 15]
        XCTAssertEqual(MixedSpeech.apply([swap(1, 1, "closer", "Klausur", 1), swap(3, 3, "here.", "genau", 1)], to: tokens, m.vocabulary), "The Klausur is genau.")
        XCTAssertEqual(MixedSpeech.apply([swap(0, 0, "The", "genau", 1)], to: tokens, m.vocabulary), "Genau closer is here.")
    }

    func testTextJoinsBytes() {
        XCTAssertEqual(MixedSpeech.text([10, 11, 12, 13], [10: "▁B", 11: "<0xC3>", 12: "<0xBC>", 13: "ro"]), "Büro")
    }

    func testWordListIsClean() {
        XCTAssertEqual(Set(GermanWords.all.map { $0.lowercased() }).count, GermanWords.all.count, "listed twice")
        XCTAssertGreaterThan(GermanWords.all.count, 700)
        for w in GermanWords.all { XCTAssertGreaterThanOrEqual(w.count, 4, w) }
    }

    func testOldSettingsFollowTheMac() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data("{\"version\": 2}".utf8))
        XCTAssertEqual(s.mixesGerman, AppSettings().mixesGerman)
        XCTAssertFalse(try JSONDecoder().decode(AppSettings.self, from: Data("{\"mixesGerman\": false}".utf8)).mixesGerman)
    }
}

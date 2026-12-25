import XCTest
@testable import UndertoneCore

final class StoreTests: XCTestCase {
    func testHistoryRoundTripAndSearch() {
        let h = History(path: ":memory:")
        h.save(Dictation(id: "a", app: "Notes", raw: "um hi", text: "Hi 100%", seconds: 30, words: 60, latencyMs: 90))
        h.save(Dictation(id: "b", date: Date().addingTimeInterval(-86_400), text: "Older 'quoted' text", seconds: 30, words: 60, latencyMs: 110))
        XCTAssertEqual(h.recent().map(\.id), ["a", "b"])
        XCTAssertEqual(h.recent(matching: "100%").map(\.id), ["a"])
        XCTAssertEqual(h.recent(matching: "%").map(\.id), ["a"])
        XCTAssertEqual(h.recent(matching: "'quoted'").map(\.id), ["b"])
        let s = h.stats()
        XCTAssertEqual(s.words, 120); XCTAssertEqual(s.streak, 2); XCTAssertEqual(s.wordsPerMinute, 120, accuracy: 0.1)
        h.delete(id: "a")
        XCTAssertEqual(h.recent().count, 1)
    }

    func testOldSettingsFilesStillLoad() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"hotkey":"rightOption","future":1,"model":"gone"}"#.utf8))
        XCTAssertEqual(s.hotkey, .rightOption); XCTAssertEqual(s.model, .nano); XCTAssertEqual(s.audioDays, 7)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(s, back)
        var mine = s; mine.model = .ultra
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(mine)).model, .ultra)
    }

    func testCategories() {
        XCTAssertEqual(AppCategory.of(bundleID: "com.anthropic.claudefordesktop"), .ai)
        XCTAssertEqual(AppCategory.of(bundleID: "net.whatsapp.WhatsApp"), .messages)
        XCTAssertEqual(AppCategory.of(bundleID: nil), .other)
    }

    func testCustomServerNeedsHTTPS() async {
        var s = AppSettings(); s.rewriter = .custom; s.customURL = "http://example.com/v1"; s.customModel = "x"
        do { _ = try await Rewriter(settings: s, apiKey: "k").edit(selection: "a", instruction: "b"); XCTFail("sent in the clear") }
        catch { XCTAssertTrue(error.localizedDescription.contains("https")) }
    }

    func testTimeoutReturnsPromptly() async {
        let t = Date()
        let r = try? await withTimeout(0.1) { try await Task.sleep(nanoseconds: 3_000_000_000); return 1 }
        XCTAssertNil(r); XCTAssertLessThan(Date().timeIntervalSince(t), 1)
        // Work that never checks for cancellation must not hold up the result either.
        let t2 = Date()
        let r2 = try? await withTimeout(0.1) { () -> Int in
            await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 2) { c.resume(returning: 1) } }
        }
        XCTAssertNil(r2); XCTAssertLessThan(Date().timeIntervalSince(t2), 1)
    }
}

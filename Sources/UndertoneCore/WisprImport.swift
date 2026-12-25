import Foundation
import SQLite3

/// Reads a user's own dictionary and snippets out of a local Wispr Flow install. Read-only.
public enum WisprImport {
    public static var database: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wispr Flow/flow.sqlite")
    }
    public static var isAvailable: Bool { FileManager.default.fileExists(atPath: database.path) }

    public static func merge(into lexicon: inout Lexicon, from url: URL = database) -> Int {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_close(db) }
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(
            db, "SELECT phrase, replacement, isSnippet FROM Dictionary WHERE isDeleted=0", -1, &s, nil) == SQLITE_OK
        else { return 0 }
        defer { sqlite3_finalize(s) }
        var added = 0
        while sqlite3_step(s) == SQLITE_ROW {
            let phrase = sqlite3_column_text(s, 0).map { String(cString: $0) } ?? ""
            let to = sqlite3_column_text(s, 1).map { String(cString: $0) } ?? ""
            guard !phrase.isEmpty else { continue }
            if to.isEmpty || to == phrase {
                if lexicon.add(word: phrase) { added += 1 }
            } else if sqlite3_column_int(s, 2) == 1 {
                guard !lexicon.snippets.contains(where: { $0.phrase == phrase }) else { continue }
                lexicon.snippets.append(Replacement(phrase: phrase, replacement: to)); added += 1
            } else {
                guard !lexicon.replacements.contains(where: { $0.phrase == phrase }) else { continue }
                lexicon.replacements.append(Replacement(phrase: phrase, replacement: to)); added += 1
            }
        }
        return added
    }
}

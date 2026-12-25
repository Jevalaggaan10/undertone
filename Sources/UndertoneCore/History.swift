import Foundation
import SQLite3

public struct Dictation: Identifiable, Sendable, Equatable {
    public var id: String
    public var date: Date
    public var app: String
    public var bundleID: String
    public var raw: String
    public var text: String
    public var seconds: Double
    public var words: Int
    public var latencyMs: Double
    public var status: String
    public var audio: String?

    public init(
        id: String = UUID().uuidString, date: Date = Date(), app: String = "", bundleID: String = "", raw: String = "",
        text: String = "", seconds: Double = 0, words: Int = 0, latencyMs: Double = 0, status: String = "done",
        audio: String? = nil
    ) {
        self.id = id; self.date = date; self.app = app; self.bundleID = bundleID; self.raw = raw; self.text = text
        self.seconds = seconds; self.words = words; self.latencyMs = latencyMs; self.status = status; self.audio = audio
    }
}

public struct Stats: Sendable, Equatable {
    public var words = 0, wordsThisWeek = 0, dictations = 0, streak = 0
    public var wordsPerMinute = 0.0, medianLatency = 0.0
    public init() {}
}

/// Dictation history in a local SQLite file. Nothing here ever leaves the Mac.
public final class History: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "undertone.history")
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(path: String? = nil) {
        let p = path ?? Folders.root.appendingPathComponent("history.sqlite").path
        sqlite3_open_v2(p, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        if p != ":memory:" { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p) }
        sqlite3_exec(db, """
            PRAGMA journal_mode=WAL; PRAGMA secure_delete=ON;
            CREATE TABLE IF NOT EXISTS dictation(
              id TEXT PRIMARY KEY, date REAL NOT NULL, app TEXT, bundle TEXT, raw TEXT, text TEXT,
              seconds REAL, words INTEGER, latency REAL, status TEXT, audio TEXT);
            CREATE INDEX IF NOT EXISTS dictation_date ON dictation(date DESC);
            """, nil, nil, nil)
    }

    deinit { sqlite3_close(db) }

    private func run(_ sql: String, _ args: [Any?] = [], row: ((OpaquePointer) -> Void)? = nil) {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else {
            NSLog("Undertone history: \(String(cString: sqlite3_errmsg(db)))")
            return
        }
        defer { sqlite3_finalize(s) }
        for (i, a) in args.enumerated() {
            let n = Int32(i + 1)
            switch a {
            case let v as String: sqlite3_bind_text(s, n, v, -1, Self.transient)
            case let v as Double: sqlite3_bind_double(s, n, v)
            case let v as Int: sqlite3_bind_int64(s, n, Int64(v))
            default: sqlite3_bind_null(s, n)
            }
        }
        while sqlite3_step(s) == SQLITE_ROW { row?(s) }
    }

    public func save(_ d: Dictation) {
        queue.sync {
            run("INSERT OR REPLACE INTO dictation VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                [d.id, d.date.timeIntervalSince1970, d.app, d.bundleID, d.raw, d.text, d.seconds, d.words,
                 d.latencyMs, d.status, d.audio])
        }
    }

    public func recent(matching query: String = "", limit: Int = 200) -> [Dictation] {
        queue.sync {
            var out: [Dictation] = []
            let escaped = query.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
            run("SELECT * FROM dictation WHERE text LIKE ? ESCAPE '\\' OR app LIKE ? ESCAPE '\\' ORDER BY date DESC LIMIT ?",
                ["%\(escaped)%", "%\(escaped)%", limit]) { s in
                func t(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
                out.append(Dictation(
                    id: t(0), date: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)), app: t(2), bundleID: t(3),
                    raw: t(4), text: t(5), seconds: sqlite3_column_double(s, 6), words: Int(sqlite3_column_int64(s, 7)),
                    latencyMs: sqlite3_column_double(s, 8), status: t(9), audio: t(10).isEmpty ? nil : t(10)))
            }
            return out
        }
    }

    public func delete(id: String) {
        queue.sync { run("DELETE FROM dictation WHERE id=?", [id]) }
        try? FileManager.default.removeItem(at: Folders.audio.appendingPathComponent(id + ".wav"))
    }

    public func deleteAll() {
        queue.sync { run("DELETE FROM dictation"); sqlite3_exec(db, "VACUUM; PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil) }
        for f in (try? FileManager.default.contentsOfDirectory(at: Folders.audio, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: f)
        }
    }

    /// Removes recordings older than `days`.
    public func pruneAudio(days: Int) {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Folders.audio, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in files {
            let when = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            guard days == 0 || when < cutoff else { continue }
            try? FileManager.default.removeItem(at: f)
            queue.sync { run("UPDATE dictation SET audio=NULL WHERE id=?", [f.deletingPathExtension().lastPathComponent]) }
        }
    }

    public func stats(now: Date = Date()) -> Stats {
        queue.sync {
            var s = Stats(), days = Set<Int>(), lat: [Double] = [], seconds = 0.0
            let cal = Calendar.current
            let week = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
            let today = cal.startOfDay(for: now)
            run("SELECT date, words, seconds, latency FROM dictation WHERE status='done'") { r in
                let d = Date(timeIntervalSince1970: sqlite3_column_double(r, 0))
                let w = Int(sqlite3_column_int64(r, 1))
                s.dictations += 1; s.words += w; seconds += sqlite3_column_double(r, 2)
                if d >= week { s.wordsThisWeek += w }
                let l = sqlite3_column_double(r, 3)
                if l > 0 { lat.append(l) }
                days.insert(cal.dateComponents([.day], from: cal.startOfDay(for: d), to: today).day ?? -1)
            }
            var day = days.contains(0) ? 0 : 1
            while days.contains(day) { s.streak += 1; day += 1 }
            s.wordsPerMinute = seconds > 0 ? Double(s.words) / seconds * 60 : 0
            s.medianLatency = lat.isEmpty ? 0 : lat.sorted()[lat.count / 2]
            return s
        }
    }
}

public enum WAV {
    public static func write(_ samples: [Float], to url: URL) throws {
        var d = Data(capacity: 44 + samples.count * 2)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); u32(36 + samples.count * 2); d.append(contentsOf: "WAVEfmt ".utf8)
        u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16)
        d.append(contentsOf: "data".utf8); u32(samples.count * 2)
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

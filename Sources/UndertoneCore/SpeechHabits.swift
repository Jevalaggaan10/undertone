import Foundation

/// What someone's own dictations say about how they speak. Worked out on the Mac from local history.
public struct SpeechHabits: Sendable, Equatable {
    public struct Week: Sendable, Equatable, Identifiable {
        public var id: Date { start }
        public var start: Date
        public var words = 0
        public var fillers = 0
        /// Per 100 words.
        public var rate: Double { words == 0 ? 0 : 100 * Double(fillers) / Double(words) }
    }
    public struct Habit: Sendable, Equatable, Identifiable {
        public var id: String { phrase }
        public var phrase: String
        public var count: Int
    }

    public var weeks: [Week] = []
    public var habits: [Habit] = []
    public var words = 0
    public var restarts = 0
    public var pace = 0.0

    private static let phrases: [(String, String)] = [
        ("um", #"\bu+m+\b"#), ("uh", #"\bu+h+\b"#), ("you know", #"\byou know\b"#), ("I mean", #"\bi mean\b"#),
        ("basically", #"\bbasically\b"#), ("actually", #"\bactually\b"#), ("literally", #"\bliterally\b"#),
        ("kind of", #"\b(?:kind|sort) of\b"#), ("right?", #"\bright\?"#),
        ("so, to start a sentence", #"(?:^|[.?!] )(?:okay,? )?so\b"#),
    ]
    /// Counted in the filler rate. The others are habits, not fillers.
    private static let fillers: Set<String> = ["um", "uh", "you know", "like"]

    public init(_ history: [Dictation], calendar: Calendar = .current) {
        var weekly: [Date: Week] = [:], counts: [String: Int] = [:], seconds = 0.0
        for d in history where d.status == "done" && !d.raw.isEmpty {
            let raw = d.raw.lowercased()
            let n = raw.split(whereSeparator: \.isWhitespace).count
            var fill = 0
            for (name, pattern) in Self.phrases {
                let c = Self.count(pattern, raw)
                counts[name, default: 0] += c
                if Self.fillers.contains(name) { fill += c }
            }
            // "Like" is a filler only where cleanup took it out.
            let likes = max(0, Self.count(#"\blike\b"#, raw) - Self.count(#"\blike\b"#, d.text.lowercased()))
            counts["like", default: 0] += likes
            fill += likes
            restarts += Self.count(#"\b([\p{L}']+(?: [\p{L}']+){0,3}),? \1\b"#, raw) + Self.count(#"\b(?:no,? wait|scratch that|or rather)\b"#, raw)
            words += n
            seconds += d.seconds
            let start = calendar.dateInterval(of: .weekOfYear, for: d.date)?.start ?? d.date
            weekly[start, default: Week(start: start)].words += n
            weekly[start]!.fillers += fill
        }
        weeks = weekly.values.sorted { $0.start < $1.start }
        habits = counts.filter { $0.value > 0 }.map { Habit(phrase: $0.key, count: $0.value) }
            .sorted { ($0.count, $1.phrase) > ($1.count, $0.phrase) }
        pace = seconds > 0 ? Double(words) / seconds * 60 : 0
    }

    public var rate: Double {
        let f = weeks.reduce(0) { $0 + $1.fillers }
        return words == 0 ? 0 : 100 * Double(f) / Double(words)
    }

    private static func count(_ p: String, _ s: String) -> Int {
        (try? NSRegularExpression(pattern: p))?.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s)) ?? 0
    }
}

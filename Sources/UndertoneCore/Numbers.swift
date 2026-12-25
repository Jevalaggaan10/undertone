import FluidAudio
import Foundation

/// Spoken numbers to digits: money, dates, times and percentages through the NeMo grammar,
/// plus everyday small numbers.
enum Numbers {
    private static let small = [
        "zero": "0", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
        "nine": "9", "ten": "10",
    ]
    private static let spoken =
        #"(?i)\b(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\w+teen|\w+teenth|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|\w+tieth|hundred|thousand|million|billion|percent)\b"#

    private static let unit =
        "zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|million|billion|trillion"
    private static let ordinal =
        "first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|\\w+teenth|twentieth|thirtieth|\\w+ieth|hundredth|thousandth"
    /// A run of number words with the things people say around them: units, months, am and pm.
    private static let phrase =
        "(?i)\\b(?:(?:january|february|march|april|may|june|july|august|september|october|november|december) )?(?:\(unit))(?:[ -](?:and |point |oh )?(?:\(unit)))*(?:(?<=twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred)[ -](?:and )?(?:\(ordinal)))?(?: (?:percent|dollars?|euros?|pounds?|cents?)(?: and (?:\(unit))(?:[ -](?:\(unit)))* cents?)?)?\\b"

    static func apply(_ s: String) -> String {
        guard s.range(of: spoken, options: .regularExpression) != nil else { return s }
        let t0 = clockTimes(s)
        // The grammar also abbreviates ordinary words ("for example" to "e.g."), so it only sees number phrases.
        var t = t0.replacingMatches(phrase) { convert($0) }
        t = t.replacingMatches(#"(?i)\b(?:zero|two|three|four|five|six|seven|eight|nine|ten)\b(?!-)"#) { small[$0.lowercased()] ?? $0 }
        // "One" is mostly a pronoun. It is a digit only next to other numbers or an operator.
        t = t.replacing(#"(?i)\bone(?=\s*(?:,|and|or|to|=|\+|percent|%)\s*\d)"#, "1")
        t = t.replacing(#"(?i)(?<=\d to |\d or |\d and )one\b"#, "1")
        t = t.replacing(#"(?i)(?<=\d\s|=\s|\+\s|<\s|>\s)(and |or |plus |times )?one\b"#, "$11")
        t = t.replacing(#"(?i)(\w+|\)) plus (\d+)\b"#, "$1 + $2")
        let operand = #"(?=\d|zero\b|one\b|[a-z]\b)"#
        t = t.replacing("(?i)\\b(?:is )?(?:less|smaller) than (?:or )?(?:equals? to|equals?) \(operand)", "<= ")
        t = t.replacing("(?i)\\b(?:is )?(?:greater|more|bigger) than (?:or )?(?:equals? to|equals?) \(operand)", ">= ")
        t = t.replacing(#"(?i)\bone(?= [+=<>]=? )"#, "1")
        t = t.replacing(#"(?i)\b(?:a )?(\d[\d,.]*) ?percent\b"#, "$1%")
        t = t.replacing(#"(?i)\ba (\d{3,})\b"#, "$1")
        t = t.replacingMatches(#"\b(?:january|february|march|april|may|june|july|august|september|october|november|december)(?= \d)"#) { $0.capitalized }
        return t
    }

    private static func convert(_ p: String) -> String {
        let low = p.lowercased()
        // "Two four and seven" is a series. "And" joins one number only after hundred or thousand.
        if let r = low.range(of: " and "), low.range(of: "hundred|thousand|million|billion|dollar|euro|pound", options: .regularExpression) == nil {
            return convert(String(p[..<r.lowerBound])) + " and " + convert(String(p[r.upperBound...]))
        }
        // "1.7 billion" reads better than ten digits.
        if let r = low.range(of: #" (?:million|billion|trillion)\b"#, options: .regularExpression) {
            let tail = p[r.lowerBound...]
            if tail.split(separator: " ").count == 1 { return convert(String(p[..<r.lowerBound])) + tail }
        }
        // Two or three loose digits are a series. Longer runs are phone numbers and codes.
        let parts = low.split(separator: " ")
        if (2...3).contains(parts.count), parts.allSatisfy({ small[String($0)] != nil || $0 == "one" }) {
            return parts.map { $0 == "one" ? "1" : small[String($0)]! }.joined(separator: " ")
        }
        let out = TextNormalizer.shared.normalizeSentence(p, smallNumbersAsWords: true)
        guard !out.isEmpty else { return p }
        // Counts get separators, years and codes do not.
        guard low.contains("thousand") else { return out }
        if let n = Int(out), !(2000...2099).contains(n) || low.hasSuffix("thousand") { return n.formatted(.number.locale(Locale(identifier: "en_US"))) }
        return out.replacing(#"^(\d{1,3}) thousand$"#, "$1,000")
    }

    private static let hours = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    private static let tens = ["ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50]
    private static let clock = try! NSRegularExpression(
        pattern: "(?i)\\b(\\d{1,2}|\(hours.joined(separator: "|")))(?:[ :](\\d{2}|(?:oh |o )?(?:\(hours.prefix(9).joined(separator: "|")))|(?:ten|fifteen|twenty|thirty|forty|fifty)(?:[ -](?:\(hours.prefix(9).joined(separator: "|"))))?))? ?([ap])\\.? ?m\\b\\.?")

    /// "three thirty pm" to "3:30 PM".
    static func clockTimes(_ s: String) -> String {
        var out = s
        for m in clock.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            func group(_ i: Int) -> String? { Range(m.range(at: i), in: s).map { s[$0].lowercased() } }
            guard let h = group(1), let half = group(3), let whole = Range(m.range, in: out),
                let hour = Int(h) ?? hours.firstIndex(of: h).map({ $0 + 1 }), (1...12).contains(hour)
            else { continue }
            var minutes = ""
            if let g = group(2) {
                let parts = g.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
                let value = Int(g) ?? parts.reduce(0) { $0 + (tens[$1] ?? hours.firstIndex(of: $1).map { $0 + 1 } ?? 0) }
                guard value < 60 else { continue }
                minutes = String(format: ":%02d", value)
            }
            // Keep a full stop that ended the sentence.
            let ends = out[whole].hasSuffix(".") && (whole.upperBound == out.endIndex || out[whole.upperBound...].first(where: { !$0.isWhitespace })?.isUppercase == true)
            out.replaceSubrange(whole, with: "\(hour)\(minutes) \(half == "a" ? "AM" : "PM")" + (ends ? "." : ""))
        }
        return out
    }
}

import Foundation

/// Cleanup rules for German. Like the English ones they only remove what was said by accident.
enum German {
    private static let pause = "(?:ä+h+m*|ö+h+m*|h+m+|mm+)"
    private static let number =
        "(?:\\d[\\d,.:]*\\d|\\d|eins|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf|halb \\w+|viertel \\w+ \\w+)(?: Uhr)?"
    private static let day = "(?:Montag|Dienstag|Mittwoch|Donnerstag|Freitag|Samstag|Sonntag|heute|morgen|übermorgen)"
    private static let month = "(?:Januar|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember)"
    private static let correction = "[,.…]?\\s+(?:äh,? )?(?:nein|nee|quatsch|Moment|Entschuldigung|Verzeihung|ich meine|ich meinte|besser gesagt|beziehungsweise nein)(?:,?\\s+(?:nein|doch|warte|Entschuldigung|Verzeihung|sorry|ich meine|ich meinte))*[,.]?\\s+"
    /// Words nobody says twice on purpose. "die die" is left alone after a comma, where it is correct German.
    private static let twice = "ich|du|er|wir|ihr|und|oder|aber|dass|ist|sind|war|hat|habe|haben|in|im|mit|auf|für|von|zu|zum|zur|nicht|ein|eine|einen|wenn|weil|wie|was|noch|auch|kann|muss|will"

    static func clean(_ said: String) -> String {
        var t = said
        // "ähm" is often heard as "im". On its own between commas that is never German.
        t = t.replacing("(?i),\\s*b?im,\\s+", ", ähm, ")
        t = t.replacing("(?i),\\s*\\b\(pause)\\b[,.…]*\\s+(?=(?:dass|weil|wenn|ob|aber|und dass)\\b)", ", ")
        t = t.replacing("(?i)(?<=[\\p{L}]),\\s*\\b\(pause)\\b[,…]?\\s+", " ")
        t = t.replacing("(?i)(^|[\\s,.!?;:])\(pause)\\b(?:\\s*[,.…]+(?=\\s|$))?", "$1")
        t = t.replacing("^[\\s,.;:]+", "")
        t = t.replacing("(?i)\\b(\(twice))(?:,?\\s+\\1\\b)+", "$1")
        t = t.replacing("(?i)(?<!, )\\b(der|die|den|dem)(?:\\s+\\1\\b)+", "$1")
        // "dass er, dass er später kommt"
        t = t.replacing("(?i)\\b((?:\\p{L}+\\s+){1,4}\\p{L}+),\\s+\\1\\b", "$1")
        for kind in [number, day, month] {
            t = t.replacing("(?i)\\b\(kind)\(correction)(?:(?:um|am|im)\\s+)?(\(kind))\\b", "$1")
        }
        t = t.replacing("(?i)[ ,]*\\bneue Zeile\\b[ ,.]*", "\n")
        t = t.replacing("(?i)[ ,]*\\bneuer Absatz\\b[ ,.]*", "\n\n")
        t = TextPipeline.tidy(t)
        guard said.first?.isUppercase == true else { return t }
        return t.components(separatedBy: "\n").map(TextPipeline.capitaliseFirst).joined(separator: "\n")
    }
}

import Foundation

/// Lists and paragraphs. Works on sentences, keeps every spoken word except the list markers.
enum Layout {
    static let listLine = #"(?m)^(?:\d+\. |- )"#

    static func apply(_ s: String) -> String {
        guard !s.contains("\n") else { return s }
        if let list = numberedList(s) ?? repeatedOpening(s) ?? longEnumeration(s) { return list }
        return paragraphs(s)
    }

    // MARK: Numbered lists

    private static let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    private static let ordinals = [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
    ]
    private static let noun = "(?: (?:one|thing|part|step|point|reason|option|item|question|is|of all))*"

    private struct Marker { let range: NSRange; let index: Int }

    /// Finds "number one … number two …", "first … second …" or "one, … two, …" counted in order from the start.
    static func numberedList(_ s: String) -> String? {
        let digits = words.joined(separator: "|") + "|\\d{1,2}"
        let ords = ordinals.joined(separator: "|")
        let lead = #"(?:^|(?<=[.!?,;:]\s)|(?<=\band )|(?<=\bare )|(?<=\bis ))(?:(?:and|so|then|okay|also)[, ]+)*(?:also )?"#
        // Counting words must open a clause. "Two fruits" or "the second element" in running text do not count.
        let families = [
            #"(?i)\b(?:and )?(?:also )?(?:number|step|point) (\#(digits))\b[\s,.:;]*(?:is(?: that)? )?"#,
            #"(?i)\#(lead)(?:the )?(\#(ords))(?:ly)?\b\#(noun)[\s,.:;]*"#,
            #"(?i)\#(lead)(\#(digits))[,.:]\s+"#,
        ]
        for pattern in families {
            if let markers = markers(s, pattern), let out = build(s, markers) { return out }
        }
        return nil
    }

    private static func markers(_ s: String, _ pattern: String) -> [Marker]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = s as NSString
        var found: [Marker] = []
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let w = ns.substring(with: m.range(at: 1)).lowercased()
            guard let n = Int(w).map({ $0 - 1 }) ?? words.firstIndex(of: w) ?? ordinals.firstIndex(of: w) else { continue }
            if n == found.count { found.append(Marker(range: m.range, index: n)) }
        }
        guard found.count >= 2 else { return nil }
        // "and the last one is …" closes a counted list.
        if let last = try? NSRegularExpression(
            pattern: #"(?i)[,.;]?\s*(?:and )?(?:then )?(?:the )?(?:last|final) (?:one|thing|part|step|point)(?: is)?[\s,.:]*|(?:(?<=[.!?] )|, )(?:and )?(?:finally|lastly)[\s,]+"#
        ).firstMatch(in: s, range: NSRange(location: NSMaxRange(found.last!.range), length: ns.length - NSMaxRange(found.last!.range))) {
            found.append(Marker(range: last.range, index: found.count))
        }
        return found
    }

    private static func build(_ s: String, _ markers: [Marker]) -> String? {
        let ns = s as NSString
        var items: [String] = []
        for (i, m) in markers.enumerated() {
            let start = NSMaxRange(m.range), end = i + 1 < markers.count ? markers[i + 1].range.location : ns.length
            guard end > start else { return nil }
            items.append(ns.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: .whitespaces))
        }
        // The last item ends where the others would: after as many sentences as the longest of them.
        var tail = ""
        let longest = items.dropLast().map { Text.sentences($0).count }.max() ?? 1
        let last = Text.sentences(items[items.count - 1])
        if last.count > longest {
            items[items.count - 1] = last[..<longest].joined()
            tail = last[longest...].joined()
        }
        let intro = ns.substring(to: markers[0].range.location)
        return assemble(intro: intro, items: items, tail: tail, numbered: true)
    }

    private static func assemble(intro: String, items raw: [String], tail: String, numbered: Bool) -> String? {
        let trim = CharacterSet(charactersIn: " ,;:")
        var items = raw.map { item -> String in
            var t = item.trimmingCharacters(in: trim).replacing(#"(?i)[,.;]?\s+(?:and|or|then|and then)[,.]?$"#, "")
            // One-sentence items read better without a full stop.
            if Text.sentences(t).count == 1, t.hasSuffix(".") { t = String(t.dropLast()) }
            return TextPipeline.capitaliseFirst(t)
        }
        guard items.allSatisfy({ !$0.isEmpty }) else { return nil }
        // If any item is a full passage, keep the stops on all of them.
        if items.contains(where: { Text.sentences($0).count > 1 }) {
            items = items.map { ".!?".contains($0.last!) ? $0 : $0 + "." }
        }
        var head = intro.trimmingCharacters(in: trim).replacing(#"(?i)[,.;:]?\s+(?:and|so|then)$"#, "")
        if head.hasSuffix(".") { head = String(head.dropLast()) }
        if let c = head.last, !"!?".contains(c) { head += ":" }
        let body = items.enumerated().map { numbered ? "\($0.offset + 1). \($0.element)" : "- \($0.element)" }
        let end = TextPipeline.capitaliseFirst(tail.trimmingCharacters(in: .whitespaces))
        return [head, body.joined(separator: "\n"), end].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    // MARK: Bulleted lists

    /// Three or more sentences in a row that open the same way: "I've been to Rome. I've been to Oslo. I've been to Bern."
    static func repeatedOpening(_ s: String) -> String? {
        let parts = Text.sentences(s).flatMap(clausesThatRepeat)
        guard parts.count >= 3 else { return nil }
        let tokens = parts.map { $0.split(separator: " ").map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) } }
        for start in 0...(parts.count - 3) {
            for size in stride(from: 6, through: 2, by: -1) where tokens[start].count > size {
                let opening = Array(tokens[start].prefix(size))
                var end = start
                while end < parts.count, tokens[end].count > size, Array(tokens[end].prefix(size)) == opening,
                    tokens[end].count <= size + 14, parts[end].trimmingCharacters(in: .whitespaces).last != "?"
                { end += 1 }
                guard end - start >= 3, isListOpening(opening) else { continue }
                let shared = parts[start].split(separator: " ").prefix(size).joined(separator: " ")
                let items = parts[start..<end].map { $0.split(separator: " ").dropFirst(size).joined(separator: " ") }
                return assemble(
                    intro: parts[..<start].joined() + shared, items: items, tail: parts[end...].joined(), numbered: false)
            }
        }
        return nil
    }

    /// "I've been to Rome, I've been to Oslo, I've been to Bern" is three statements joined by commas.
    private static func clausesThatRepeat(_ sentence: String) -> [String] {
        let clauses = sentence.components(separatedBy: ", ")
        let openings = clauses.map { $0.replacing("(?i)^and ", "").lowercased().split(separator: " ").prefix(3) }
        guard clauses.count >= 3, let first = openings.first, first.count == 3, openings.allSatisfy({ $0 == first }) else { return [sentence] }
        return clauses.map { $0.replacing("(?i)^and ", "") + " " }
    }

    /// The opening has to lead into a thing ("it has", "I've been to"), or the items would read as fragments.
    private static func isListOpening(_ t: [String]) -> Bool {
        let leads: Set<String> = ["to", "has", "have", "need", "needs", "want", "include", "includes", "for", "add", "at", "in", "from", "with"]
        return leads.contains(t.last ?? "") || (t.count >= 2 && t[t.count - 2] == "there" && ["is", "are"].contains(t.last))
    }

    /// Five or more short things in one sentence: "I need milk, eggs, bread, butter, and jam."
    static func longEnumeration(_ s: String) -> String? {
        let parts = Text.sentences(s)
        for (i, sentence) in parts.enumerated() {
            let body = sentence.trimmingCharacters(in: .whitespaces)
            guard body.last != "?" else { continue }
            var items = body.components(separatedBy: ", ")
            guard items.count >= 5,
                let lead = items[0].range(of: #"(?i)^.*\b(?:of|are|includes?|have|has|need|want|buy|get|add|example)\b:? (?=\S)"#, options: .regularExpression),
                items[0][lead].split(separator: " ").count >= 2
            else { continue }
            let intro = String(items[0][lead])
            items[0] = String(items[0][lead.upperBound...])
            if let last = items.last {
                let split = last.replacing(#"(?i)^(?:and|or) "#, "")
                let pair = split.components(separatedBy: " and ")
                items.removeLast()
                items += last == split && pair.count == 2 && pair.allSatisfy({ $0.split(separator: " ").count <= 3 }) ? pair : [split]
            }
            // Clauses are not things. Real items are short and none starts like a sentence.
            let clause = #"(?i)^(?:i|we|you|they|he|she|it|then|but|so|because|which|who|if|when|and|that|what|how|just|not|or|also)\b"#
            guard items.allSatisfy({ $0.split(separator: " ").count <= 5 && $0.range(of: clause, options: .regularExpression) == nil }) else { continue }
            return assemble(intro: parts[..<i].joined() + intro, items: items, tail: parts[(i + 1)...].joined(), numbered: false)
        }
        return nil
    }

    // MARK: Paragraphs

    private static let openers: Set<String> = [
        "also", "another", "now", "next", "okay", "secondly", "finally", "lastly", "firstly", "then", "anyway", "regarding", "however",
    ]

    /// Long dictations are split about every 58 words, at the sentence that best looks like a new topic.
    static func paragraphs(_ s: String) -> String {
        let parts = Text.sentences(s)
        let counts = parts.map { $0.split(separator: " ").count }
        let total = counts.reduce(0, +)
        guard total >= 95, parts.count >= 4 else { return s }
        let wanted = max(2, Int((Double(total) / 58).rounded()))
        var breaks: Set<Int> = []
        for k in 1..<wanted {
            let ideal = total * k / wanted
            var best: (cost: Double, at: Int)?
            var before = 0
            for i in 1..<parts.count {
                before += counts[i - 1]
                guard before >= 25, total - before >= 18, !breaks.contains(i), !breaks.contains(i - 1) else { continue }
                let first = parts[i].split(separator: " ").first?.lowercased().trimmingCharacters(in: .punctuationCharacters) ?? ""
                let cost = Double(abs(before - ideal)) - (openers.contains(first) ? 22 : 0) + (counts[i - 1] < 4 ? 15 : 0)
                if best == nil || cost < best!.cost { best = (cost, i) }
            }
            if let b = best, b.cost < 40 { breaks.insert(b.at) }
        }
        return parts.enumerated().map { (breaks.contains($0.offset) ? "\n\n" : "") + $0.element }.joined()
            .replacing(#" +\n"#, "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Rich version for apps such as Mail and Notes, so lists arrive as real lists.
    static func html(_ s: String) -> String? {
        guard s.range(of: listLine, options: .regularExpression) != nil else { return nil }
        func esc(_ t: Substring) -> String {
            t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        var out = "", open = ""
        func close() { if !open.isEmpty { out += "</\(open)>"; open = "" } }
        for line in s.split(separator: "\n", omittingEmptySubsequences: true) {
            let kind = line.hasPrefix("- ") ? "ul" : line.range(of: #"^\d+\. "#, options: .regularExpression) != nil ? "ol" : ""
            if kind != open { close(); if !kind.isEmpty { out += "<\(kind)>"; open = kind } }
            out += kind.isEmpty ? "<p>\(esc(line))</p>" : "<li>\(esc(line.drop { $0 != " " }.dropFirst()))</li>"
        }
        close()
        return "<meta charset=\"utf-8\">" + out
    }
}

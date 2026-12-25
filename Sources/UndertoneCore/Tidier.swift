import Foundation

/// Runs the cleanup model over a dictation in stable pieces and remembers the results.
///
/// While someone is still talking, the pieces already finished do not change. Tidying them early means
/// only the last sentence is left to do when they stop.
public actor Tidier {
    private var done: [String: String] = [:]

    public init() {}

    static let cue = #"(?i)^(?:no|nope|actually|i mean|sorry|wait|scratch that|never ?mind|or rather|make that|i meant)\b"#

    /// Pieces of roughly 35 words that always end at a sentence. Splitting from the front keeps early
    /// pieces the same as more text arrives. A sentence that corrects the previous one stays with it.
    static func pieces(_ text: String) -> [String] {
        var out: [String] = [], current = "", words = 0
        for s in Text.sentences(text) {
            let corrects = s.range(of: cue, options: .regularExpression) != nil
            if words >= 35, !corrects { out.append(current); current = ""; words = 0 }
            current += s
            words += s.split(separator: " ").count
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// The model treats "Okay," as filler. It sets the tone, so it goes back in front.
    static func keepOpener(of said: String, in tidied: String) -> String {
        guard let r = said.range(of: #"(?i)^(?:okay|ok|wait|no|yes|hey|hi|hello|well|oh)\b,?"#, options: .regularExpression) else { return tidied }
        let opener = said[r].trimmingCharacters(in: CharacterSet(charactersIn: ","))
        guard !tidied.lowercased().hasPrefix(opener.lowercased()), !tidied.isEmpty, said.range(of: cue, options: .regularExpression) == nil || opener.lowercased() == "wait" else { return tidied }
        return TextPipeline.capitaliseFirst(opener) + ", " + TextPipeline.lowercaseFirstIfOrdinary(tidied)
    }

    /// Text with each piece tidied. Pieces that fail the guard or run out of time stay as they were.
    public func tidy(_ text: String, budget: Double) async -> String {
        let deadline = Date().addingTimeInterval(budget)
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            // Lines come from spoken commands such as "new line" and must survive.
            let marker = line.hasPrefix("- ") ? "- " : ""
            var out = marker
            for piece in Self.pieces(String(line.dropFirst(marker.count))) {
                let gap = piece.hasSuffix(" ") ? " " : ""
                let core = piece.trimmingCharacters(in: .whitespaces)
                if let known = done[core] { out += known + gap; continue }
                guard core.split(separator: " ").count > 3, Date() < deadline,
                    let better = await LocalModel.shared.tidy(core, deadline: deadline)
                else { out += piece; continue }
                let kept = CleanupGuard.check(original: core, candidate: better) == .accept
                    ? Self.keepOpener(of: core, in: better) : core
                done[core] = kept
                out += kept + gap
            }
            lines.append(out)
        }
        return lines.joined(separator: "\n")
    }
}

enum Text {
    static func sentences(_ s: String) -> [String] {
        var out: [String] = [], current = ""
        for c in s {
            current.append(c)
            if c == " ", let last = current.dropLast().last, ".!?".contains(last), !isAbbreviation(current) {
                out.append(current)
                current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    private static func isAbbreviation(_ s: String) -> Bool {
        s.range(of: #"(?i)\b(?:mr|mrs|ms|dr|prof|st|vs|etc|e\.g|i\.e|a\.m|p\.m|no)\. $"#, options: .regularExpression) != nil
    }
}

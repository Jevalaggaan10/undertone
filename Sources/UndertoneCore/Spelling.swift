import Foundation

/// Pulls near misses towards the user's dictionary: "Quen" becomes "Qwen".
/// Only touches words that are not real words, so ordinary text is safe.
enum Spelling {
    static func fix(_ s: String, words: [String], isRealWord: (@MainActor @Sendable (String) -> Bool)?) async -> String {
        guard let isRealWord, !words.isEmpty else { return s }
        var tokens = s.components(separatedBy: " ")
        let trim = CharacterSet.punctuationCharacters
        for word in words where word.count >= 4 {
            let target = word.lowercased().replacingOccurrences(of: " ", with: "")
            let size = word.split(separator: " ").count
            // One spoken name is often heard as two words, and the other way round.
            for n in Set([size, size + 1]) where n <= tokens.count {
                var i = 0
                while i + n <= tokens.count {
                    defer { i += 1 }
                    let slice = tokens[i..<(i + n)].map { $0.trimmingCharacters(in: trim) }
                    let heard = slice.joined().lowercased()
                    guard heard != target, abs(heard.count - target.count) <= 3 else { continue }
                    let close = WordLearner.similarity(heard, target)
                    guard close >= (heard.first == target.first ? 0.72 : 0.84) else { continue }
                    var real = true
                    for w in slice where real { real = await isRealWord(w.lowercased()) }
                    guard !real else { continue }
                    let first = tokens[i], last = tokens[i + n - 1]
                    let head = String(first.prefix { $0.isPunctuation }), tail = String(last.reversed().prefix { $0.isPunctuation }.reversed())
                    tokens.replaceSubrange(i..<(i + n), with: [head + word + tail])
                }
            }
        }
        return tokens.joined(separator: " ")
    }
}

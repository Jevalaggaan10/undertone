import Accelerate
import CoreML
import FluidAudio
import Foundation

/// Runs the Cohere decoder one step at a time, so that other wordings can be weighed against the same sound.
///
/// The decoder's memory is indexed by position. Going back to an earlier position only needs the later
/// slots hidden again, which makes trying another word cheap.
final class ScoredDecoder {
    private let models: CoherePipeline.LoadedModels
    private var fixed: [String: MLFeatureValue] = [:]
    private var caches: [String: MLFeatureValue] = [:]
    private let token: MLMultiArray, position: MLMultiArray, mask: MLMultiArray
    private var visible = 0
    private(set) var steps = 0

    init(models: CoherePipeline.LoadedModels, audio: [Float]) throws {
        self.models = models
        token = try MLMultiArray(shape: [1, 1], dataType: .int32)
        position = try MLMultiArray(shape: [1, 1], dataType: .int32)
        mask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: models.cacheLength)], dataType: models.cacheDataType)
        try encode(audio)
    }

    private func encode(_ audio: [Float]) throws {
        let mel = CohereMelSpectrogram().compute(audio: audio)
        let (padded, length) = CohereMelSpectrogram.padOrTruncate(mel: mel.mel, validFrames: mel.validFrames, fixedFrames: 3_500)
        let input = try MLMultiArray(shape: [1, 128, 3_500], dataType: .float32)
        let p = input.dataPointer.bindMemory(to: Float.self, capacity: 128 * 3_500)
        for m in 0..<128 { for f in 0..<3_500 { p[m * 3_500 + f] = padded[m][f] } }
        let frames = try MLMultiArray(shape: [1], dataType: .int32)
        frames[0] = NSNumber(value: length)
        let encoded = try models.encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_features": input, "feature_length": frames]))
        guard let hidden = encoded.featureValue(for: "hidden_states"), let array = hidden.multiArrayValue, let cross = models.crossKV else { throw SpeechError.notLoaded }
        let kv = try cross.prediction(from: MLDictionaryFeatureProvider(dictionary: ["encoder_hidden_states": hidden]))
        for n in kv.featureNames { fixed[n] = kv.featureValue(for: n) }
        let size = array.shape[1].intValue, valid = models.model.encoderValidFrames(featureLength: length, encoderSeqLen: size)
        let crossMask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: size)], dataType: models.cacheDataType)
        Self.fill(crossMask, 0..<valid, 0)
        Self.fill(crossMask, valid..<size, -1e4)
        fixed["cross_attention_mask"] = MLFeatureValue(multiArray: crossMask)
        fixed["input_id"] = MLFeatureValue(multiArray: token)
        fixed["position_id"] = MLFeatureValue(multiArray: position)
        fixed["attention_mask"] = MLFeatureValue(multiArray: mask)
        Self.fill(mask, 0..<models.cacheLength, -1e4)
        let shape = [1, models.numKVHeads, models.cacheLength, models.headDim].map { NSNumber(value: $0) }
        for i in 0..<models.numDecoderLayers {
            for k in ["k", "v"] {
                let c = try MLMultiArray(shape: shape, dataType: models.cacheDataType)
                memset(c.dataPointer, 0, c.count * (models.cacheDataType == .float16 ? 2 : 4))
                caches["\(k)_cache_\(i)"] = MLFeatureValue(multiArray: c)
            }
        }
    }

    private static func fill(_ a: MLMultiArray, _ range: Range<Int>, _ value: Float) {
        if a.dataType == .float16 {
            let p = a.dataPointer.bindMemory(to: Float16.self, capacity: a.count)
            for i in range { p[i] = Float16(value) }
        } else {
            let p = a.dataPointer.bindMemory(to: Float.self, capacity: a.count)
            for i in range { p[i] = value }
        }
    }

    /// Feeds `id` at `at` and returns the log probability of every possible next piece.
    func step(_ id: Int, at: Int) throws -> [Float] {
        if at < visible { Self.fill(mask, at..<visible, -1e4) }
        Self.fill(mask, at..<(at + 1), 0)
        visible = at + 1
        steps += 1
        token.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(id)
        position.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(at)
        return try autoreleasepool {
            let out = try models.decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: fixed.merging(caches) { a, _ in a }))
            for name in caches.keys { caches[name] = out.featureValue(for: name + "_out") }
            guard let logits = out.featureValue(for: "logits")?.multiArrayValue else { throw SpeechError.notLoaded }
            var v = [Float](repeating: 0, count: logits.count)
            if logits.dataType == .float16 {
                let p = logits.dataPointer.bindMemory(to: Float16.self, capacity: v.count)
                for i in v.indices { v[i] = Float(p[i]) }
            } else { memcpy(&v, logits.dataPointer, v.count * 4) }
            // log softmax
            var top: Float = 0
            vDSP_maxv(v, 1, &top, vDSP_Length(v.count))
            var minus = -top
            vDSP_vsadd(v, 1, &minus, &v, 1, vDSP_Length(v.count))
            var e = [Float](repeating: 0, count: v.count), n = Int32(v.count), sum: Float = 0
            vvexpf(&e, v, &n)
            vDSP_sve(e, 1, &sum, vDSP_Length(e.count))
            var shift = -log(sum)
            vDSP_vsadd(v, 1, &shift, &v, 1, vDSP_Length(v.count))
            return v
        }
    }
}

/// Finds German words, and names from the dictionary, that the model heard as something English.
///
/// The decoder settles on one language early and then bends foreign words into it: "Anmeldung" becomes
/// "animal dung". Asked directly, it still rates the right word close to its own guess. So after the normal
/// pass, every place where a word from the list could begin is checked against the sound.
struct MixedSpeech {
    struct Swap: Equatable, Sendable {
        var first: Int, last: Int, word: String, heard: String
        /// How much worse the new wording fits than the old one, in log units. Negative when it fits better.
        var cost: Float
        /// Keep capitals as they are, even at the start of a sentence.
        var asWritten = false
    }

    /// What an earlier pass over the start of the same recording found.
    struct Checked: Sendable {
        var tokens: [Int], swaps: [Swap]
    }

    let vocabulary: [Int: String]
    private let names: Set<String>
    private let ids: [String: Int]
    private let targets: [[Character]]
    private let isPhrase: [Bool]
    /// Room beyond the usual margins, for callers that have another way to tell right from wrong.
    private let slack: Float, worst: Float
    /// Possible first pieces with the words they can begin.
    private let openings: [(id: Int, length: Int, words: [Int])]

    static func ids(_ vocabulary: [Int: String]) -> [String: Int] {
        Dictionary(vocabulary.map { ($0.value, $0.key) }, uniquingKeysWith: min)
    }

    /// Text in the largest pieces there are.
    static func pieces(_ text: String, _ ids: [String: Int]) -> [Int] {
        let c = Array(text)
        var at = 0, out: [Int] = []
        while at < c.count {
            guard let n = (1...min(16, c.count - at)).reversed().first(where: { ids[String(c[at..<(at + $0)])] != nil }) else { at += 1; continue }
            out.append(ids[String(c[at..<(at + n)])]!)
            at += n
        }
        return out
    }

    /// `worst` is how badly a word may fit at all.
    init(vocabulary: [Int: String], words: [String], names: Set<String> = [], ids: [String: Int]? = nil, slack: Float = 0, worst: Float = -9) {
        self.vocabulary = vocabulary
        self.names = names
        self.slack = slack
        self.worst = worst
        let ids = ids ?? Self.ids(vocabulary)
        self.ids = ids
        targets = Set(words).sorted().map { Array("▁" + $0.replacingOccurrences(of: " ", with: "▁")) }
        isPhrase = targets.map { $0.dropFirst().contains("▁") && !names.contains(String($0.dropFirst()).replacingOccurrences(of: "▁", with: " ")) }
        var opening: [Int: (Int, [Int])] = [:]
        for (w, t) in targets.enumerated() {
            for n in 2...max(2, min(14, t.count)) where n <= t.count {
                if let id = ids[String(t[0..<n])] { opening[id, default: (n, [])].1.append(w) }
            }
        }
        openings = opening.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.0 < $1.0 }
    }

    /// The swaps worth making, best first and without overlaps.
    /// A short sound never turns into a long word.
    static func choose(_ all: [Swap], of words: Int, names: Set<String>, isRealWord: (String) -> Bool) -> [Swap] {
        func letters(_ s: String) -> String { s.lowercased().filter(\.isLetter) }
        var taken = Set<Int>(), out: [Swap] = []
        for s in all.sorted(by: { $0.cost < $1.cost }) {
            let heard = letters(s.heard), word = letters(s.word)
            guard heard != word, taken.isDisjoint(with: s.first...s.last) else { continue }
            let ratio = Double(heard.count) / Double(max(1, word.count))
            guard ratio >= 0.6, ratio <= 1 / 0.6 else { continue }
            let old = s.heard.lowercased().split { !$0.isLetter && $0 != "'" }, plain = old.allSatisfy { isRealWord(String($0)) }
            // On an unclear recording nothing fits, and then almost anything fits as well as what was heard.
            guard !plain || old.count <= s.word.split(separator: " ").count + 1 else { continue }
            guard s.cost <= Self.margin(replacingReal: plain, phrase: s.word.contains(" ") && !names.contains(s.word)) else { continue }
            // "Yes." on its own is not a sentence with a German word in it.
            guard !plain || s.last - s.first + 1 < words else { continue }
            taken.formUnion(s.first...s.last)
            out.append(s)
        }
        return out
    }

    /// Pieces to text. Letters outside the vocabulary arrive as single bytes such as `<0xC3>`.
    static func text(_ tokens: [Int], _ vocabulary: [Int: String]) -> String {
        var bytes: [UInt8] = []
        for t in tokens {
            guard let p = vocabulary[t], !p.hasPrefix("<|"), t > 4 else { continue }
            if p.count == 6, p.hasPrefix("<0x"), let b = UInt8(p.dropFirst(3).dropLast(), radix: 16) { bytes.append(b) } else { bytes += Array(p.utf8) }
        }
        return String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespaces)
    }

    static func words(_ tokens: [Int], _ vocabulary: [Int: String]) -> [String] {
        var words: [[Int]] = []
        for t in tokens { if words.isEmpty || vocabulary[t]?.hasPrefix("▁") == true { words.append([t]) } else { words[words.count - 1].append(t) } }
        return words.map { text($0, vocabulary) }
    }

    /// The words of `tokens` with `swaps` put in.
    static func apply(_ swaps: [Swap], to tokens: [Int], _ vocabulary: [Int: String]) -> String {
        var out = words(tokens, vocabulary)
        for s in swaps.sorted(by: { $0.first > $1.first }) where s.last < out.count {
            let marks = String(out[s.last].reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
            let opens = s.first == 0 || out[s.first - 1].last.map { ".!?".contains($0) } == true
            out.replaceSubrange(s.first...s.last, with: [(opens && !s.asWritten ? TextPipeline.capitaliseFirst(s.word) : s.word) + marks])
        }
        return out.joined(separator: " ")
    }

    static func argmax(_ v: [Float]) -> Int {
        var top: Float = 0, at: vDSP_Length = 0
        vDSP_maxvi(v, 1, &top, &at, vDSP_Length(v.count))
        return Int(at)
    }

    /// The model's own words, one piece at a time.
    static func greedy(_ d: ScoredDecoder, prompt: [Int], limit: Int) throws -> [Int] {
        var lp: [Float] = [], out: [Int] = []
        for (i, t) in prompt.enumerated() { lp = try d.step(t, at: i) }
        while prompt.count + out.count < limit {
            let best = argmax(lp)
            if best == CohereAsrConfig.SpecialTokens.eosToken { break }
            out.append(best)
            lp = try d.step(best, at: prompt.count + out.count - 1)
        }
        return out
    }

    /// How much worse than what was heard a word may fit. Real English words only give way to a close match,
    /// made-up ones like "unmelding" more easily. Whole phrases need the most.
    static func margin(replacingReal real: Bool, phrase: Bool) -> Float { phrase ? 2 : real ? 4 : 6 }

    /// Every listed word that fits somewhere nearly as well as what was heard.
    ///
    /// `isReal` says which heard words are English. Letting the model spell German words that are not on the list
    /// was tried as well. It found few more and turned "I want you to" into "Warum you to".
    func swaps(in tokens: [Int], decoder d: ScoredDecoder, prompt: [Int], limit: Int, isReal: (String) -> Bool, after checked: Checked? = nil) throws -> [Swap] {
        guard !tokens.isEmpty else { return [] }
        let end = CohereAsrConfig.SpecialTokens.eosToken
        var starts = tokens.indices.filter { vocabulary[tokens[$0]]?.hasPrefix("▁") == true }
        if starts.first != 0 { starts.insert(0, at: 0) }
        func range(_ w: Int) -> Range<Int> { starts[w]..<(w + 1 < starts.count ? starts[w + 1] : tokens.count) }
        // Walk what was heard once, keeping the odds at the start of every word.
        var lp: [Float] = [], odds: [Int: [Float]] = [:], fit = [Float](repeating: 0, count: tokens.count + 1)
        for (i, t) in prompt.enumerated() { lp = try d.step(t, at: i) }
        let beginnings = Set(starts)
        for (i, t) in tokens.enumerated() {
            if beginnings.contains(i) { odds[i] = lp }
            fit[i] = lp[t]
            lp = try d.step(t, at: prompt.count + i)
        }
        fit[tokens.count] = lp[end]
        func isMark(_ t: Int) -> Bool { vocabulary[t].map { p in !p.contains { $0.isLetter || $0.isNumber } } ?? false }

        let real = starts.indices.map { w in
            Self.text(Array(tokens[range(w)]), vocabulary).lowercased().split { !$0.isLetter && $0 != "'" }.allSatisfy { isReal(String($0)) }
        }

        var found: [Swap] = []
        // Words that came out the same as last time need no second look, except the last few, which had
        // nothing or something else after them.
        var from = 0
        if let checked {
            let same = zip(tokens, checked.tokens).prefix { $0 == $1 }.count
            from = max(0, starts.prefix { $0 < same }.count - 5)
            found = checked.swaps.filter { $0.first < from }
        }
        // From the end, so that the pieces before a word are still in the decoder's memory when it is tried.
        for w in (from..<starts.count).reversed() {
            let at = prompt.count + starts[w], here = odds[starts[w]]!
            // The worst that can still win, given how well the words it would replace fit.
            let allReal = real[w..<min(starts.count, w + 4)].allSatisfy { $0 }
            // Real words are only replaced two at a time, see `choose`, or three by a phrase.
            func least(_ words: Int) -> Float { fit[starts[w]..<min(fit.count, range(min(starts.count - 1, w + words - 1)).upperBound + 2)].reduce(0, +) }
            let floor = least(allReal ? 2 : 4) - Self.margin(replacingReal: allReal, phrase: false) - slack, phraseFloor = least(4) - Self.margin(replacingReal: allReal, phrase: true) - slack
            try spell(from: here, at: at, floor: floor, phraseFloor: phraseFloor, decoder: d) { word, score, after, used in
                guard at + used + 4 < limit else { return }
                var best: Swap?
                for last in w..<min(starts.count, w + 4) {
                    let r = range(last), marks = Array(tokens[r].reversed().prefix(while: isMark).reversed())
                    // What follows must still fit: the marks after the word and the start of the next one.
                    let next = last + 1 < starts.count ? Array(tokens[range(last + 1)].prefix(2)) : [end]
                    let tail = marks + next
                    var old: Float = 0
                    for i in starts[w]..<(r.upperBound + next.count) { old += fit[i] }
                    var new = score + after[tail[0]]
                    let most = Self.margin(replacingReal: real[w...last].allSatisfy { $0 }, phrase: word.contains(" ") && !names.contains(word)) + slack
                    guard old - new <= most else { continue }
                    for (k, t) in tail.dropLast().enumerated() { new += try d.step(t, at: at + used + k)[tail[k + 1]] }
                    if old - new <= most, best == nil || old - new < best!.cost {
                        let heard = tokens[starts[w]..<r.upperBound].compactMap { vocabulary[$0] }.joined().replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespaces)
                        best = Swap(first: w, last: last, word: word, heard: heard, cost: old - new)
                    }
                }
                if let best { found.append(best) }
            }
            // Put back the piece that trying other words has overwritten.
            _ = try d.step(starts[w] == 0 ? prompt.last! : tokens[starts[w] - 1], at: at - 1)
        }
        return found
    }

    /// Calls `each` with every listed word that could start here, its fit, the odds after it and how many pieces it
    /// took. At that moment the decoder's memory holds that word, so `each` can go on from there.
    private func spell(from first: [Float], at: Int, floor: Float, phraseFloor: Float, decoder d: ScoredDecoder, each: (String, Float, [Float], Int) throws -> Void) throws {
        // A group of words is worth following as long as one of them can still win.
        func low(_ words: [Int]) -> Float { max(worst, words.contains { !isPhrase[$0] } ? floor : phraseFloor) }
        func go(_ words: [Int], _ done: Int, _ score: Float, _ lp: [Float], _ used: Int) throws {
            for w in words where targets[w].count == done {
                try each(String(targets[w].dropFirst()).replacingOccurrences(of: "▁", with: " "), score, lp, used)
            }
            var groups: [Int: (Int, [Int])] = [:]
            for w in words where targets[w].count > done {
                let t = targets[w]
                for n in 1...min(14, t.count - done) { if let id = ids[String(t[done..<(done + n)])] { groups[id, default: (n, [])].1.append(w) } }
            }
            let ranked = groups.map { ($0.key, $0.value.0, $0.value.1, score + lp[$0.key]) }.filter { $0.3 > low($0.2) }.sorted { $0.3 > $1.3 }.prefix(2)
            for g in ranked { try go(g.2, done + g.1, g.3, try d.step(g.0, at: at + used), used + 1) }
        }
        let ranked = openings.filter { first[$0.id] > low($0.words) }.sorted { first[$0.id] > first[$1.id] }.prefix(4)
        for o in ranked { try go(o.words, o.length, first[o.id], try d.step(o.id, at: at), 1) }
    }
}

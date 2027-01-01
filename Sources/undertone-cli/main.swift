import AppKit
import Foundation
import UndertoneCore

let args = Array(CommandLine.arguments.dropFirst())

func words(_ s: String) -> [String] {
    s.lowercased().map { $0.isLetter || $0.isNumber || $0 == "'" ? $0 : " " }
        .reduce(into: "") { $0.append($1) }.split(separator: " ").map(String.init)
}

func audioFile(_ dir: URL, _ id: String) -> URL {
    let wav = dir.appendingPathComponent(id + ".wav")
    return FileManager.default.fileExists(atPath: wav.path) ? wav : dir.appendingPathComponent(id + ".flac")
}

func editDistance(_ a: [String], _ b: [String]) -> Int {
    var row = Array(0...b.count)
    for i in 0..<a.count {
        var prev = row[0]
        row[0] = i + 1
        for j in 0..<b.count {
            let cur = row[j + 1]
            row[j + 1] = min(prev + (a[i] == b[j] ? 0 : 1), row[j] + 1, cur + 1)
            prev = cur
        }
    }
    return row[b.count]
}

func percentile(_ v: [Double], _ p: Double) -> Double {
    let s = v.sorted()
    return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * p))]
}

switch args.first {
case "bench":
    // bench <dir with refs.json + wav files> <model>
    struct Ref: Codable { let id: String; let asr: String; let duration: Double }
    let dir = URL(fileURLWithPath: args[1])
    let all = try JSONDecoder().decode([Ref].self, from: Data(contentsOf: dir.appendingPathComponent("refs.json")))
    let stride = args.count > 3 ? Int(args[3])! : 1
    let refs = all.enumerated().filter { $0.offset % stride == 0 }.map(\.element)
    let model = SpeechModel(rawValue: args[2])!
    let engine = SpeechEngine()
    let t0 = Date()
    try await engine.load(model)
    print("load", String(format: "%.1fs", Date().timeIntervalSince(t0)))
    var errors = 0, total = 0, times: [Double] = [], out: [[String: String]] = []
    for r in refs {
        let samples = try SpeechEngine.loadAudio(audioFile(dir, r.id))
        let t = try await engine.transcribe(samples)
        times.append(t.seconds * 1000)
        let skip: Set<String> = ["um", "uh", "uhm", "hmm", "mhm"]
        let a = CleanupGuard.tokens(r.asr).filter { !skip.contains($0) }, b = CleanupGuard.tokens(t.text).filter { !skip.contains($0) }
        errors += editDistance(a, b); total += a.count
        out.append(["id": r.id, "ref": r.asr, "hyp": t.text])
    }
    try JSONEncoder().encode(out).write(to: dir.appendingPathComponent("out-\(model.rawValue).json"))
    print(model.rawValue, "n=\(refs.count) words=\(total)",
          String(format: "disagreement=%.2f%% p50=%.0fms p90=%.0fms p99=%.0fms",
                 100 * Double(errors) / Double(max(1, total)),
                 percentile(times, 0.5), percentile(times, 0.9), percentile(times, 0.99)))
case "download":
    let t0 = Date()
    try await SpeechEngine().load(SpeechModel(rawValue: args[1])!)
    print(args[1], "ready in", Int(Date().timeIntervalSince(t0)), "s")
case "transcribe":
    let engine = SpeechEngine()
    try await engine.load(AppSettings().model)
    try? await LocalModel.install()
    await engine.prepareGaps()
    for f in args.dropFirst() {
        let audio = try SpeechEngine.loadAudio(URL(fileURLWithPath: f)), t0 = Date()
        var voice = VoiceActivity(); voice.add(audio)
        let out = try await LiveDraft(engine: engine, finisher: Finisher(settings: AppSettings(), lexicon: Lexicon()), category: .other).final(audio, voice: voice)
        print(out.result.text, args.count > 2 ? "[\(Int(Date().timeIntervalSince(t0) * 1000)) ms]" : "")
    }
case "names":
    // names <names.txt> <folder of <line number>-<anything>.wav> [texts.json]: how often a dictionary name comes out
    // right, without and with the dictionary, and which of the given texts the dictionary changes by mistake.
    let names = try String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n").map(String.init)
    let real: @MainActor @Sendable (String) -> Bool = { NSSpellChecker.shared.checkSpelling(of: $0, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
    var lexicon = Lexicon(); names.forEach { lexicon.add(word: $0) }
    var plainSettings = AppSettings(); plainSettings.cleanup = .rules
    let without = Finisher(settings: plainSettings, lexicon: Lexicon(), isRealWord: real), with = Finisher(settings: plainSettings, lexicon: lexicon, isRealWord: real)
    let engine = SpeechEngine()
    try await engine.load(args.contains("--ultra") ? .ultra : .nano)
    if args.contains("--ultra"), args.contains("--steer") { await engine.setVocabulary(names) }
    var n = 0, before = 0, after = 0
    for f in try FileManager.default.contentsOfDirectory(atPath: args[2]).filter({ $0.hasSuffix(".wav") }).sorted() {
        guard let line = Int(f.prefix { $0.isNumber }), line < names.count else { continue }
        let heard = try await engine.transcribe(SpeechEngine.loadAudio(URL(fileURLWithPath: args[2] + "/" + f))).text
        let a = await without.finish(heard, category: .other).text, b = await with.finish(heard, category: .other).text
        let okA = a.lowercased().contains(names[line].lowercased()), okB = b.contains(names[line])
        n += 1; before += okA ? 1 : 0; after += okB ? 1 : 0
        if !okB { print("  missed", names[line], "|", b) }
    }
    print("names right: \(before) of \(n) without the dictionary, \(after) with it")
    if args.count > 3, args[3].hasSuffix(".json") {
        let texts = try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
        var changed = 0
        for t in texts {
            let a = await without.finish(t, category: .other).text, b = await with.finish(t, category: .other).text
            guard a.lowercased() != b.lowercased() else { continue }
            changed += 1
            let x = a.split(separator: " "), y = b.split(separator: " ")
            let from = zip(x, y).prefix { $0 == $1 }.count
            print("  changed:", x.dropFirst(max(0, from - 1)).prefix(5).joined(separator: " "), "=>", y.dropFirst(max(0, from - 1)).prefix(5).joined(separator: " "))
        }
        print("texts changed: \(changed) of \(texts.count)")
    }
case "hear":
    // hear <folder of wavs> <out.json> <auto|en|de> [--mixed] [--code] [--names file] [--finish] [--part n of]: what is written
    // for each file. --names takes a file of code whose names are listened for.
    let engine = SpeechEngine()
    try await engine.load(args.contains("--ultra") ? .ultra : .nano)
    let language = args[3] == "auto" ? nil : args[3]
    let english: @MainActor @Sendable (String) -> Bool = { NSSpellChecker.shared.checkSpelling(of: $0, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
    var lexicon = Lexicon(); lexicon.add(word: "Uni Saarland")
    await engine.setVocabulary(lexicon.words)
    if args.contains("--mixed") { await engine.setGerman(true, isRealWord: english) }
    var hearSettings = AppSettings(); hearSettings.smartBudget = 20
    let code = try args.firstIndex(of: "--names").map { CodeNames.find(in: try String(contentsOfFile: args[$0 + 1], encoding: .utf8)) } ?? []
    if !args.contains("--mixed") { await engine.setGerman(false, isRealWord: english) }
    let hints = args.contains("--code") ? Hints(settings: hearSettings, lexicon: lexicon, category: .ai, names: code) : Hints()
    let finisher = Finisher(settings: hearSettings, lexicon: lexicon, isRealWord: english)
    let (part, parts) = args.firstIndex(of: "--part").map { (Int(args[$0 + 1])!, Int(args[$0 + 2])!) } ?? (0, 1)
    var heard: [String: String] = [:], times: [Double] = []
    for f in try FileManager.default.contentsOfDirectory(atPath: args[1]).filter({ $0.hasSuffix(".wav") }).sorted().enumerated().filter({ $0.offset % parts == part }).map(\.element) {
        let t = try await engine.transcribe(SpeechEngine.loadAudio(URL(fileURLWithPath: args[1] + "/" + f)), language: language, hints: hints)
        heard[f] = args.contains("--finish") ? await finisher.finish(t.text, category: .other).text : t.text; times.append(t.seconds * 1000)
    }
    try JSONEncoder().encode(heard).write(to: URL(fileURLWithPath: args[2]))
    print(args[3], heard.count, "files", String(format: "p50=%.0fms p90=%.0fms", percentile(times, 0.5), percentile(times, 0.9)))
case "install":
    try await LocalModel.install { _ in }
    print("cleanup model:", LocalModel.path.path)
case "format":
    // format <pairs.json> <even|odd> [--show n]: how close the rules come to another formatter's output.
    let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[1]))) as! [[Any]]
    let half = args[2] == "even" ? 0 : 1
    func plain(_ s: String) -> [String] {
        let t = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^(\d+\. |- )"#, with: "", options: .regularExpression)
        return words(t)
    }
    var before = 0, after = 0, total = 0, exact = 0, n = 0, time = 0.0
    var lists = (both: 0, ours: 0, theirs: 0), paras = (both: 0, ours: 0, theirs: 0)
    var worst: [(Int, String, String, String)] = []
    var s = AppSettings(); s.smartBudget = 20; s.language = "en"
    let finisher = Finisher(settings: s, lexicon: Lexicon())
    _ = await LocalModel.shared.prepare()
    for (i, r) in raw.enumerated() where i % 2 == half {
        let said = r[0] as! String, wanted = r[1] as! String
        let t0 = Date()
        let got = args.contains("--model") ? await finisher.finish(said, category: .other).text : TextPipeline.clean(said)
        time += Date().timeIntervalSince(t0)
        let w = plain(wanted), e = editDistance(w, plain(got))
        before += editDistance(w, words(said)); after += e; total += w.count; n += 1
        if e == 0 { exact += 1 }
        let ol = got.range(of: #"(?m)^(\d+\. |- )"#, options: .regularExpression) != nil, tl = wanted.contains("<li")
        if ol && tl { lists.both += 1 }; if ol { lists.ours += 1 }; if tl { lists.theirs += 1 }
        let op = got.contains("\n\n") && !ol, tp = wanted.contains("\n\n") && !tl
        if op && tp { paras.both += 1 }; if op { paras.ours += 1 }; if tp { paras.theirs += 1 }
        worst.append((e, said, wanted, got))
    }
    print(String(format: "n=%d word gap: raw %.2f%% -> ours %.2f%%  same words %.0f%%  %.2f ms each", n, 100 * Double(before) / Double(total), 100 * Double(after) / Double(total), 100 * Double(exact) / Double(n), time * 1000 / Double(n)))
    print("lists", lists, "paragraphs", paras)
    if let k = args.firstIndex(of: "--dump") { try JSONSerialization.data(withJSONObject: worst.map { [$0.1, $0.2, $0.3] }).write(to: URL(fileURLWithPath: args[k + 1])) }
    if let k = args.firstIndex(of: "--show") {
        for x in worst.filter({ $0.1.count < 300 }).sorted(by: { $0.0 > $1.0 }).prefix(Int(args[k + 1])!) { print("\n[\(x.0)] RAW:", x.1, "\n  THEIRS:", x.2, "\n  OURS:  ", x.3) }
    }
case "spec":
    let all = Behaviour.examples(try String(contentsOfFile: args.count > 1 ? args[1] : "spec/behaviour.txt", encoding: .utf8))
    for e in all where !e.passes { print("line \(e.line): \(e.said)\n  should be: \(e.typed)\n  is:        \(e.got)") }
    print("\(all.filter(\.passes).count) of \(all.count) examples pass")
case "seal":
    // seal <audio>: cuts off the network, then runs everything the app does.
    let engine = SpeechEngine()
    try await engine.load(AppSettings().model)
    _ = await LocalModel.shared.prepare()
    print("before:", await Seal.attempt(), " seal engaged:", Seal.engage(ollama: false), " after:", await Seal.attempt())
    let audio = try SpeechEngine.loadAudio(URL(fileURLWithPath: args[1]))
    let heard = try await engine.transcribe(audio)
    print("speech:", heard.text)
    let done = await Finisher(settings: AppSettings(), lexicon: Lexicon()).finish(heard.text, category: .other)
    print("cleanup:", done.text)
    do { print("edit:", try await Rewriter(settings: AppSettings()).edit(selection: "hey send me the file", instruction: "make this polite")) }
    catch { print("edit failed:", error.localizedDescription) }
    let t0 = Date()
    let said = try await engine.words(audio)
    print("word times in", Int(Date().timeIntervalSince(t0) * 1000), "ms")
    for l in Receipt(said: said, typed: done.text).lines { print(String(format: "  %5.2f-%5.2f", l.word.start, l.word.end), l.word.text, l.fate == .kept ? "" : "\(l.fate)") }
    let second = SpeechEngine()
    try await second.load(.ultra)
    print("second model while sealed:", try await second.transcribe(audio).text)
case "memory":
    func footprint() -> Int {
        var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(info.phys_footprint) >> 20
    }
    let engine = SpeechEngine()
    try await engine.load(AppSettings().model)
    print("speech model:", footprint(), "MB")
    let t0 = Date()
    _ = await LocalModel.shared.prepare()
    print("cleanup model loaded in", Int(Date().timeIntervalSince(t0) * 1000), "ms")
    _ = await LocalModel.shared.tidy("so um this is is a test of the memory", deadline: Date().addingTimeInterval(5))
    print("with cleanup model:", footprint(), "MB")
    await LocalModel.shared.unload()
    print("after idle unload:", footprint(), "MB")
case "math":
    // One spoken line per input line.
    var ms = AppSettings(); ms.cleanup = .rules; ms.language = "en"
    while let line = readLine() { print(await Finisher(settings: ms, lexicon: Lexicon()).finish(line, category: .other).text) }
case "numbers":
    while let line = readLine() { print(line, " => ", TextPipeline.clean(line)) }
case "rules":
    // rules <in.json> <out.json>: cleans an array of strings with the rules alone.
    let list = try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
    try JSONEncoder().encode(list.map { TextPipeline.clean($0) }).write(to: URL(fileURLWithPath: args[2]))
case "edit":
    // echo "text" | edit "instruction" [ollama model]
    var s = AppSettings()
    if args.count > 2 { s.rewriter = .ollama; s.ollamaModel = args[2] }
    let text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    print(try await Rewriter(settings: s).edit(selection: text, instruction: args[1]))
case "tidy":
    // One transcript per input line.
    _ = await LocalModel.shared.prepare()
    var times: [Double] = []
    while let line = readLine() {
        var s = AppSettings(); s.language = "en"
        let t0 = Date()
        let r = await Finisher(settings: s, lexicon: Lexicon()).finish(line, category: .other)
        times.append(Date().timeIntervalSince(t0) * 1000)
        print(line, "\n   =>", r.text.replacingOccurrences(of: "\n", with: "\n      "))
    }
    print(String(format: "p50=%.0fms p90=%.0fms", percentile(times, 0.5), percentile(times, 0.9)))
case "live":
    // live <dir> [every-nth]: plays recordings as if spoken now and reports the wait after release.
    struct Ref: Codable { let id: String; let asr: String; let duration: Double; let e2e: Double }
    let dir = URL(fileURLWithPath: args[1])
    let all = try JSONDecoder().decode([Ref].self, from: Data(contentsOf: dir.appendingPathComponent("refs.json")))
    let nth = args.count > 2 ? Int(args[2]) ?? 1 : 1
    let engine = SpeechEngine()
    try await engine.load(AppSettings().model)
    if args.contains("--mixed") {
        await engine.setGerman(true) { NSSpellChecker.shared.checkSpelling(of: $0, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
    }
    _ = await LocalModel.shared.prepare()
    var waits: [Double] = [], theirs: [Double] = [], ready = 0, changed = 0, unheard = 0, cut = 0, gapLive = 0, gapFull = 0, total = 0
    for r in all.enumerated().filter({ $0.offset % nth == 0 }).map(\.element) {
        let audio = try SpeechEngine.loadAudio(audioFile(dir, r.id))
        let draft = LiveDraft(engine: engine, finisher: Finisher(settings: AppSettings(), lexicon: Lexicon()), category: .other)
        var voice = VoiceActivity(), cost = 0.0, startedAt = 0
        for at in stride(from: 0, to: audio.count, by: 1600) {
            let end = min(audio.count, at + 1600)
            voice.add(Array(audio[at..<end]))
            let t0 = Date()
            if await draft.consider({ Array(audio[..<end]) }, voice: voice) != nil { cost = Date().timeIntervalSince(t0); startedAt = end }
            else if end % 24_000 < 1600, voice.heardSpeech, voice.silence < LiveDraft.pause { _ = await draft.preview(Array(audio[..<end])) }
        }
        if !voice.heardSpeech { unheard += 1 }
        let t0 = Date()
        let out = try await draft.final(audio, voice: voice)
        let last = Date().timeIntervalSince(t0)
        // A draft that began shortly before the release may still have been running.
        let wait = last < 0.002 ? max(0, cost - Double(audio.count - startedAt) / 16_000) : last
        if last < 0.002 { ready += 1 }
        waits.append(wait * 1000)
        if args.contains("--slow"), wait > 0.35 { print(String(format: "  slow: %.0fs audio %.0fms", r.duration, wait * 1000)) }
        if r.e2e > 0 { theirs.append(r.e2e) }
        let whole = try await engine.transcribe(audio)
        let a = CleanupGuard.tokens(r.asr), full = CleanupGuard.tokens(whole.text), live = CleanupGuard.tokens(out.raw)
        gapLive += editDistance(a, live); gapFull += editDistance(a, full); total += a.count
        // The dangerous case: the end of the sentence never made it.
        if let last = full.last, !live.suffix(3).contains(last), live.count < full.count { cut += 1; print("  CUT full:", whole.text.suffix(60), "| live:", out.raw.suffix(60)) }
        if words(whole.text) != words(out.raw) {
            changed += 1
            if args.contains("--show") { print("  full:", whole.text.suffix(90), "\n  live:", out.raw.suffix(90)) }
        }
    }
    print("n=\(waits.count) ready from a pause=\(ready) words differ from a full pass=\(changed) endings cut=\(cut) no speech found=\(unheard)")
    print(String(format: "gap to Wispr transcript: live %.2f%%, full pass %.2f%%", 100 * Double(gapLive) / Double(total), 100 * Double(gapFull) / Double(total)))
    print(String(format: "Undertone wait p50=%.0f p90=%.0f p99=%.0f ms", percentile(waits, 0.5), percentile(waits, 0.9), percentile(waits, 0.99)))
    print(String(format: "Wispr     wait p50=%.0f p90=%.0f p99=%.0f ms (as logged, same clips)", percentile(theirs, 0.5), percentile(theirs, 0.9), percentile(theirs, 0.99)))
default:
    print("usage: undertone-cli transcribe <audio> | install | tidy | live <dir> [nth] | bench <dir> <model> [nth] | format <pairs> <even|odd> [--model]")
}

LocalModel.shutDown()

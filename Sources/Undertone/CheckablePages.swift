import AVFoundation
import Charts
import SwiftUI
import UndertoneCore

// MARK: Seal

struct SealRow: View {
    @ObservedObject var app: AppModel
    @State private var proof: Seal.Proof?
    @State private var trying = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: app.isSealed ? "lock.fill" : "lock.open").foregroundStyle(app.isSealed ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.isSealed ? "Cut off from the network" : "Network access is on").fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Test It") {
                trying = true
                Task { proof = await Seal.attempt(); trying = false }
            }.disabled(trying)
        }
    }

    private var detail: String {
        switch proof {
        case .refused: return "Undertone just tried to connect to the internet and macOS refused."
        case .connected: return "Undertone just connected to the internet, so it is not cut off."
        case .inconclusive: return "The connection failed, but only because this Mac seems to be offline."
        case nil:
            if app.isSealed { return "macOS refuses every connection this app tries, until it restarts." }
            if app.settings.rewriter == .custom { return "Voice edits use a custom server, so Undertone stays online." }
            return app.settings.seal ? "It is cut off as soon as the models are ready." : "Turn on the cut-off in Settings."
        }
    }
}

// MARK: Receipt

@MainActor
final class Player: ObservableObject {
    @Published var time = -1.0
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var stopAt = 0.0

    func load(_ url: URL) { player = try? AVAudioPlayer(contentsOf: url); player?.prepareToPlay() }

    func play(from start: Double, to end: Double? = nil) {
        guard let player else { return }
        player.currentTime = max(0, start)
        stopAt = end ?? player.duration
        player.play()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let p = self.player else { return }
                self.time = p.currentTime
                if !p.isPlaying || p.currentTime >= self.stopAt { self.stop() }
            }
        }
    }

    func stop() { player?.pause(); timer?.invalidate(); time = -1 }
}

/// Shows every spoken word, what became of it, and plays the moment it was said.
struct ReceiptView: View {
    @ObservedObject var app: AppModel
    let dictation: Dictation
    @StateObject private var player = Player()
    @State private var receipt: Receipt?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What you said").font(.title2.weight(.semibold))
            if let receipt {
                Text(summary(receipt)).foregroundStyle(.secondary)
                ScrollView {
                    Flow(spacing: 5) { ForEach(receipt.lines) { line in word(line) } }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                Text("What was typed").font(.headline)
                ScrollView { Text(dictation.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 120)
            } else if let problem {
                Text(problem).foregroundStyle(.secondary)
                Spacer()
            } else {
                ProgressView("Finding each word in the recording").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Button("Play All") { player.play(from: 0) }.disabled(receipt == nil)
                Spacer()
                Button("Done") { player.stop(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 600, height: 480)
        .task { await load() }
    }

    private func summary(_ r: Receipt) -> String {
        func n(_ c: Int, _ what: String) -> String { "\(c) \(c == 1 ? "word" : "words") \(what)" }
        return "\(n(r.lines.count, "heard")), \(r.removed) left out, \(r.changed) changed. Click a word to hear it."
    }

    private func word(_ l: Receipt.Line) -> some View {
        let now = player.time >= l.word.start && player.time < max(l.word.end, l.word.start + 0.08)
        return Button { player.play(from: l.word.start - 0.05, to: l.word.end + 0.08) } label: {
            HStack(spacing: 3) {
                switch l.fate {
                case .kept: Text(l.word.text)
                case .removed: Text(l.word.text).strikethrough().foregroundStyle(.secondary)
                case .changed(let to):
                    Text(l.word.text).strikethrough().foregroundStyle(.secondary)
                    Text(to).fontWeight(.medium)
                }
            }
            .padding(.horizontal, 4).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(now ? Color.accentColor.opacity(0.3) : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityHint(l.fate == .removed ? "Left out. Plays this word" : "Plays this word")
    }

    private func load() async {
        guard let name = dictation.audio else { return problem = "This recording is no longer kept." }
        let url = Folders.audio.appendingPathComponent(name)
        player.load(url)
        do {
            let said = try await app.engine.words(SpeechEngine.loadAudio(url), language: app.settings.language)
            guard !said.isEmpty else { return problem = "No words could be placed in this recording." }
            receipt = Receipt(said: said, typed: dictation.text)
        } catch { problem = error.localizedDescription }
    }
}

/// Lays words out like text, wrapping at the edge.
struct Flow: SwiftUI.Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? 500).size
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, width: b.width).points) {
            v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified)
        }
    }
    private func place(_ views: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing * 0.4
            row = max(row, s.height)
        }
        return (points, CGSize(width: width, height: y + row))
    }
}

// MARK: Speaking

struct SpeakingPage: View {
    @ObservedObject var app: AppModel
    @State private var habits = SpeechHabits([])

    var body: some View {
        Group {
            if habits.words < 50 {
                ContentUnavailableView("Not enough yet", systemImage: "chart.bar",
                    description: Text("Dictate about 50 words and this page shows how you speak. It is worked out on this Mac."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .top, spacing: 36) {
                            figure(habits.rate.formatted(.number.precision(.fractionLength(1))), "fillers in 100 words")
                            figure(Int(habits.pace).formatted(), "words a minute")
                            figure(habits.restarts.formatted(), "restarts")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Fillers in 100 words, by week").font(.headline)
                            Chart(habits.weeks) { w in
                                BarMark(x: .value("Week", w.start.formatted(.dateTime.day().month())), y: .value("Fillers in 100 words", w.rate), width: .fixed(26))
                                    .foregroundStyle(Color.accentColor)
                                    .annotation(position: .top) {
                                        Text(w.rate.formatted(.number.precision(.fractionLength(1)))).font(.caption).foregroundStyle(.secondary)
                                    }
                            }
                            .frame(height: 180)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("What you lean on").font(.headline)
                            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                                ForEach(habits.habits.prefix(8)) { h in
                                    GridRow {
                                        Text("“\(h.phrase)”")
                                        Text(h.count == 1 ? "once" : "\(h.count) times").foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                            Text("Um, uh, “you know” and filler “like” count as fillers. The rest are just habits.").foregroundStyle(.secondary)
                        }
                    }
                    .padding(28).frame(maxWidth: 720, alignment: .leading)
                }
            }
        }
        .task(id: app.stats) { habits = SpeechHabits(app.history.recent(limit: 5_000)) }
    }

    private func figure(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.title.weight(.semibold)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }
    }
}

// MARK: Hearing test

/// Plays the user's own recordings and hides which model wrote which version.
struct HearingTestPage: View {
    @ObservedObject var app: AppModel
    /// Starts by itself, for the snapshot tool.
    var autostart = false
    @StateObject private var player = Player()

    struct Round: Identifiable { let id: String; let url: URL; let a: String; let b: String; let aIsCurrent: Bool }
    enum Stage: Equatable { case intro, running(Double), judging, done, failed(String) }

    @State private var other: SpeechModel?
    @State private var stage = Stage.intro
    @State private var rounds: [Round] = []
    @State private var at = 0
    @State private var same = 0
    @State private var current = 0
    @State private var rival = 0

    private var installed: [SpeechModel] { SpeechModel.allCases.filter { $0 != app.settings.model && SpeechEngine.isInstalled($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch stage {
            case .intro: intro
            case .running(let p): ProgressView("Both models are listening to your recordings", value: p).frame(maxWidth: 360)
            case .judging: judge
            case .done: result
            case .failed(let why): Text(why); Button("Back") { stage = .intro }
            }
            Spacer(minLength: 0)
        }
        .padding(28).frame(maxWidth: 720, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if other == nil { other = installed.first }
            if autostart { start() }
        }
        .onDisappear { player.stop() }
    }

    @ViewBuilder private var intro: some View {
        Text("Which model hears you best?").font(.title.weight(.semibold))
        Text("Two models transcribe your own recent recordings. You listen and pick the better version without knowing which model wrote it.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if installed.isEmpty {
            Text("Only one speech model is installed. Choose another one in Settings to download it, then come back.")
        } else {
            Picker("Compare \(app.settings.model.title) with", selection: $other) {
                ForEach(installed) { Text($0.title).tag(Optional($0)) }
            }.fixedSize()
            Button("Start") { start() }.disabled(other == nil || !app.isReady)
        }
    }

    @ViewBuilder private var judge: some View {
        let r = rounds[at]
        Text("Recording \(at + 1) of \(rounds.count)").foregroundStyle(.secondary)
        Button { player.play(from: 0) } label: { Label("Play", systemImage: "play.fill") }.controlSize(.large)
        HStack(alignment: .top, spacing: 16) { version(r.a, r.b) { vote(r.aIsCurrent) }; version(r.b, r.a) { vote(!r.aIsCurrent) } }
        Button("Neither is better") { same += 1; next() }
    }

    private func version(_ text: String, _ against: String, pick: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView { marked(text, against).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 150)
            Button("This one is right", action: pick)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    /// Words the other version does not have in the same place are bold.
    private func marked(_ text: String, _ against: String) -> Text {
        let words = text.split(separator: " ").map { SpokenWord(text: String($0), start: 0, end: 0) }
        return Receipt(said: words, typed: against).lines.reduce(Text("")) { t, l in
            t + (l.fate == .kept ? Text(l.word.text + " ") : Text(l.word.text + " ").bold().foregroundColor(.accentColor))
        }
    }

    @ViewBuilder private var result: some View {
        if rounds.isEmpty {
            Text("They heard the same words").font(.title.weight(.semibold))
            Text("Both models wrote the same words for every recording tried, so keep the one you have.").foregroundStyle(.secondary)
        } else {
            let name = other?.title ?? ""
            Text(rival > current ? "\(name) hears you better" : current > rival ? "Your current model hears you better" : "It is a draw").font(.title.weight(.semibold))
            Text("\(app.settings.model.title): \(current). \(name): \(rival). No difference: \(same).").foregroundStyle(.secondary)
            if rounds.count < 8 { Text("That is a small number of recordings, so treat it as a hint.").foregroundStyle(.secondary) }
            if rival > current, let other { Button("Use \(name)") { app.settings.model = other; stage = .intro } }
        }
        Button("Test Again") { stage = .intro }
    }

    private func vote(_ forCurrent: Bool) { if forCurrent { current += 1 } else { rival += 1 }; next() }

    private func next() {
        player.stop()
        if at + 1 < rounds.count { at += 1; player.load(rounds[at].url) } else { stage = .done }
    }

    private func start() {
        guard let other else { return }
        let clips = app.history.recent(limit: 300).filter { $0.audio != nil && $0.seconds > 2 && $0.seconds < 60 }.prefix(30)
        guard clips.count >= 3 else { stage = .failed("Dictate a few more times first. The test needs at least three recordings."); return }
        rounds = []; at = 0; same = 0; current = 0; rival = 0
        stage = .running(0)
        Task {
            do {
                let second = SpeechEngine()
                try await second.load(other)
                for (i, d) in clips.enumerated() {
                    let url = Folders.audio.appendingPathComponent(d.audio!)
                    guard let audio = try? SpeechEngine.loadAudio(url) else { continue }
                    let x = try await app.engine.transcribe(audio, language: app.settings.language).text
                    let y = try await second.transcribe(audio, language: app.settings.language).text
                    let fair = { (s: String) in CleanupGuard.tokens(s).filter { !["um", "uh"].contains($0) } }
                    if fair(x) != fair(y), rounds.count < 10 {
                        let flip = Bool.random()
                        rounds.append(Round(id: d.id, url: url, a: flip ? x : y, b: flip ? y : x, aIsCurrent: flip))
                    }
                    stage = .running(Double(i + 1) / Double(clips.count))
                    if rounds.count == 10 { break }
                }
                if let first = rounds.first { player.load(first.url); stage = .judging } else { stage = .done }
            } catch { stage = .failed(error.localizedDescription) }
        }
    }
}

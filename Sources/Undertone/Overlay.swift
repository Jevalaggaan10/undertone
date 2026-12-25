import AppKit
import SwiftUI

@MainActor
final class OverlayModel: ObservableObject {
    enum Stage: Equatable { case arming, listening, working(String), message(String), carrying(String) }
    @Published var stage = Stage.arming
    @Published var isCommand = false
    @Published var isLocked = false
    @Published var preview = ""
    @Published var levels = [CGFloat](repeating: 0, count: 28)
}

/// The floating bar. A non-activating panel, so it never takes focus from the app being typed into.
@MainActor
final class Overlay {
    let model = OverlayModel()
    var onFinish: (() -> Void)?
    var onCancel: (() -> Void)?
    private var hideTask: Task<Void, Never>?

    private lazy var panel: NSPanel = {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 180), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.contentView = NSHostingView(rootView: OverlayView(
            model: model, finish: { [weak self] in self?.onFinish?() }, cancel: { [weak self] in self?.onCancel?() }))
        return p
    }()

    func showArming(command: Bool, near app: NSRunningApplication?) {
        hideTask?.cancel()
        model.isCommand = command
        model.isLocked = false
        model.preview = ""
        model.levels = [CGFloat](repeating: 0, count: 28)
        model.stage = .arming
        present()
    }

    func showListening() { model.stage = .listening }

    func lock() {
        model.isLocked = true
        panel.ignoresMouseEvents = false
    }

    func showWorking(_ what: String = "") {
        panel.ignoresMouseEvents = true
        model.isLocked = false
        model.stage = .working(what)
    }

    func showMessage(_ text: String) {
        hideTask?.cancel()
        panel.ignoresMouseEvents = true
        model.isLocked = false
        model.preview = ""
        model.stage = .message(text)
        present()
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled { self?.hide() }
        }
    }

    /// Stays up until the text has found a place.
    func showCarrying(_ text: String) {
        hideTask?.cancel()
        panel.ignoresMouseEvents = true
        model.isLocked = false
        model.preview = ""
        model.stage = .carrying(text)
        present()
    }

    func hide() {
        hideTask?.cancel()
        panel.ignoresMouseEvents = true
        panel.orderOut(nil)
    }

    func push(level: Float) {
        // Speech sits around 0.01 to 0.2; a square root spreads the quiet end.
        let v = CGFloat(min(1, max(0, (level * 9).squareRoot() - 0.12)))
        model.levels.removeFirst()
        model.levels.append(v)
    }

    private func present() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.minY + 14))
        }
        panel.orderFrontRegardless()
    }
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    let finish: () -> Void
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { model.isCommand ? Color(red: 1, green: 0.72, blue: 0.35) : Color(red: 0.55, green: 0.9, blue: 0.78) }

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            if !model.preview.isEmpty, model.stage == .listening {
                Text(model.preview)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(3)
                    .truncationMode(.head)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(plate(12))
                    .frame(maxWidth: 440)
            }
            bar
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.stage)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.isLocked)
        .environment(\.colorScheme, .dark)
    }

    private func plate(_ r: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: r, style: .continuous)
            .fill(Color(red: 0.07, green: 0.08, blue: 0.09).opacity(0.94))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    private var bar: some View {
        HStack(spacing: 10) {
            switch model.stage {
            case .arming:
                Circle().fill(.white.opacity(0.35)).frame(width: 7, height: 7)
                Text("Starting").foregroundStyle(.white.opacity(0.6))
            case .listening:
                if model.isLocked { button("xmark", "Cancel dictation", cancel) }
                if model.isCommand { Text("Edit").foregroundStyle(accent) }
                wave
                if model.isLocked { button("checkmark", "Finish dictation", finish) }
            case .working(let what):
                ProgressView().controlSize(.small).scaleEffect(0.75).frame(width: 14, height: 14)
                if !what.isEmpty { Text(what).foregroundStyle(.white.opacity(0.75)) }
            case .carrying(let text):
                Image(systemName: "hand.point.up.left").foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Click where this should go").foregroundStyle(.white.opacity(0.92))
                    Text(text).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: 320, alignment: .leading).fixedSize(horizontal: true, vertical: false).padding(.vertical, 6)
            case .message(let text):
                Text(text).foregroundStyle(.white.opacity(0.92)).lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 14)
        .frame(minHeight: 32)
        .background(plate(16))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var wave: some View {
        HStack(spacing: 2.5) {
            ForEach(model.levels.indices, id: \.self) { i in
                Capsule().fill(accent.opacity(0.45 + 0.55 * Double(i) / 28)).frame(width: 2.5, height: 3 + 17 * model.levels[i])
            }
        }
        .frame(height: 20)
        .accessibilityLabel("Listening")
    }

    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.16))).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

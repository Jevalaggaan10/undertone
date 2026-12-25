import AppKit
import Carbon.HIToolbox
import UndertoneCore

/// Listens for the dictation key system-wide.
///
/// Runs on its own thread: an event tap on a busy main thread would make the whole Mac's keyboard lag.
/// Keystrokes are only compared with the hotkey and never stored.
final class HotkeyTap {
    enum Event { case start(command: Bool), command, lock, finish, cancel, pasteLast, transform(Int), place, dropCarried }

    static let ownEvent: Int64 = 0x554E_4452  // marks events Undertone itself posts

    var onEvent: ((Event) -> Void)?
    /// The user typed or clicked, so the cursor may have moved.
    var onUserInput: (() -> Void)?

    private var machine = HotkeyMachine()
    private var choice: HotkeyChoice = .fn
    private var suspended = false
    private let lock = NSLock()
    private var tap: CFMachPort?
    private var loop: CFRunLoop?

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    private var transformCount = 0
    private var carrying = false

    /// While text is waiting for a place, the next click and Escape are about that text.
    func setCarrying(_ on: Bool) { lock.withLock { carrying = on } }

    func configure(_ c: HotkeyChoice) { lock.withLock { choice = c } }
    /// How many of Option+1 to Option+9 to claim. 0 leaves them to other apps.
    func claimTransforms(_ n: Int) { lock.withLock { transformCount = min(9, n) } }

    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, info in
                Unmanaged<HotkeyTap>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
            }, userInfo: me)
        else { return false }
        tap = t
        let source = CFMachPortCreateRunLoopSource(nil, t, 0)
        let thread = Thread { [weak self] in
            self?.loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: t, enable: true)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.name = "undertone.hotkey"
        thread.start()
        return true
    }

    /// Hands-free from the menu or the floating bar.
    func toggle() {
        let action = lock.withLock { machine.toggle() }
        emit(action, command: false)
        if action == .start { onEvent?(.lock) }
    }
    func reset() { lock.withLock { machine.reset() } }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.ownEvent { return pass }
        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .leftMouseDown:
            onUserInput?()
        case .leftMouseUp:
            if lock.withLock({ carrying }) { onEvent?(.place) }
        case .flagsChanged:
            return modifier(event, now) ? nil : pass
        case .keyDown:
            onUserInput?()
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            if code == kVK_ANSI_V, flags.contains([.maskControl, .maskCommand]), !flags.contains(.maskShift) {
                onEvent?(.pasteLast)
                return nil
            }
            if code == kVK_Escape, lock.withLock({ carrying && !machine.isActive }) {
                onEvent?(.dropCarried)
                return nil
            }
            let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
            if flags.contains(.maskAlternate), !flags.contains(.maskCommand), !flags.contains(.maskControl), !flags.contains(.maskShift),
                let n = digits.firstIndex(of: code), n < lock.withLock({ transformCount })
            {
                onEvent?(.transform(n))
                return nil
            }
            let (action, swallow) = lock.withLock { () -> (HotkeyMachine.Action, Bool) in
                if code == kVK_Escape, machine.isActive { return (machine.escape(), true) }
                if code == kVK_Space, case .holding = machine.state { return (machine.space(), true) }
                return (machine.otherKey(at: now), false)
            }
            emit(action, command: false)
            if swallow { return nil }
        default: break
        }
        return pass
    }

    /// Returns true when the event should be hidden from other apps.
    private func modifier(_ event: CGEvent, _ now: Double) -> Bool {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let raw = event.flags.rawValue
        let c = lock.withLock { choice }
        let key: (code: Int, bit: UInt64)
        switch c {
        case .fn: key = (kVK_Function, CGEventFlags.maskSecondaryFn.rawValue)
        case .rightOption: key = (kVK_RightOption, 0x40)
        case .rightCommand: key = (kVK_RightCommand, 0x10)
        case .rightControl: key = (kVK_RightControl, 0x2000)
        }
        let commandFlag: CGEventFlags = c == .rightControl ? .maskShift : .maskControl
        if code == key.code {
            let down = raw & key.bit != 0
            let action = lock.withLock { down ? machine.keyDown(at: now) : machine.keyUp(at: now) }
            emit(action, command: event.flags.contains(commandFlag))
            if !down, case .tapped = lock.withLock({ machine.state }) {
                DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.36) { [self] in
                    emit(lock.withLock { machine.tapExpired(at: ProcessInfo.processInfo.systemUptime) }, command: false)
                }
            }
            return c == .fn
        }
        if event.flags.contains(commandFlag), case .holding = lock.withLock({ machine.state }) { onEvent?(.command) }
        return false
    }

    private func emit(_ a: HotkeyMachine.Action, command: Bool) {
        switch a {
        case .none: break
        case .start: onEvent?(.start(command: command))
        case .finish: onEvent?(.finish)
        case .cancel: onEvent?(.cancel)
        case .lock: onEvent?(.lock)
        }
    }
}

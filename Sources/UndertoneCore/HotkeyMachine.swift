import Foundation

/// Turns raw key events into dictation actions. No timers and no system calls, so it is fully testable.
///
/// Hold to talk, double-tap (or hold + Space) for hands-free, Escape to cancel.
public struct HotkeyMachine: Sendable {
    public enum Action: Equatable, Sendable { case none, start, finish, cancel, lock }
    public enum State: Equatable, Sendable {
        case idle
        case holding(since: Double)
        case tapped(at: Double)
        case handsFree
        /// Hands-free was ended by a key press that has not been released yet.
        case releasing
    }

    /// Shorter than this counts as a tap, not a hold.
    public var tapLimit = 0.28
    /// A second tap must land within this window.
    public var doubleTapWindow = 0.35
    /// Another key this soon after the hotkey means it was a shortcut such as Fn+Delete.
    public var shortcutWindow = 0.6

    public private(set) var state: State = .idle
    public init() {}

    public var isActive: Bool { state != .idle && state != .releasing }

    public mutating func keyDown(at t: Double) -> Action {
        switch state {
        case .idle:
            state = .holding(since: t)
            return .start
        case .tapped:
            state = .handsFree
            return .lock
        case .handsFree:
            state = .releasing
            return .finish
        case .holding, .releasing:
            return .none
        }
    }

    public mutating func keyUp(at t: Double) -> Action {
        switch state {
        case .holding(let since):
            if t - since < tapLimit {
                state = .tapped(at: t)
                return .none
            }
            state = .idle
            return .finish
        case .releasing:
            state = .idle
            return .none
        default:
            return .none
        }
    }

    /// Call once `doubleTapWindow` has passed after a tap.
    public mutating func tapExpired(at t: Double) -> Action {
        guard case .tapped(let at) = state, t - at >= doubleTapWindow * 0.95 else { return .none }
        state = .idle
        return .cancel
    }

    public mutating func otherKey(at t: Double) -> Action {
        switch state {
        case .holding(let since) where t - since < shortcutWindow:
            state = .idle
            return .cancel
        case .tapped:
            state = .idle
            return .cancel
        default:
            return .none
        }
    }

    public mutating func space() -> Action {
        guard case .holding = state else { return .none }
        state = .handsFree
        return .lock
    }

    public mutating func escape() -> Action {
        guard isActive else { return .none }
        state = .idle
        return .cancel
    }

    /// Starts or ends hands-free from a menu item or button.
    public mutating func toggle() -> Action {
        if isActive {
            state = .idle
            return .finish
        }
        state = .handsFree
        return .start
    }

    public mutating func reset() { state = .idle }
}

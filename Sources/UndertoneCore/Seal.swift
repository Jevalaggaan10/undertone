import Darwin
import Foundation

/// Cuts this process off from the network, for good.
///
/// Once the models are on disk Undertone has no reason to go online, so it asks the macOS kernel to refuse
/// every connection it might try. A process cannot undo this, and anything it starts inherits it.
/// The only way back is to restart the app.
public enum Seal {
    public private(set) static var isOn = false

    /// `ollama` keeps one local port open, for people who edit text with a model on this Mac.
    @discardableResult
    public static func engage(ollama: Bool) -> Bool {
        guard !isOn else { return true }
        typealias Call = @convention(c) (UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_init") else { return false }
        let rules = """
            (version 1)
            (allow default)
            (deny network-outbound)
            (deny network-inbound)
            (deny network-bind)
            (deny mach-lookup (global-name "com.apple.nsurlsessiond"))
            """ + (ollama ? "\n(allow network-outbound (remote ip \"localhost:11434\"))" : "")
        var message: UnsafeMutablePointer<CChar>?
        guard unsafeBitCast(symbol, to: Call.self)(rules, 0, &message) == 0 else { return false }
        isOn = true
        return true
    }

    public enum Proof: Equatable, Sendable {
        case refused, connected, inconclusive
    }

    /// Really tries to open a connection, so the claim can be checked and not just believed.
    public static func attempt() async -> Proof {
        await Task.detached {
            let s = socket(AF_INET, SOCK_STREAM, 0)
            guard s >= 0 else { return .refused }
            defer { close(s) }
            var wait = timeval(tv_sec: 4, tv_usec: 0)
            setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = in_port_t(443).bigEndian
            inet_pton(AF_INET, "1.1.1.1", &a.sin_addr)
            let r = withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            if r == 0 { return .connected }
            // EPERM comes from the kernel's refusal. Other errors only mean there is no internet.
            return errno == EPERM ? .refused : .inconclusive
        }.value
    }
}

import Foundation

/// Reads `spec/behaviour.txt`, the plain-text list of what should be typed for what is said.
public enum Behaviour {
    public struct Example: Sendable, Equatable {
        public var line: Int
        public var said: String
        public var typed: String
        public var got: String { TextPipeline.clean(said) }
        public var passes: Bool { got == typed }
    }

    public static func examples(_ file: String) -> [Example] {
        file.components(separatedBy: "\n").enumerated().compactMap { i, line in
            guard !line.hasPrefix("#"), let r = line.range(of: " => ") else { return nil }
            return Example(
                line: i + 1, said: String(line[..<r.lowerBound]),
                typed: line[r.upperBound...].replacingOccurrences(of: "\\n", with: "\n"))
        }
    }
}

import Foundation

/// Tracks where speech last happened, from loudness alone. Errs towards calling things speech.
public struct VoiceActivity: Sendable {
    /// Total samples seen, and the sample index just after the latest speech.
    public private(set) var count = 0
    public private(set) var speechEnd = 0
    public private(set) var peak: Float = 0
    private var floor: Float = 0.01
    private var partial: [Float] = []
    private static let frame = 320  // 20 ms

    public init() {}

    public var heardSpeech: Bool { speechEnd > 0 }
    public var silence: Double { Double(count - speechEnd) / 16_000 }

    public mutating func add(_ samples: [Float]) {
        partial.append(contentsOf: samples)
        var at = 0
        while partial.count - at >= Self.frame {
            var sum: Float = 0
            for i in at..<(at + Self.frame) { sum += partial[i] * partial[i] }
            at += Self.frame
            count += Self.frame
            let level = (sum / Float(Self.frame)).squareRoot()
            peak = max(peak * 0.9995, level)
            // The floor falls at once and rises slowly, so it settles on the room, not the voice.
            floor = level < floor ? floor * 0.7 + level * 0.3 : min(floor * 1.004, 0.02)
            if level > max(0.0009, floor * 1.7, peak * 0.012) { speechEnd = count }
        }
        partial.removeFirst(at)
    }
}

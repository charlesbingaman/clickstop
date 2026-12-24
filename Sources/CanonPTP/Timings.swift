import Foundation

/// Collects how long each stage takes, so the connection can be judged on numbers.
public struct Timings: Sendable {
    public enum Stage: String, CaseIterable, Sendable {
        case connect = "Connect"
        case firstFrame = "First live view frame"
        case frameGap = "Between live view frames"
        case setting = "Change a setting"
        case shutter = "Shutter command"
        case photoAnnounced = "Shutter to photo ready"
        case photoSaved = "Shutter to photo saved"
        case downloadRate = "Download speed"

        public var unit: String { self == .downloadRate ? "MB/s" : "ms" }
    }

    private var samples: [Stage: [Double]] = [:]

    public init() {}

    public mutating func add(_ stage: Stage, _ value: Double) {
        samples[stage, default: []].append(value)
        // Live view adds tens of samples a second.
        if samples[stage]!.count > 2000 { samples[stage]!.removeFirst(1000) }
    }

    public mutating func add(_ stage: Stage, since start: ContinuousClock.Instant) {
        add(stage, (ContinuousClock.now - start) / .milliseconds(1))
    }

    public struct Summary: Sendable, Equatable {
        public let count: Int
        public let median: Double
        public let p95: Double
    }

    public func summary(_ stage: Stage) -> Summary? {
        guard let sorted = samples[stage]?.sorted(), !sorted.isEmpty else { return nil }
        func rank(_ q: Double) -> Double { sorted[max(0, Int((q * Double(sorted.count)).rounded(.up)) - 1)] }
        return Summary(count: sorted.count, median: rank(0.5), p95: rank(0.95))
    }

    public var report: String {
        Stage.allCases.map { stage in
            guard let s = summary(stage) else { return "\(stage.rawValue): not measured" }
            return String(format: "%@: median %.1f %@, 95th percentile %.1f, %d samples",
                          stage.rawValue, s.median, stage.unit, s.p95, s.count)
        }.joined(separator: "\n")
    }
}

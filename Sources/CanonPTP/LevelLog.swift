import Cameras
import Foundation

/// How a camera has been held, as it came with the live view, for the timing report. It also notices when that is missing.
struct LevelLog: Sendable, CustomStringConvertible {
    /// The numbers of each way of holding the camera that clearly differed from the one before.
    private(set) var seen: [(time: Duration, numbers: [UInt32])] = []
    /// Whether the camera was asked for it, and has to be told when it is over.
    var isAsked = false
    /// What it said to that.
    var answer: String?
    private var missing = 0

    /// - Returns: whether it is time to ask the camera. Not each time, in case it does not know how.
    mutating func add(_ liveView: Data, at time: Duration) -> Bool {
        let body = LiveView.parts(of: liveView).first { $0.type == LiveView.levelPart }?.body
        if let body, body.count >= 16 {
            let reader = ByteReader(body), numbers = (0..<4).compactMap { reader.u32($0 * 4) }
            if isNew(numbers) { seen = seen.suffix(23) + [(time, numbers)] }
        }
        if body.flatMap(LiveView.level) != nil {
            missing = 0
            return false
        }
        missing += 1
        return [10, 100, 1000].contains(missing)
    }

    private func isNew(_ numbers: [UInt32]) -> Bool {
        guard let last = seen.last?.numbers else { return true }
        func turned(_ index: Int) -> Int {
            let turn = abs(Int(numbers[index]) - Int(last[index])) % 36_000
            return min(turn, 36_000 - turn)
        }
        return numbers[0] != last[0] || numbers[1] != last[1] || turned(2) > 3_000 || turned(3) > 3_000
    }

    var description: String {
        (answer.map { "asked for and \($0), " } ?? "")
            + (seen.isEmpty ? "none" : seen.map { entry in
                String(format: "%.1f s %u %u roll %.0f pitch %.0f", entry.time / .seconds(1), entry.numbers[0], entry.numbers[1],
                       Double(entry.numbers[2]) / 100, Double(entry.numbers[3]) / 100)
            }.joined(separator: ", "))
    }
}

import Foundation

/// Waits for an answer of the camera. While the Mac itself is busy, the answer may be here already and nobody has looked yet.
/// So a round counts for little more than its own length, however long it took, and a camera is never blamed for a slow Mac.
@MainActor
enum Patience {
    static func wait(_ limit: Duration, every round: Duration = .milliseconds(20), until isDone: () -> Bool) async throws {
        var left = limit
        while !isDone(), left > .zero {
            let began = ContinuousClock.now
            try await Task.sleep(for: round)
            left -= min(ContinuousClock.now - began, round * 3)
        }
    }
}

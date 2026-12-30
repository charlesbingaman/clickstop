import Foundation
import Testing
@testable import Clickstop

/// The camera's time to answer does not run out while the Mac is busy itself.
@MainActor
struct PatienceTests {
    private func holdUp(for seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @Test func aBusyMacDoesNotCountAgainstTheCamera() async throws {
        var isHere = false
        Task {
            holdUp(for: 1)
            try await Task.sleep(for: .milliseconds(20))
            isHere = true
        }
        try await Patience.wait(.milliseconds(400)) { isHere }
        #expect(isHere)
    }

    @Test func itEndsWithoutAnAnswer() async throws {
        let began = ContinuousClock.now
        try await Patience.wait(.milliseconds(200)) { false }
        #expect(ContinuousClock.now - began >= .milliseconds(150))
    }
}

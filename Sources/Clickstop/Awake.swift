import Foundation

/// Keeps the Mac awake for as long as the work needs it, and no longer. Closing the lid still puts it to sleep.
@MainActor
final class Awake {
    enum Need {
        case nothing
        /// The app must not be slowed down in the background, but the Mac may go to sleep.
        case connection
        /// Something is running that nobody may be watching, such as an interval series over night.
        case work
    }

    private(set) var need = Need.nothing
    private var activity: (any NSObjectProtocol)?
    private var display: (any NSObjectProtocol)?
    private var displayEnd: Task<Void, Never>?
    private var lastUse = ContinuousClock.now - .seconds(3600)

    func keep(for need: Need) {
        guard need != self.need else { return }
        self.need = need
        let before = activity
        activity = switch need {
        case .nothing: nil
        case .connection: ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Connected to a camera")
        case .work: ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Taking or copying photos")
        }
        if let before { ProcessInfo.processInfo.endActivity(before) }
        if need == .nothing { restDisplay() }
    }

    /// The photographer is at work, even without touching the Mac. The display stays on for another quarter of an hour.
    func used() {
        guard need != .nothing, ContinuousClock.now - lastUse > .seconds(10) else { return }
        lastUse = .now
        if display == nil { display = ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "Showing the live view") }
        displayEnd?.cancel()
        displayEnd = Task { [weak self] in
            try? await Task.sleep(for: .seconds(900))
            if !Task.isCancelled { self?.restDisplay() }
        }
    }

    private func restDisplay() {
        displayEnd?.cancel()
        if let display { ProcessInfo.processInfo.endActivity(display) }
        display = nil
        lastUse = .now - .seconds(3600)
    }
}

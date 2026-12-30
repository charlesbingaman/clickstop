import Foundation

/// What someone may use in the version from the App Store: everything for 14 days, and everything for good once it is bought.
/// This remembers what the App Store said last, so that the camera connects at once, also without the internet.
public struct Access: Codable, Equatable, Sendable {
    public static let days = 14
    private static let day: TimeInterval = 86_400
    /// A shoot that began in the trial is never cut off, not even when the camera has to be connected again.
    static let overtime: TimeInterval = 12 * 3600
    /// How long someone who has bought it is believed while the App Store says nothing at all, as after signing out.
    static let trust: TimeInterval = 30 * day

    public var trialBegan: Date?
    /// When the App Store last confirmed that it is bought.
    public var boughtSeen: Date?

    public init(trialBegan: Date? = nil, boughtSeen: Date? = nil) { (self.trialBegan, self.boughtSeen) = (trialBegan, boughtSeen) }

    public enum Stage: Equatable, Sendable {
        case notStarted
        case trial(until: Date)
        /// The trial has ended, and the shoot that began in it goes on.
        case overtime(until: Date)
        case ended(on: Date)
        case bought

        /// Whether a camera may be connected, and every photo imported.
        public var isOpen: Bool {
            switch self {
            case .trial, .overtime, .bought: true
            case .notStarted, .ended: false
            }
        }
    }

    /// - Parameter began: when the app was started.
    public func stage(at now: Date, since began: Date) -> Stage {
        if boughtSeen != nil { return .bought }
        guard let trialBegan else { return .notStarted }
        let end = trialBegan.addingTimeInterval(Double(Self.days) * Self.day)
        if now < end { return .trial(until: end) }
        let late = end.addingTimeInterval(Self.overtime)
        return began < end && now < late ? .overtime(until: late) : .ended(on: end)
    }

    /// The day that has begun counts too, so the first is "14 days left" and the last "1 day left".
    public static func daysLeft(until end: Date, at now: Date) -> Int { min(max(Int((end.timeIntervalSince(now) / day).rounded(.up)), 1), days) }

    /// What the App Store says now.
    public struct Answer: Equatable, Sendable {
        public var trialBegan: Date?
        public var isBought: Bool
        /// The money was given back.
        public var isRefunded: Bool

        public init(trialBegan: Date? = nil, isBought: Bool = false, isRefunded: Bool = false) {
            (self.trialBegan, self.isBought, self.isRefunded) = (trialBegan, isBought, isRefunded)
        }
    }

    public func hearing(_ answer: Answer, at now: Date) -> Access {
        var new = self
        // The first one counts: it cannot be started again.
        new.trialBegan = [trialBegan, answer.trialBegan].compactMap { $0 }.min()
        if answer.isBought {
            new.boughtSeen = now
        } else if answer.isRefunded || boughtSeen.map({ now.timeIntervalSince($0) > Self.trust }) == true {
            new.boughtSeen = nil
        }
        return new
    }

    /// Photos taken up to here can always be imported, because they were taken before or during the trial. Nil if there is no limit.
    /// The camera's clock can be set to another time zone, so a day is added.
    /// - Parameter shift: from this Mac's time to that of the clocks that photos are dated by.
    public static func importLimit(in stage: Stage, shift: TimeInterval) -> Date? {
        switch stage {
        case .trial, .overtime, .bought: nil
        case .notStarted: .distantPast
        case .ended(let end): end.addingTimeInterval(shift + day)
        }
    }
}

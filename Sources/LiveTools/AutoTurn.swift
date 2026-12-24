import Foundation

/// Decides how the live view is turned on screen: upright as the camera is held, until someone turns it by hand.
///
/// - Turning by hand wins until the camera is held another way than it was then.
/// - A camera that looks almost straight down or up is neither horizontal nor vertical, and what it measures jumps about. The
///   picture then stays as it was.
/// - Without anything from the camera the picture stays as it was turned by hand, also after the app was closed.
public struct AutoTurn: Sendable {
    /// Between two turns there are 90 degrees, so a camera held at an angle stays with the one it had for this long.
    static let reach = 57.0
    /// Where a camera begins to look up or down, and where it ends.
    static let steep = 60.0, level = 50.0
    /// So long the camera has to be held another way, in seconds. On its way there it can pass others.
    static let patience = 0.35

    /// Whether the camera has a say.
    public var isOn = true { didSet { if isOn != oldValue { byHand = nil } } }
    /// How it was turned by hand, for as long as the camera has not said anything.
    public var chosen = LiveTurn.none

    /// What makes the picture upright, by the last clear word from the camera.
    public private(set) var held: LiveTurn?
    /// Whether the camera looks almost straight down or up.
    public private(set) var isSteep = false
    private var next: (turn: LiveTurn, since: TimeInterval)?
    /// Turned by hand against the camera, and how that was held then. Nil if that was not clear.
    private var byHand: (turn: LiveTurn, against: LiveTurn?)?
    /// Whether this camera says left for right. Its photos show it.
    public private(set) var isReversed = false
    private var disputes = 0
    /// Whether the camera has measured how it is held.
    private var measures = false
    /// Whether its photos have said that it was turned. Many cameras can be told not to note that.
    private var notesTurns = false

    public init() {}

    /// How the live view is to be shown.
    public var turn: LiveTurn { isOn ? byHand?.turn ?? held ?? chosen : chosen }

    /// Whether the picture is as the camera says, and would turn with it.
    public var isFollowing: Bool { isOn && byHand == nil }

    /// Goes back to what the camera says.
    public mutating func follow() { (isOn, byHand) = (true, nil) }

    /// The camera has measured how it is held.
    /// - Parameter roll: counterclockwise for someone behind the camera, in degrees.
    /// - Parameter pitch: away from the horizon.
    /// - Parameter time: in seconds, on any clock that does not go back.
    public mutating func measured(roll: Double, pitch: Double, at time: TimeInterval) {
        measures = true
        isSteep = abs(pitch) > (isSteep ? Self.level : Self.steep)
        guard !isSteep else { return next = nil }
        let angle = isReversed ? -roll : roll
        let new = held.flatMap { Self.distance(angle, $0) < Self.reach ? $0 : nil } ?? Self.upright(angle)
        if next?.turn != new { next = (new, time) }
        // The first word counts at once.
        if held == nil || time - (next?.since ?? time) >= Self.patience { settle(new) }
    }

    /// A photo has arrived that says how the camera was held. For cameras that do not measure it, that is all there is.
    /// - Parameter orientation: as in its Exif data, from 1 to 8.
    public mutating func photo(orientation: Int) {
        guard let new = [1: LiveTurn.none, 6: .right, 3: .half, 8: .left][orientation] else { return }
        notesTurns = notesTurns || new != .none
        if !measures {
            // A camera that never notes its turns says 1 however it is held.
            if notesTurns { settle(new) }
        } else if let held, held.isSideways, new.isSideways {
            // One can be from before the camera was turned over, but not one after the other.
            disputes = new == held ? 0 : disputes + 1
            guard disputes == 2 else { return }
            isReversed.toggle()
            disputes = 0
            settle(new)
        }
    }

    /// Someone has turned the picture.
    /// - Returns: whether to keep that for the next time. Otherwise it is only for as long as the camera is held like this.
    public mutating func turnByHand(to new: LiveTurn) -> Bool {
        let isClear = held != nil && !isSteep
        if isOn, held != nil { byHand = new == held && isClear ? nil : (new, isClear ? held : nil) }
        if !isOn || !isClear { chosen = new }
        return !isOn || !isClear
    }

    /// Another camera takes over.
    public mutating func forget() {
        let (isOn, chosen) = (isOn, chosen)
        self = AutoTurn()
        (self.isOn, self.chosen) = (isOn, chosen)
    }

    private mutating func settle(_ new: LiveTurn) {
        held = new
        if let byHand, byHand.against != new { self.byHand = nil }
    }

    /// The nearest quarter turn that makes the picture upright.
    private static func upright(_ roll: Double) -> LiveTurn { LiveTurn.none.turned(by: Int((-roll / 90).rounded()) * 90) }

    /// How far a camera is from being held upright with this turn, in degrees.
    private static func distance(_ roll: Double, _ turn: LiveTurn) -> Double {
        abs((roll + Double(turn.rawValue)).remainder(dividingBy: 360))
    }
}

import Foundation
import LiveTools
import Testing

/// How a photographer holds the camera. Roll counts counterclockwise, as seen from behind.
private let level = (roll: 0.0, pitch: 0.0), gripUp = (roll: -90.0, pitch: 0.0), gripDown = (roll: 90.0, pitch: 0.0)

private struct Hands {
    var auto = AutoTurn()
    var time = 100.0

    /// At 28 pictures a second.
    mutating func hold(_ place: (roll: Double, pitch: Double), for seconds: Double = 1) {
        for _ in 0..<Int(seconds * 28) {
            time += 1 / 28
            auto.measured(roll: place.roll, pitch: place.pitch, at: time)
        }
    }
}

@Suite struct AutoTurnTests {
    @Test func picturesAreUpright() {
        for (roll, turn) in [(0.0, LiveTurn.none), (-90, .right), (90, .left), (180, .half), (-180, .half), (-80, .right), (100, .left), (170, .half)] {
            var hands = Hands()
            hands.hold((roll, 5), for: 0.05)
            #expect(hands.auto.turn == turn, "\(roll)")
        }
        // From the grip on top, the top of the scene is at the left edge of what the camera sends.
        #expect(LiveTurn.right.shown(CGPoint(x: 0, y: 0.5)) == CGPoint(x: 0.5, y: 0))
    }

    @Test func turnsOnceTheCameraIsHeldStill() {
        var hands = Hands()
        hands.hold(level)
        hands.hold(gripUp, for: 0.3)
        #expect(hands.auto.turn == .none)
        hands.hold(gripUp, for: 0.2)
        #expect(hands.auto.turn == .right)
        // Past level and on to the other side, without a stop on the way.
        hands.hold(level, for: 0.2)
        hands.hold(gripDown, for: 0.2)
        #expect(hands.auto.turn == .right)
        hands.hold(gripDown)
        #expect(hands.auto.turn == .left)
    }

    @Test func anAngleDoesNotFlicker() {
        var hands = Hands()
        hands.hold(level)
        for roll in stride(from: 0.0, through: -55, by: -1) { hands.hold((roll, 0), for: 0.1) }
        #expect(hands.auto.turn == .none)
        hands.hold((-60, 0))
        #expect(hands.auto.turn == .right)
        for _ in 0..<5 {
            hands.hold((-40, 0))
            hands.hold((-52, 0))
            #expect(hands.auto.turn == .right)
        }
        hands.hold((-30, 0))
        #expect(hands.auto.turn == .none)
    }

    @Test func aCameraOverATableKeepsItsPicture() {
        var hands = Hands()
        hands.hold(gripUp)
        // Straight down, what counts as up is chance.
        for roll in [0.0, 90, -170, 20, 179] {
            hands.hold((roll, -88), for: 0.5)
            hands.hold((roll, -55), for: 0.5)
        }
        #expect(hands.auto.turn == .right && hands.auto.isSteep)
        hands.hold((0, -45))
        #expect(hands.auto.turn == .none && !hands.auto.isSteep)
        // On a stand from the start, it stays as it was turned the last time.
        var stand = Hands()
        stand.auto.chosen = .half
        stand.hold((33, -89))
        #expect(stand.auto.turn == .half)
        let isKept = stand.auto.turnByHand(to: .left)
        #expect(isKept && stand.auto.chosen == .left)
        stand.hold((-120, -89))
        #expect(stand.auto.turn == .left)
    }

    @Test func byHandWinsUntilTheCameraIsTurned() {
        var hands = Hands()
        hands.hold(gripUp)
        let isKept = hands.auto.turnByHand(to: .none)
        #expect(!isKept)
        hands.hold(gripUp, for: 5)
        #expect(hands.auto.turn == .none && !hands.auto.isFollowing)
        hands.hold(level)
        #expect(hands.auto.turn == .none && hands.auto.isFollowing)
        hands.hold(gripUp)
        #expect(hands.auto.turn == .right)
        // Turned back by hand, it follows again.
        _ = hands.auto.turnByHand(to: .half)
        _ = hands.auto.turnByHand(to: .right)
        #expect(hands.auto.isFollowing)
        // What was done over the table ends when the camera is taken off it, even if it is held as before.
        hands.hold((10, -85))
        let isKeptOverTable = hands.auto.turnByHand(to: .left)
        #expect(isKeptOverTable && hands.auto.turn == .left)
        hands.hold(gripUp)
        #expect(hands.auto.turn == .right)
        _ = hands.auto.turnByHand(to: .none)
        hands.auto.follow()
        #expect(hands.auto.turn == .right)
    }

    @Test func offMeansOff() {
        var hands = Hands()
        hands.auto.isOn = false
        hands.hold(gripUp)
        #expect(hands.auto.turn == .none)
        let isKept = hands.auto.turnByHand(to: .half)
        #expect(isKept)
        hands.hold(level)
        #expect(hands.auto.turn == .half)
        hands.auto.isOn = true
        #expect(hands.auto.turn == .none)
    }

    @Test func photosTellWhatACameraDoesNotMeasure() {
        var auto = AutoTurn()
        auto.chosen = .right
        // Told not to note its turns, a camera always says this.
        auto.photo(orientation: 1)
        #expect(auto.turn == .right)
        auto.photo(orientation: 8)
        #expect(auto.turn == .left)
        auto.photo(orientation: 1)
        #expect(auto.turn == .none)
        let isKept = auto.turnByHand(to: .right)
        #expect(!isKept && auto.turn == .right)
        auto.photo(orientation: 1)
        #expect(auto.turn == .right)
        auto.photo(orientation: 6)
        auto.photo(orientation: 1)
        #expect(auto.turn == .none)
        auto.photo(orientation: 0)
        auto.forget()
        #expect(auto.turn == .right && auto.held == nil)
    }

    @Test func photosCorrectACameraThatCountsTheOtherWay() {
        var hands = Hands()
        hands.hold(gripUp)
        // A photo from before the camera was turned over is no reason yet.
        hands.auto.photo(orientation: 8)
        hands.auto.photo(orientation: 6)
        hands.auto.photo(orientation: 8)
        hands.auto.photo(orientation: 1)
        #expect(hands.auto.turn == .right && !hands.auto.isReversed)
        hands.auto.photo(orientation: 8)
        #expect(hands.auto.turn == .left && hands.auto.isReversed)
        hands.hold(gripUp)
        #expect(hands.auto.turn == .left)
        hands.hold(level)
        hands.hold(gripDown)
        #expect(hands.auto.turn == .right)
    }
}

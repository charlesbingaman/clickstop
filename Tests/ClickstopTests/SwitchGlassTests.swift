import AppKit
import SwiftUI
import Testing
@testable import Clickstop

/// The way of the glass is worked out before the app gets busy, so nothing can correct it later.
@MainActor @Suite struct SwitchGlassTests {
    private let there = Glide(start: 10, from: 31, to: 96)

    private func times(_ glide: Glide) -> [Double] { stride(from: glide.start, through: glide.start + glide.length, by: 1.0 / 120).map { $0 } }

    @Test func getsThereWithoutAStopOrAStepBack() {
        let places = times(there).map(there.place(at:))
        #expect(places.first == 31 && abs(there.place(at: 10 + there.length) - 96) < 0.1)
        #expect(zip(places, places.dropFirst()).allSatisfy { $0 < $1 } && places.allSatisfy { $0 <= 96 })
        // Half of the way is done before anyone could see it wait.
        #expect(there.place(at: 10.08) > 63.5)
    }

    @Test func staysWhereItIsBeforeItStarts() {
        #expect(there.place(at: 9) == 31 && there.speed(at: 9) == 0 && there.lift(at: 9) < 0.001)
    }

    @Test func turnsRoundFromWhereItIs() {
        let back = there.turned(to: 31, at: 10.06, sinks: Glide.stay)
        #expect(abs(back.place(at: 10.06) - there.place(at: 10.06)) < 0.001)
        #expect(abs(back.speed(at: 10.06) - there.speed(at: 10.06)) < 0.001)
        #expect(abs(back.lift(at: 10.06) - there.lift(at: 10.06)) < 0.001)
        // It has a speed, so it goes on a little before it turns, but never as far as the other word.
        let places = times(back).map(back.place(at:))
        #expect((places.max() ?? 0) > back.from && (places.max() ?? 0) < 96)
        #expect(abs(back.place(at: back.start + back.length) - 31) < 0.1)
    }

    @Test func speedIsHowFastThePlaceChanges() {
        let glide = Glide(start: 0, from: 50, speed: 400, to: 20)
        for time in [0.01, 0.05, 0.2] {
            let measured = (glide.place(at: time + 0.0001) - glide.place(at: time - 0.0001)) / 0.0002
            #expect(abs(measured - glide.speed(at: time)) < 0.5)
        }
    }

    @Test func liftsOffAndSettles() {
        #expect(there.lift(at: 10.1) == 1 && there.lift(at: 10 + there.length) == 0)
        let held = Glide(start: 0, from: 0, to: 10, sinks: nil)
        #expect(held.lift(at: 5) == 1)
        // Let go, it sinks from where it is.
        let free = held.turned(to: 10, at: 5, sinks: 0.02)
        #expect(free.lift(at: 5) == 1 && free.lift(at: 5 + free.length) == 0)
    }

    @Test func liftsOffAsFastInAHand() {
        for part in [0, 0.2, 0.5, 0.9, 1] { #expect(abs(Glide.part(of: Glide.ease(part)) - part) < 0.001) }
        var pulled = Glide(start: 0, from: 0, to: 0, sinks: nil)
        for step in 1...12 { pulled = pulled.turned(to: CGFloat(step), at: Double(step) / 120, sinks: nil, pull: 70) }
        #expect(pulled.lift(at: 0.1) > 0.999)
    }

    @Test func restsWhereTheSystemDrawsIt() {
        // As read from the system's own layers in both switches of the toolbar.
        let place = Segments.rests(of: [56, 63], in: CGSize(width: 131, height: 36))
        #expect(place.map(\.minX) == [3.5, 64.5] && place.map(\.maxX) == [59.5, 127.5])
        let modes = Segments.rests(of: [28, 31, 31, 25, 31], in: CGSize(width: 170, height: 36))
        #expect(modes.map(\.minX) == [0.5, 33.5, 69.5, 105.5, 138.5] && modes.last?.maxX == 169.5)
        #expect(Segments.nearest(to: -20, in: place) == 0 && Segments.nearest(to: 66, in: place) == 1)
    }

    @Test func isAsWideAsTheWordBelow() {
        guard #available(macOS 26, *) else { return }
        let rests = Segments.rests(of: [56, 63], in: CGSize(width: 131, height: 36))
        #expect(SwitchGlass.width(at: 0, over: rests) == 56 && SwitchGlass.width(at: 200, over: rests) == 63)
        #expect(abs(SwitchGlass.width(at: (rests[0].midX + rests[1].midX) / 2, over: rests) - 59.5) < 0.001)
        let box = CGRect(x: 10, y: 4, width: 40, height: 20), goal = CGRect(x: 70, y: 0, width: 60, height: 28), pin = CGPoint(x: 3, y: 5)
        let shape = CATransform3DGetAffineTransform(SwitchGlass.shape(box, as: goal, around: pin))
        let moved = box.offsetBy(dx: -pin.x, dy: -pin.y).applying(shape).offsetBy(dx: pin.x, dy: pin.y)
        #expect(abs(moved.minX - 70) < 0.001 && abs(moved.minY) < 0.001 && abs(moved.width - 60) < 0.001 && abs(moved.height - 28) < 0.001)
    }

    /// On black, the glass of macOS 26 is as dark as the switch, so the lens could not be seen on its way.
    @Test func isNeverLessBrightInTheDarkThanAtRest() throws {
        guard #available(macOS 26, *) else { return }
        for name in [NSAppearance.Name.darkAqua, .aqua] {
            let control = NSSegmentedControl(labels: ["Shoot", "Library"], trackingMode: .selectOne, target: nil, action: nil)
            control.appearance = NSAppearance(named: name)
            control.wantsLayer = true
            control.selectedSegment = 0
            let rests = Segments.rests(of: [56, 63], in: CGSize(width: 131, height: 36))
            let glass = SwitchGlass(for: control, rests: rests, lift: 13) { _ in
                NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
            }
            glass.slide(to: 1, atOnce: false)
            func steps(_ view: NSView) throws -> [CGFloat] {
                let animation = try #require(view.layer?.animation(forKey: "glass opacity") as? CAKeyframeAnimation)
                return try #require(animation.values as? [CGFloat])
            }
            // From the lowest: the words, the lens, the glass at rest, the words in the lens.
            let (words, lens, pill, near) = (try steps(glass.layers[0]), try steps(glass.layers[1]), try steps(glass.layers[2]), try steps(glass.layers[3]))
            let system = try steps(control)
            let isOver = system.map { $0 == 1 }
            #expect(zip(pill, isOver).allSatisfy { $1 ? $0 == 0 : $0 >= (name == .darkAqua ? 1 : 0.5) })
            #expect((lens.first ?? 1) < 0.001 && (lens.last ?? 1) < 0.001 && (lens.max() ?? 0) > 0.5)
            // The words are never there twice, or they would look bold, and never missing.
            #expect(words == near && zip(words, system).allSatisfy { $0 + $1 == 1 && ($0 == 0 || $0 == 1) })
            #expect(system.first == 0 && system.last == 1)
            glass.rest(at: 1)
        }
    }

    /// In full screen the toolbar is in a window that says it has none. There every toolbar kept its own copy of the switch.
    @Test func takesTheSwitchAlsoWhereTheTitleBarIs() {
        let kept = Segments("Place", ["Shoot", "Library"], room: 20, lift: 13)
        let main = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        let bar = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 50), styleMask: [], backing: .buffered, defer: true)
        let other = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 50), styleMask: [], backing: .buffered, defer: true)
        for window in [main, bar, other] { window.isReleasedWhenClosed = false }
        main.toolbar = NSToolbar(identifier: "test")
        #expect(main.holdsToolbar && !bar.holdsToolbar && !other.holdsToolbar)

        // As in the picture that Customize Toolbar shows.
        let copy = SegmentSeat(for: kept)
        copy.show(.constant(0), tip: "")
        other.contentView?.addSubview(copy)
        #expect(kept.superview == nil)

        let seat = SegmentSeat(for: kept)
        seat.show(.constant(1), tip: "")
        bar.contentView?.addSubview(seat)
        #expect(kept.superview == nil)
        // The title bar moves over while the seat is there already.
        main.standardWindowButton(.closeButton).map { bar.contentView?.addSubview($0) }
        #expect(bar.holdsToolbar && !other.holdsToolbar)
        seat.needsLayout = true
        seat.layoutSubtreeIfNeeded()
        #expect(kept.superview === seat)

        let next = SegmentSeat(for: kept)
        next.show(.constant(1), tip: "")
        bar.contentView?.addSubview(next)
        #expect(kept.superview === next)
        for window in [main, bar, other] { window.close() }
    }

    /// As when the camera refuses a mode.
    @Test func goesBackFromWhatIsNotTaken() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 100), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let modes = Segments("Shooting Mode", ["M", "Av", "Tv"], room: 16, lift: 7)
        window.contentView?.addSubview(modes)
        var asked: [Int] = []
        modes.show(Binding(get: { 0 }, set: { asked.append($0) }), tip: "")
        let control = modes.subviews.compactMap { $0 as? NSSegmentedControl }.last
        control?.selectedSegment = 2
        control?.sendAction(control?.action, to: control?.target)
        #expect(asked == [2] && control?.selectedSegment == 0)

        // Chosen by a key or on the camera.
        modes.show(.constant(1), tip: "")
        #expect(control?.selectedSegment == 1)
        // What the switch has no word for.
        modes.show(.constant(-1), tip: "")
        #expect(control?.selectedSegment == -1)
        window.close()
    }

    /// A new one for each toolbar took time while the glass moved.
    @Test func usesACopyAgain() {
        let kept = Segments("Place", ["Shoot", "Library"], room: 20, lift: 13)
        let copy = kept.copied()
        #expect(copy !== kept && copy.size == kept.size)
        kept.takeBack(copy)
        kept.takeBack(kept)
        #expect(kept.copied() === copy && kept.copied() !== copy)
    }
}

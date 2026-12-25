import AppKit
import Cameras
import CameraSimulator
import Combine
import SwiftUI
import Testing
@testable import Clickstop

/// The switches of the toolbar.
@MainActor @Suite struct SegmentsTests {
    /// The glass lies four points inside the bar all round, also on the first and the last word.
    @Test func hasRoomForTheGlassAtBothEnds() {
        let modes = Segments.widths(for: [11.6, 14.2, 14.1, 8.3, 14.6], room: 16)
        #expect(modes == [28, 31, 31, 28, 31])
        #expect(Segments.size(for: modes) == CGSize(width: 149 + 4 * 5 + 8, height: 36))
        #expect(Segments.size(for: [56, 63]) == CGSize(width: 132, height: 36))
    }

    /// In full screen the toolbar is in a window that says it has none. There every toolbar kept its own copy of the switch.
    @Test func takesTheSwitchAlsoWhereTheTitleBarIs() {
        let kept = Segments("Place", ["Shoot", "Library"], room: 20)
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
        let modes = Segments("Shooting Mode", ["M", "Av", "Tv"], room: 16)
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
        let kept = Segments("Place", ["Shoot", "Library"], room: 20)
        let copy = kept.copied()
        #expect(copy !== kept && copy.size == kept.size)
        kept.takeBack(copy)
        kept.takeBack(kept)
        #expect(kept.copied() === copy && kept.copied() !== copy)
    }

    /// A key, the menu or a shortcut chooses a word without a click, and the switch must not wait for a new layout of the toolbar.
    @Test func followsWhatWasChosenElsewhere() {
        let kept = Segments("Place", ["Shoot", "Library"], room: 20), place = CurrentValueSubject<Int, Never>(0), owner = NSObject()
        kept.show(.constant(0), tip: "")
        kept.follow(owner, place)
        let control = kept.subviews.compactMap { $0 as? NSSegmentedControl }.last
        #expect(control?.selectedSegment == 0)
        place.send(1)
        #expect(control?.selectedSegment == 1)
        // The words stay as they are when a toolbar gives the switch its glass.
        kept.takeGlass()
        #expect(control?.label(forSegment: 0) == "Shoot" && control?.selectedSegment == 1)
    }

    /// Where no glass slides, nothing may wait for it.
    @Test func doesNotWaitWhereNothingSlides() {
        let kept = Segments("Place", ["Shoot", "Library"], room: 20)
        var ran = 0
        kept.afterSlide(holdsBar: true) { ran += 1 }
        #expect(ran == 1)
    }

    /// The screen waits while the glass slides to another mode. The camera does not, and neither does any other dial.
    @Test func theScreenWaitsForTheGlassButNotTheCamera() async throws {
        let model = ShootingModel()
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        for _ in 0..<500 where !(model.hasFrame && !model.camera.choices.isEmpty) { try await Task.sleep(for: .milliseconds(20)) }
        let other = try #require(model.camera.choices[.mode]?.first { $0 != model.value(of: .mode) })
        var told: [SettingValue] = []
        model.onMode = { mode, model in
            told.append(mode)
            model.holdsNews = true
        }
        model.set(.mode, to: other)
        #expect(told == [other] && model.holdsNews && model.value(of: .mode) == other)
        for _ in 0..<500 where model.camera.values[.mode] != other { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.camera.values[.mode] == other && model.holdsNews, "The camera has it although the screen still waits")

        var news = 0
        let link = model.objectWillChange.sink { news += 1 }
        model.holdsNews = false
        #expect(news == 1, "What was held back comes at once")
        model.holdsNews = true
        // Which dials there are depends on the mode.
        let (dial, values) = try #require(model.camera.choices.first { $0.key != .mode && $0.value.count > 1 })
        model.set(dial, to: try #require(values.first { $0 != model.value(of: dial) }))
        #expect(!model.holdsNews && news >= 2)
        link.cancel()
    }

    /// The place that is not shown is kept as it is, but must not be seen or take part.
    @Test func keepsAPlaceOutOfSight() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        var built = 0
        func place(_ isShown: Bool) -> some View {
            KeptPlace(isShown: isShown) {
                let _ = built += 1
                Color.red
            }
        }
        let host = NSHostingView(rootView: AnyView(place(true)))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func holder(in view: NSView) -> NSView? { view is PlaceHolder ? view : view.subviews.lazy.compactMap(holder).first }
        let first = holder(in: host)
        #expect(first?.isHidden == false)
        host.rootView = AnyView(place(false))
        host.layoutSubtreeIfNeeded()
        #expect(holder(in: host) === first && first?.isHidden == true)
        host.rootView = AnyView(place(true))
        host.layoutSubtreeIfNeeded()
        #expect(holder(in: host) === first && first?.isHidden == false && built == 1)
        window.close()
    }
}

import Foundation
import Library
import Testing
@testable import Assist

/// A made-up set: a table with a few things on it, lit from both sides.
struct Scene {
    var width = 384, height = 256
    var shiftX = 0.0, shiftY = 0.0, turn = 0.0, scale = 1.0
    /// Of the light from the left and from the right.
    var left = 1.0, right = 1.0
    var red = 1.0, green = 1.0, blue = 1.0
    var cup: (x: Double, y: Double)? = (0.7, 0.55)
    var extra: (x: Double, y: Double)?
    var noise = 0.004
    var seed: UInt64 = 1
    var backdrop = (0.42, 0.38, 0.33)
    var hasTable = true
    /// Another product in the same place.
    var subject = 0
    /// Another set altogether.
    var pattern = 0.0

    func plate() -> Plate {
        var random = seed &* 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            random ^= random << 13; random ^= random >> 7; random ^= random << 17
            return Double(random % 10_000) / 10_000 - 0.5
        }
        var (r, g, b) = ([Float](), [Float](), [Float]())
        let angle = turn * .pi / 180
        for py in 0..<height {
            for px in 0..<width {
                // From the photo back to the set.
                let (dx, dy) = ((Double(px) - Double(width - 1) / 2) / Double(width) - shiftX, (Double(py) - Double(height - 1) / 2) / Double(width) - shiftY)
                let x = 0.5 + (cos(angle) * dx + sin(angle) * dy) / scale, y = 0.333 + (-sin(angle) * dx + cos(angle) * dy) / scale
                var color = backdrop
                if hasTable, y > 0.42 + 0.08 * sin(pattern) { color = (0.24 + 0.03 * sin(x * (90 + 17 * pattern) + y * 40 * pattern), 0.16 + 0.02 * sin(x * (90 + 17 * pattern) + y * 40 * pattern), 0.11) }
                func disc(_ cx: Double, _ cy: Double, _ size: Double, _ c: (Double, Double, Double)) {
                    let distance = hypot(x - cx, y - cy)
                    if distance < size { color = distance > size * 0.8 ? (c.0 * 0.5, c.1 * 0.5, c.2 * 0.5) : c }
                }
                if subject == 1 {
                    disc(0.42, 0.34, 0.17, (0.1 + 0.3 * abs(sin(x * 60)), 0.2, 0.45))
                } else if pattern == 0 {
                    disc(0.3, 0.35, 0.11, (0.6, 0.12, 0.1))
                    disc(0.3, 0.33, 0.04, (0.7, 0.65, 0.5))
                    disc(0.52, 0.45, 0.07, (0.15, 0.35, 0.16))
                } else {
                    disc(0.6 + 0.1 * sin(pattern), 0.2, 0.15, (0.1, 0.1, 0.5))
                    disc(0.2, 0.25 + 0.1 * cos(pattern), 0.09, (0.6, 0.6, 0.1))
                }
                if let cup { disc(cup.x, cup.y * 0.667, 0.06, (0.65, 0.65, 0.68)) }
                if let extra { disc(extra.x, extra.y * 0.667, 0.04, (0.05, 0.05, 0.05)) }
                let light = left * (1 - x) + right * x
                r.append(Float(min(max(color.0 * light * red + noise * next(), 0), 1)))
                g.append(Float(min(max(color.1 * light * green + noise * next(), 0), 1)))
                b.append(Float(min(max(color.2 * light * blue + noise * next(), 0), 1)))
            }
        }
        return Plate(width: width, height: height, red: r, green: g, blue: b)
    }
}

@Suite struct SetCheckTests {
    private let hero = Scene().plate()

    private func check(_ change: (inout Scene) -> Void, expected: Double = 0, moving: [PhotoFacts.Area] = [], care: SetCheck.Care = .normal) -> SetCheck {
        var scene = Scene(seed: 7)
        change(&scene)
        return SetCheck.compare(scene.plate(), to: hero, moving: moving, expected: expected, care: care)
    }

    @Test func saysNothingWhileNothingChanges() {
        let same = check { _ in }
        #expect(same.isSameSet && same.findings.isEmpty, "\(same)")
        #expect(check({ _ in }, care: .strict).findings.isEmpty)
    }

    @Test(arguments: [(0.02, 0.0, 0.0, 1.0), (-0.03, 0.015, 0.0, 1.0), (0.006, -0.004, 0.4, 1.0), (0, 0, -1.5, 1.0), (0.01, 0, 0.3, 1.02)])
    func findsAMovedCamera(_ move: (Double, Double, Double, Double)) {
        let found = check { ($0.shiftX, $0.shiftY, $0.turn, $0.scale) = move }
        #expect(abs(found.move.x - move.0) < 0.0008 && abs(found.move.y - move.1) < 0.0008, "\(found.move)")
        #expect(abs(found.move.turn - move.2) < 0.08 && abs(found.move.scale - move.3) < 0.0015, "\(found.move)")
        #expect(found.findings.map(\.change) == [.camera], "\(found.findings)")
    }

    @Test func namesTheWayTheCameraWent() {
        #expect(check { $0.shiftX = 0.02 }.findings.first?.words == "Camera moved 2% of the frame to the left")
        #expect(check { $0.shiftY = 0.02 }.findings.first?.words == "Camera moved 2% of the frame up")
        #expect(check { $0.turn = -1.5 }.findings.first?.words == "Camera moved 1.5° clockwise")
    }

    @Test func findsLessLight() {
        let dark = check { ($0.left, $0.right) = (0.4, 0.4) }
        #expect(abs(dark.stops + 1.32) < 0.08, "\(dark)")
        #expect(dark.findings.first?.words == "1⅓ stops darker. A light may not have fired", "\(dark.findings)")
        #expect(check { ($0.left, $0.right) = (0.75, 0.75) }.findings.first?.words == "⅓ stop darker")
        // The photographer has closed the aperture, and the photo follows.
        #expect(check({ ($0.left, $0.right) = (0.5, 0.5) }, expected: -1).findings.isEmpty)
    }

    @Test func findsOneLightThatDidNotFire() {
        let found = check { $0.right = 0.15 }
        #expect(found.findings.contains { $0.change == .light && $0.words.contains("right") && $0.words.contains("darker. A light may not have fired") }, "\(found.findings)")
    }

    @Test func findsAnotherColor() {
        #expect(check { ($0.red, $0.blue) = (1.1, 0.9) }.findings.map(\.words) == ["Colors are warmer"])
        #expect(check { ($0.red, $0.blue) = (0.92, 1.12) }.findings.map(\.words) == ["Colors are cooler"])
        #expect(check { $0.green = 1.1 }.findings.map(\.words) == ["Colors are greener"])
        #expect(check { $0.red = 1.03 }.findings.isEmpty)
    }

    @Test func findsWhatWasMovedOrAdded() throws {
        let moved = check { $0.cup = (0.76, 0.55) }
        let finding = try #require(moved.findings.first, "\(moved)")
        #expect(moved.findings.count == 1 && finding.change == .things && finding.words == "Something changed on the right", "\(moved.findings)")
        #expect(finding.areas.count == 1 && finding.areas[0].touches(PhotoFacts.Area(x: 0.7, y: 0.5, width: 0.1, height: 0.1)))
        let added = check { $0.extra = (0.15, 0.85) }
        #expect(added.findings.map(\.words) == ["Something changed at the bottom left"], "\(added.findings)")
        #expect(!check { $0.cup = nil }.findings.isEmpty)
    }

    @Test func leavesPeopleAlone() {
        let area = PhotoFacts.Area(x: 0.55, y: 0.35, width: 0.35, height: 0.45)
        #expect(check({ $0.cup = (0.78, 0.6) }, moving: [area]).findings.isEmpty)
    }

    @Test func findsSeveralChangesAtOnce() {
        let found = check { $0.shiftX = 0.015; $0.cup = (0.78, 0.55); ($0.left, $0.right) = (0.6, 0.6) }
        #expect(Set(found.findings.map(\.change)) == [.camera, .light, .things], "\(found.findings)")
    }

    @Test func staysQuietAboutAnotherSet() {
        let other = check { $0.pattern = 2; $0.cup = (0.4, 0.2) }
        #expect(!other.isSameSubject && other.findings.isEmpty, "\(other)")
    }

    @Test func watchesTheLightWhenTheProductIsAnother() {
        let other = check { $0.subject = 1; ($0.left, $0.right) = (0.6, 0.6) }
        #expect(other.isSameSet && !other.isSameSubject, "\(other)")
        #expect(other.findings.map(\.change) == [.light], "\(other.findings)")
    }

    @Test func watchesTheLightOnAPlainBackdrop() {
        var one = Scene(cup: nil, backdrop: (0.7, 0.7, 0.7), hasTable: false), two = one
        two.subject = 1
        (two.left, two.right) = (0.45, 0.45)
        let dark = SetCheck.compare(two.plate(), to: one.plate())
        #expect(dark.isSameSet && !dark.isSameSubject && dark.findings.map(\.change) == [.light], "\(dark)")
        one.backdrop = (0.1, 0.2, 0.7)
        (two.left, two.right) = (1, 1)
        #expect(!SetCheck.compare(two.plate(), to: one.plate()).isSameSet)
    }

    @Test func countsStopsInThirds() {
        #expect([0.3, 0.7, 1, 1.35, 2.7].map(SetCheck.stops) == ["⅓ stop", "⅔ stop", "1 stop", "1⅓ stops", "2⅔ stops"])
    }
}

@Suite struct SetWatchTests {
    private func check(_ findings: [(SetCheck.Change, Double)], move: CameraMove = CameraMove()) -> SetCheck {
        var check = SetCheck()
        check.findings = findings.map { SetCheck.Finding(change: $0.0, words: $0.0.rawValue, weight: $0.1) }
        check.move = move
        return check
    }

    @Test func reportsAChangeOnce() {
        var watch = SetWatch()
        #expect(watch.add(check([])).all.isEmpty)
        #expect(watch.add(check([(.light, 1.5)])).new.map(\.change) == [.light])
        let next = watch.add(check([(.light, 1.6), (.things, 2)]))
        #expect(next.new.map(\.change) == [.things] && next.still.map(\.change) == [.light])
        // Much worse than before is news.
        #expect(watch.add(check([(.light, 6), (.things, 2)])).new.map(\.change) == [.light])
        #expect(watch.add(check([])).fixed == [.light, .things])
        #expect(watch.add(check([])) == SetWatch.News())
    }

    @Test func noticesACameraInTheHand() {
        var watch = SetWatch()
        for step in 1...6 {
            let news = watch.add(check([(.camera, 3)], move: CameraMove(x: step % 2 == 0 ? 0.02 : -0.02, y: 0.01 * Double(step))))
            #expect(news.all.isEmpty == (step >= 4), "\(step)")
        }
        #expect(watch.isHandheld)
        // Back on the stand, and bumped once.
        for _ in 0..<3 { _ = watch.add(check([])) }
        #expect(!watch.isHandheld && watch.add(check([(.camera, 3)], move: CameraMove(x: 0.02))).new.count == 1)
    }
}

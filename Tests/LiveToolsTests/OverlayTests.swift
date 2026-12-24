import Foundation
import Testing
@testable import LiveTools

struct OverlayTests {
    private let size = CGSize(width: 900, height: 600)

    private func strokes(_ kind: Overlay.Kind, _ change: (inout Overlay) -> Void = { _ in }) -> [[CGPoint]] {
        var overlay = Overlay(kind)
        change(&overlay)
        return overlay.strokes(in: size)
    }

    @Test(arguments: Overlay.Kind.allCases)
    func staysInThePicture(_ kind: Overlay.Kind) {
        let all = strokes(kind) { $0.lines = [.vertical(at: 0.3)] }
        #expect(!all.isEmpty)
        for point in all.joined() { #expect(point.x >= -0.01 && point.x <= 900.01 && point.y >= -0.01 && point.y <= 600.01) }
        #expect(Overlay(kind).strokes(in: .zero).isEmpty)
    }

    @Test func gridsCountTheirLines() {
        #expect(strokes(.thirds).count == 4 && strokes(.center).count == 2)
        #expect(strokes(.grid) { $0.columns = 8; $0.rows = 3 }.count == 9)
        #expect(strokes(.grid) { $0.columns = 1; $0.rows = 1 }.isEmpty)
    }

    @Test func spiralIsOneSmoothLine() {
        let points = strokes(.spiral)[0]
        #expect(abs(points[0].y - 600) < 0.01 && points[0].x == 0)
        for (a, b) in zip(points, points.dropFirst()) { #expect(hypot(a.x - b.x, a.y - b.y) < 70) }
        // It ends near the point where the golden spiral closes in.
        #expect(abs(points.last!.x / 900 - 0.7236) < 0.02 && abs(points.last!.y / 600 - 0.7236) < 0.03)
        let turned = strokes(.spiral) { $0.flipsAcross = true; $0.flipsDown = true }[0]
        #expect(turned[0] == CGPoint(x: 900, y: 0))
    }

    @Test func trianglesMeetAtRightAngles() {
        let all = strokes(.triangles)
        for line in all.dropFirst() {
            let a = CGPoint(x: all[0][1].x - all[0][0].x, y: all[0][1].y - all[0][0].y)
            let b = CGPoint(x: line[1].x - line[0].x, y: line[1].y - line[0].y)
            #expect(abs(a.x * b.x + a.y * b.y) < 0.01)
        }
    }

    @Test func framesFit() {
        #expect(FrameRatio(4, 5).frame(in: size) == CGRect(x: 210, y: 0, width: 480, height: 600))
        #expect(FrameRatio(3, 1).frame(in: size) == CGRect(x: 0, y: 150, width: 900, height: 300))
        #expect(FrameRatio(0, 1).frame(in: size).size == size && FrameRatio(1.91, 1).name == "1.91:1")
    }

    @Test func savedByAnOlderVersion() throws {
        let overlay = try JSONDecoder().decode(Overlay.self, from: Data(#"{"kind":"Grid","columns":900}"#.utf8))
        #expect(overlay.columns == 40 && overlay.rows == 4 && overlay.isOn)
        let tools = try JSONDecoder().decode(ImageTools.self, from: Data(#"{"falseColor":true,"highlights":false,"peaking":false,"mono":false}"#.utf8))
        #expect(tools.falseColor && tools.highlightLimit == 95)
        let set = OverlaySet.standard[2], copy = set.copy(named: "Mine")
        #expect(copy.id != set.id && copy.overlays[0].id != set.overlays[0].id && copy.overlays[0].ratio == set.overlays[0].ratio)
    }

    @Test func falseColorAndMonoTakeTurns() throws {
        var tools = ImageTools()
        tools.mono.toggle()
        tools.falseColor.toggle()
        #expect(tools.falseColor && !tools.mono)
        tools[keyPath: \.mono].toggle()
        #expect(tools.mono && !tools.falseColor)
        tools.mono.toggle()
        #expect(!tools.mono && !tools.falseColor, "Off stays off")
        let both = try JSONDecoder().decode(ImageTools.self, from: Data(#"{"falseColor":true,"mono":true}"#.utf8))
        #expect(both.falseColor && !both.mono)
    }

    @Test func limitsAndColorsFollowTheChoices() {
        func run(_ grays: [UInt8], _ change: (inout ImageTools) -> Void) -> [UInt8] {
            var tools = ImageTools()
            change(&tools)
            var pixels: [UInt8] = grays.flatMap { [$0, $0, $0, 255] }
            _ = pixels.withUnsafeMutableBufferPointer { LiveImage.apply(tools, to: $0, width: grays.count, height: 1) }
            return stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }
        }
        #expect(run([200, 190]) { $0.highlights = true; $0.highlightLimit = 78 } == [255, 190])
        #expect(run([5, 60]) { $0.shadows = true } == [60, 60])
        #expect(run([0, 60]) { $0.shadows = true; $0.shadowLimit = 0 } == [60, 60])
    }

    @Test func changesTheDesign() {
        var set = OverlaySet.standard[1]
        set.overlays[1].inset = 5
        set.show(.spiral)
        #expect(set.shown == [.spiral] && set.overlays.count == 3, "The others are only switched off")
        set.show(.safeArea)
        #expect(set.shown == [.safeArea] && set.overlays[1].inset == 5, "It comes back as it was")
        set.show(.thirds, adds: true)
        #expect(set.shown == [.safeArea, .thirds])
        set.show(.safeArea, adds: true)
        #expect(set.shown == [.thirds])
        var seen: [Overlay.Kind] = []
        for _ in 0..<Overlay.Kind.allCases.count - 1 { set.showNext(); seen.append(contentsOf: set.shown) }
        #expect(seen.last == .thirds && Set(seen).count == seen.count && !seen.contains(.lines), "All in turn, without lines nobody has placed")
    }
}

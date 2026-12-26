import Foundation
import Testing
@testable import LiveTools

@Suite struct LiveToolsTests {
    /// Runs the tools on a gray picture and returns the colors, row by row.
    private func run(_ grays: [UInt8], width: Int, _ change: (inout ImageTools) -> Void) -> [[UInt8]] {
        var tools = ImageTools()
        change(&tools)
        var pixels: [UInt8] = grays.flatMap { gray -> [UInt8] in [gray, gray, gray, 255] }
        pixels.withUnsafeMutableBufferPointer {
            LiveImage.apply(tools, to: $0, width: width, height: grays.count / width)
        }
        return stride(from: 0, to: pixels.count, by: 4).map { Array(pixels[$0..<($0 + 3)]) }
    }

    @Test func plainPictureIsUntouched() {
        #expect(run([0, 128, 255, 255], width: 2) { _ in } == [[0, 0, 0], [128, 128, 128], [255, 255, 255], [255, 255, 255]])
    }

    /// A red flower can lose its detail long before the picture is bright, so one color is enough.
    @Test func oneBlownColorIsMarked() {
        var pixels: [UInt8] = [255, 20, 20, 0], tools = ImageTools()
        tools.highlights = true
        pixels.withUnsafeMutableBufferPointer { LiveImage.apply(tools, to: $0, width: 1, height: 1) }
        #expect(pixels[..<3] == [255, 64, 51])
        pixels = [0, 0, 60, 0]
        (tools.highlights, tools.shadows) = (false, true)
        pixels.withUnsafeMutableBufferPointer { LiveImage.apply(tools, to: $0, width: 1, height: 1) }
        #expect(pixels[..<3] == [0, 0, 60])
    }

    @Test func zoneIsMarkedOnTheLiveView() {
        var pixels: [UInt8] = [128, 128, 128, 0, 30, 30, 30, 0]
        pixels.withUnsafeMutableBufferPointer { LiveImage.apply(ImageTools(), zone: PhotoTones.levels(of: 5), to: $0, width: 2, height: 1) }
        #expect(pixels == [255, 214, 10, 0, 30, 30, 30, 0])
    }

    @Test func falseColorMarksTheEndsAndTheMiddle() {
        let colors = run([0, 107, 255], width: 3) { $0.falseColor = true }
        #expect(colors == [[122, 63, 196], [63, 174, 90], [224, 58, 52]])
        #expect(FalseColor.table.count == 256)
    }

    @Test func monoUsesBrightness() {
        var pixels: [UInt8] = [255, 0, 0, 0]
        var tools = ImageTools()
        tools.mono = true
        pixels.withUnsafeMutableBufferPointer { LiveImage.apply(tools, to: $0, width: 1, height: 1) }
        #expect(pixels[0] == 53 && pixels[1] == 53 && pixels[2] == 53)
    }

    @Test func highlightsAreStriped() {
        let colors = run([UInt8](repeating: 255, count: 12) + [UInt8](repeating: 200, count: 12), width: 12) {
            $0.highlights = true
        }
        #expect(colors[0..<12].filter { $0 == [255, 64, 51] }.count == 6)
        #expect(colors[12...].allSatisfy { $0 == [200, 200, 200] })
    }

    @Test func peakingFollowsEdgesOnly() {
        let row: [UInt8] = [20, 20, 20, 220, 220, 220]
        let colors = run(row + row + row, width: 6) { $0.peaking = true }
        #expect(colors[6 + 2] == [64, 255, 115] && colors[6 + 3] == [64, 255, 115])
        #expect(colors[6 + 1] == [20, 20, 20])
    }

    @Test(arguments: PanelLayout.allCases)
    func panelsStayInRangeAndReset(_ layout: PanelLayout) {
        for panel in [PanelSizes.Panel.photos, .controls] {
            var sizes = PanelSizes()
            let standard = sizes.size(panel, in: layout), range = PanelSizes.range(panel, in: layout)
            #expect(range.contains(standard))
            sizes.set(panel, to: 9999, in: layout)
            #expect(sizes.size(panel, in: layout) == range.upperBound)
            sizes.set(panel, to: nil, in: layout)
            #expect(sizes.size(panel, in: layout) == standard)
        }
    }

    @Test(arguments: PanelLayout.allCases)
    func panelsFillTheWindow(_ layout: PanelLayout) {
        let area = CGRect(x: 8, y: 8, width: 1496, height: 860), frames = PanelFrames(layout, PanelSizes(), in: area, gap: 8)
        let all = [frames.picture, frames.photos, frames.controls, frames.photosEdge, frames.controlsEdge]
        #expect(all.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height)
        for (index, frame) in all.enumerated() {
            #expect(area.contains(frame) && !frame.isEmpty)
            for other in all[(index + 1)...] { #expect(frame.intersection(other).isEmpty) }
        }
        let sides: [PanelLayout.Side: (CGRect) -> Bool] = [.left: { $0.maxX < frames.picture.minX }, .right: { $0.minX > frames.picture.maxX },
                                                          .bottom: { $0.minY > frames.picture.maxY }]
        #expect(sides[layout.photos]!(frames.photos) && sides[layout.controls]!(frames.controls))
        // With the column beside a photo closed, all else moves up to where it was.
        let closed = PanelFrames(layout, PanelSizes(), hasControls: false, in: area, gap: 8)
        #expect(closed.controls.isEmpty && closed.controlsEdge.isEmpty && !closed.photos.intersects(closed.picture))
        #expect(closed.picture.union(closed.photos) == area)
        // The picture is never squeezed out.
        let narrow = PanelFrames(layout, PanelSizes(), in: CGRect(x: 0, y: 0, width: 700, height: 400), gap: 8)
        #expect(narrow.picture.width >= 240 && narrow.picture.height >= 240)
    }

    @Test(arguments: PanelLayout.allCases)
    func uprightPicturesGetTheMostRoom(_ layout: PanelLayout) {
        let upright = layout.upright
        #expect(upright.photos != .bottom && upright.controls != .bottom && upright.photos != upright.controls && upright.upright == upright)
        // What is at a side already does not jump to the other one.
        #expect(layout.photos == .bottom || layout.photos == upright.photos)
        #expect(layout.controls == .bottom || layout.controls == upright.controls)
        func height(_ layout: PanelLayout) -> Double {
            let room = PanelFrames(layout, PanelSizes(), in: CGRect(x: 0, y: 0, width: 1496, height: 860), gap: 8).picture
            return min(room.height, room.width * 1.5)
        }
        #expect(height(upright) == 860 && height(layout) <= 860)
    }

    @Test func sizesOfAnOlderVersionStay() throws {
        var sizes = try JSONDecoder().decode(PanelSizes.self, from: Data(#"{"photos":200,"controls":400}"#.utf8))
        sizes.update(for: .controlsRight)
        #expect(sizes.size(.photos, in: .controlsRight) == 200 && sizes.size(.controls, in: .controlsRight) == 400)
        // The height of a strip says nothing about a column.
        #expect(sizes.size(.photos, in: .sidesControlsRight) == 148 && sizes.size(.controls, in: .sidesControlsRight) == 400)
        sizes.set(.photos, to: 180, in: .sidesControlsRight)
        let kept = try JSONDecoder().decode(PanelSizes.self, from: JSONEncoder().encode(sizes))
        #expect(kept == sizes && kept.size(.photos, in: .controlsRight) == 200 && kept.size(.photos, in: .sidesControlsRight) == 180)
    }
}

@Test func patchAveragesAroundAPlace() {
    // The left half is dark red, the right half light blue.
    var pixels: [UInt8] = (0..<20).flatMap { _ in (0..<40).flatMap { x -> [UInt8] in x < 20 ? [100, 0, 0, 255] : [0, 0, 200, 255] } }
    let (left, right) = pixels.withUnsafeMutableBufferPointer {
        (LiveImage.patch(at: (0.1, 0.5), in: $0, width: 40, height: 20), LiveImage.patch(at: (1, 1), in: $0, width: 40, height: 20))
    }
    #expect(left == Patch(red: 100, green: 0, blue: 0) && right == Patch(red: 0, green: 0, blue: 200))
}

@Suite struct LiveTurnTests {
    @Test func placesGoThereAndBack() {
        let place = CGPoint(x: 0.1, y: 0.3)
        // The top left corner of the camera's picture is at the top right after a turn to the right.
        #expect(LiveTurn.right.shown(CGPoint.zero) == CGPoint(x: 1, y: 0))
        #expect(LiveTurn.left.shown(CGPoint.zero) == CGPoint(x: 0, y: 1))
        #expect(LiveTurn.half.shown(CGPoint.zero) == CGPoint(x: 1, y: 1))
        for turn in LiveTurn.allCases {
            let back = turn.sent(turn.shown(place))
            #expect(abs(back.x - place.x) < 1e-9 && abs(back.y - place.y) < 1e-9)
        }
        let area = LiveTurn.right.shown(CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4))
        #expect(abs(area.minX - 0.4) < 1e-9 && abs(area.minY - 0.1) < 1e-9 && abs(area.width - 0.4) < 1e-9 && abs(area.height - 0.3) < 1e-9)
        #expect(LiveTurn.none.turned(by: -90) == .left && LiveTurn.left.turned(by: 90) == .none)
    }

    @Test func turnIsNotedInTheJPEG() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xDB, 9])
        let noted = [UInt8](LiveTurn.right.noted(in: jpeg))
        #expect(noted.count == jpeg.count + 36)
        #expect(Array(noted.prefix(12)) == [0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xE1, 0, 34])
        #expect(noted.suffix(3) == [0xFF, 0xDB, 9])
        #expect(LiveTurn.none.noted(in: jpeg) == jpeg)
        #expect(LiveTurn.left.noted(in: Data([1, 2, 3, 4, 5, 6])) == Data([1, 2, 3, 4, 5, 6]))
        #expect(LiveTurn.left.noted(in: Data([0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xFF])).count == 42)
    }
}

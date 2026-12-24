import Foundation
import Testing
@testable import LiveTools

@Suite struct LiveToolsTests {
    /// Runs the tools on a gray picture and returns the colors, row by row.
    private func run(_ grays: [UInt8], width: Int, _ change: (inout ImageTools) -> Void) -> ([[UInt8]], Histogram) {
        var tools = ImageTools()
        change(&tools)
        var pixels: [UInt8] = grays.flatMap { gray -> [UInt8] in [gray, gray, gray, 255] }
        let histogram = pixels.withUnsafeMutableBufferPointer {
            LiveImage.apply(tools, to: $0, width: width, height: grays.count / width)
        }
        return (stride(from: 0, to: pixels.count, by: 4).map { Array(pixels[$0..<($0 + 3)]) }, histogram)
    }

    @Test func plainPictureIsUntouchedAndMeasured() {
        let (colors, histogram) = run([0, 128, 255, 255], width: 2) { _ in }
        #expect(colors == [[0, 0, 0], [128, 128, 128], [255, 255, 255], [255, 255, 255]])
        #expect(histogram.bins[0] == 1 && histogram.bins[32] == 1 && histogram.bins[63] == 2)
        #expect(histogram.heights.max() == 1)
    }

    @Test func falseColorMarksTheEndsAndTheMiddle() {
        let (colors, _) = run([0, 107, 255], width: 3) { $0.falseColor = true }
        #expect(colors == [[122, 63, 196], [63, 174, 90], [224, 58, 52]])
        #expect(FalseColor.table.count == 256)
    }

    @Test func monoUsesBrightness() {
        var pixels: [UInt8] = [255, 0, 0, 0]
        var tools = ImageTools()
        tools.mono = true
        _ = pixels.withUnsafeMutableBufferPointer { LiveImage.apply(tools, to: $0, width: 1, height: 1) }
        #expect(pixels[0] == 53 && pixels[1] == 53 && pixels[2] == 53)
    }

    @Test func highlightsAreStriped() {
        let (colors, _) = run([UInt8](repeating: 255, count: 12) + [UInt8](repeating: 200, count: 12), width: 12) {
            $0.highlights = true
        }
        #expect(colors[0..<12].filter { $0 == [255, 64, 51] }.count == 6)
        #expect(colors[12...].allSatisfy { $0 == [200, 200, 200] })
    }

    @Test func peakingFollowsEdgesOnly() {
        let row: [UInt8] = [20, 20, 20, 220, 220, 220]
        let (colors, _) = run(row + row + row, width: 6) { $0.peaking = true }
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
}

@Test func patchAveragesAroundAPlace() {
    // The left half is dark red, the right half light blue.
    var pixels: [UInt8] = (0..<20).flatMap { _ in (0..<40).flatMap { x -> [UInt8] in x < 20 ? [100, 0, 0, 255] : [0, 0, 200, 255] } }
    let (left, right) = pixels.withUnsafeMutableBufferPointer {
        (LiveImage.patch(at: (0.1, 0.5), in: $0, width: 40, height: 20), LiveImage.patch(at: (1, 1), in: $0, width: 40, height: 20))
    }
    #expect(left == Patch(red: 100, green: 0, blue: 0) && right == Patch(red: 0, green: 0, blue: 200))
}

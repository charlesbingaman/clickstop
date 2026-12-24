import Testing
@testable import Assist

struct EdgeFitTests {
    private let width = 240, height = 160

    /// How much of each pixel lies to the right of a slanted edge.
    private func truth(_ x: Int, _ y: Int) -> Float { min(max(Float(x) + 0.5 - 90 - Float(y) * 0.31, 0), 1) }

    /// The same, as a mask with a sixth of the pixels, enlarged.
    private var rough: [Float] {
        (0..<width * height).map { i in truth(i % width / 6 * 6 + 3, i / width / 6 * 6 + 3) > 0.5 ? 1 : 0 }
    }

    /// The largest and the mean error, away from the frame.
    private func error(_ mask: [Float]) -> (largest: Float, mean: Float) {
        var largest: Float = 0, sum: Float = 0
        for y in 12..<height - 12 { for x in 12..<width - 12 {
            let off = abs(mask[y * width + x] - truth(x, y))
            (largest, sum) = (max(largest, off), sum + off)
        } }
        return (largest, sum / Float((width - 24) * (height - 24)))
    }

    @Test func followsTheEdgeInThePhoto() {
        let tones = (0..<width * height).map { i in 0.35 + 0.4 * truth(i % width, i / width) }
        let fitted = EdgeFit.fit(rough, to: tones, width: width, height: height, reach: 8)
        #expect(error(fitted).mean < error(rough).mean / 2)
    }

    @Test func isSmoothWhereThePhotoHasNoEdge() {
        let tones = [Float](repeating: 0.8, count: width * height)
        let fitted = EdgeFit.fit(rough, to: tones, width: width, height: height, reach: 8)
        // Down the edge, where the rough mask jumps by six pixels at once.
        func crossing(_ mask: [Float], _ y: Int) -> Float { (0..<width).reduce(Float(width)) { $0 - mask[y * width + $1] } }
        func jump(_ mask: [Float]) -> Float { (20..<height - 20).map { abs(crossing(mask, $0 + 1) - crossing(mask, $0)) }.max()! }
        #expect(jump(rough) > 5)
        #expect(jump(fitted) < 1.5)
    }

    @Test func leavesWholeAreasAlone() {
        let tones = (0..<width * height).map { i in Float((i * 7919) % 100) / 100 }
        #expect(EdgeFit.fit([Float](repeating: 1, count: width * height), to: tones, width: width, height: height, reach: 8).allSatisfy { $0 > 0.99 })
        #expect(EdgeFit.fit([Float](repeating: 0, count: width * height), to: tones, width: width, height: height, reach: 8).allSatisfy { $0 < 0.01 })
    }
}

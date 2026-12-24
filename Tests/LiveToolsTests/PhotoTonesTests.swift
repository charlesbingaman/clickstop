import Foundation
import Testing
@testable import LiveTools

/// The histogram, the warnings and the color readout of a photo that has been taken.
@Suite struct PhotoTonesTests {
    /// A gray picture, apart from some pixels.
    private struct Sample {
        let width: Int, height: Int
        var bytes: [UInt8]

        init(_ width: Int, _ height: Int, _ level: UInt8) {
            (self.width, self.height) = (width, height)
            bytes = [UInt8](repeating: level, count: width * height * 4)
        }

        mutating func set(_ x: Int, _ y: Int, _ red: UInt8, _ green: UInt8, _ blue: UInt8) {
            let place = (y * width + x) * 4
            (bytes[place], bytes[place + 1], bytes[place + 2]) = (blue, green, red)
        }

        func read<Result>(_ use: (PhotoPixels) -> Result) -> Result {
            bytes.withUnsafeBufferPointer { use(PhotoPixels(bgra: $0.baseAddress!, row: width * 4, width: width, height: height)) }
        }
    }

    private func paint(_ pixels: PhotoPixels, _ limits: ToneLimits = ToneLimits(), highlights: Bool = true, shadows: Bool = true) -> [UInt32] {
        let size = TonePaint.size(for: pixels)
        var target = [UInt32](repeating: 7, count: size.width * size.height)
        target.withUnsafeMutableBufferPointer { TonePaint.paint(pixels, limits, highlights: highlights, shadows: shadows, into: $0.baseAddress!, row: size.width) }
        return target
    }

    private let red = UInt32(0xFFFF_4033), blue = UInt32(0xFF3C_78FF)

    @Test func countsEveryPixelForTheWarnings() {
        var sample = Sample(200, 300, 128)
        sample.set(17, 211, 255, 255, 255)
        sample.set(18, 211, 0, 0, 0)
        let tones = sample.read { PhotoTones(of: $0) }
        #expect(tones.blown(at: ToneLimits()) == 1.0 / 60_000)
        #expect(tones.blocked(at: ToneLimits()) == 1.0 / 60_000)
        // All of them in a small picture, one in four in a large one.
        #expect(tones.brightness.reduce(0, +) == 60_000)
    }

    @Test func oneColorAtTheTopIsBlownAndAllAtTheBottomAreBlocked() {
        var sample = Sample(64, 64, 128)
        // A red rose has lost its detail although it is not bright. It is not black either, although it has no blue.
        for x in 0..<64 { sample.set(x, 0, 255, 20, 0) }
        let tones = sample.read { PhotoTones(of: $0) }
        #expect(tones.blown(at: ToneLimits()) == 1.0 / 64)
        #expect(tones.blocked(at: ToneLimits()) == 0)
    }

    @Test func limitsAreInPercent() {
        #expect(ToneLimits().highlightLevel == 250)
        #expect(ToneLimits().shadowLevel == 5)
        #expect(ToneLimits(highlights: 100, shadows: 0).highlightLevel == 255)
        #expect(ToneLimits(highlights: 100, shadows: 0).shadowLevel == 0)
        #expect(ToneLimits(highlights: 300, shadows: -5).highlightLevel == 255)
        var sample = Sample(64, 64, 128)
        for x in 0..<64 { sample.set(x, 5, 240, 240, 240) }
        let tones = sample.read { PhotoTones(of: $0) }
        #expect(tones.blown(at: ToneLimits(highlights: 95)) == 0)
        #expect(tones.blown(at: ToneLimits(highlights: 94)) == 1.0 / 64)
    }

    @Test func paintsEvenOnePixelAndNothingElse() {
        var sample = Sample(201, 151, 128)
        sample.set(17, 91, 255, 255, 255)
        sample.set(200, 150, 0, 0, 0)
        let both = sample.read { paint($0) }
        #expect(both.count == 101 * 76)
        #expect(both[45 * 101 + 8] == red)
        #expect(both[75 * 101 + 100] == blue)
        #expect(both.filter { $0 != 0 }.count == 2)
        #expect(sample.read { paint($0, highlights: false) }.filter { $0 != 0 } == [blue])
        #expect(sample.read { paint($0, shadows: false) }.filter { $0 != 0 } == [red])
    }

    /// The numbers must fit what is painted. In Lightroom people wonder why they do not.
    @Test func numbersAndPaintAgree() {
        var sample = Sample(256, 256, 0), limits = ToneLimits(highlights: 80, shadows: 12)
        for y in 0..<256 { for x in 0..<256 { sample.set(x, y, UInt8(x / 2 * 2), UInt8(x / 2 * 2), UInt8(y / 2 * 2)) } }
        for _ in 0..<3 {
            let (tones, painted) = sample.read { (PhotoTones(of: $0), paint($0, limits)) }
            #expect(tones.blown(at: limits) == Double(painted.count { $0 == red }) / Double(painted.count))
            #expect(tones.blocked(at: limits) == Double(painted.count { $0 == blue }) / Double(painted.count))
            (limits.highlights, limits.shadows) = (limits.highlights + 7, limits.shadows - 4)
        }
    }

    /// The form in which the video hardware hands over a JPEG.
    @Test func readsBrightnessAndColorApart() {
        let (width, height) = (130, 128)
        // Rows are longer than the picture, as the hardware makes them.
        var luma = [UInt8](repeating: 76, count: 160 * height), color = [UInt8](repeating: 0, count: 160 * height / 2)
        for place in stride(from: 0, to: color.count, by: 2) { (color[place], color[place + 1]) = (85, 255) } // pure red
        for y in 0..<height { for x in 130..<160 { luma[y * 160 + x] = 255 } }
        luma.withUnsafeBufferPointer { luma in
            color.withUnsafeBufferPointer { color in
                let pixels = PhotoPixels(luma: luma.baseAddress!, lumaRow: 160, color: color.baseAddress!, colorRow: 160, width: width, height: height)
                let patch = pixels.patch(at: (0.999, 0.999))
                #expect(patch.red >= 253 && patch.green <= 2 && patch.blue <= 2)
                let tones = PhotoTones(of: pixels)
                #expect(tones.blown(at: ToneLimits()) == 1)
                #expect(tones.red[253...].reduce(0, +) == 65 * 64)
                #expect(paint(pixels).allSatisfy { $0 == red })
            }
        }
    }

    @Test func averagesFiveByFivePixels() {
        var sample = Sample(100, 100, 100)
        sample.set(50, 50, 200, 100, 0)
        let patch = sample.read { $0.patch(at: (0.505, 0.505)) }
        #expect(abs(patch.red - 104) < 0.001 && patch.green == 100 && abs(patch.blue - 96) < 0.001)
        // At the edge there are fewer.
        #expect(sample.read { $0.patch(at: (0, 1)) } == Patch(red: 100, green: 100, blue: 100))
    }

    @Test(arguments: [((255.0, 0.0, 0.0), (0.0, 100.0, 100.0)), ((0, 255, 0), (120, 100, 100)), ((0, 0, 255), (240, 100, 100)),
                      ((255, 0, 128), (329.9, 100, 100)), ((128, 128, 128), (0, 0, 50.2)), ((0, 0, 0), (0, 0, 0)), ((191, 143, 95), (30, 50.3, 74.9))])
    func givesHueSaturationAndBrightness(color: (Double, Double, Double), expected: (Double, Double, Double)) {
        let found = Patch(red: color.0, green: color.1, blue: color.2).hsb
        #expect(abs(found.hue - expected.0) < 0.1 && abs(found.saturation - expected.1) < 0.1 && abs(found.brightness - expected.2) < 0.1)
    }

    @Test func aPlainBackgroundDoesNotFlattenTheHistogram() {
        var sample = Sample(128, 128, 255)
        for y in 0..<8 { for x in 0..<128 { sample.set(x, y, 100, 100, 100) } }
        let heights = sample.read { PhotoTones(of: $0) }.heights()
        #expect(heights.brightness.count == 128 && heights.brightness[50] == 1 && heights.brightness[127] == 1)
        #expect(Sample(64, 64, 0).read { PhotoTones(of: $0) }.heights().red[0] == 1)
    }

    @Test func oneTallColumnDoesNotFlattenTheRest() {
        // A dark backdrop on three quarters of the photo, and an even ramp on the rest.
        var sample = Sample(256, 128, 12)
        for y in 0..<32 { for x in 0..<256 { sample.set(x, y, UInt8(x), UInt8(x), UInt8(x)) } }
        let brightness = sample.read { PhotoTones(of: $0) }.heights().brightness
        #expect(brightness[6] == 1 && brightness[60] < 1 && brightness[60] > 0.01)
        // A smooth hill keeps its top.
        var hill = Sample(256, 128, 0)
        for y in 0..<128 { for x in 0..<256 { let level = UInt8(128 + 60 * sin(Double(x * 128 + y) / 5200)); hill.set(x, y, level, level, level) } }
        #expect(hill.read { PhotoTones(of: $0) }.heights().brightness.filter { $0 == 1 }.count <= 6)
    }

    @Test func percentsAreShort() {
        #expect(PhotoTones.text(0) == "0%")
        #expect(PhotoTones.text(0.0000003) == "<0.1%")
        #expect(PhotoTones.text(0.0143) == "1.4%")
        #expect(PhotoTones.text(0.02) == "2%")
        #expect(PhotoTones.text(0.4321) == "43%")
    }

    @Test func aTinyPictureIsNoProblem() {
        let tones = Sample(1, 1, 255).read { PhotoTones(of: $0) }
        #expect(tones.blown(at: ToneLimits()) == 1)
        #expect(Sample(1, 1, 255).read { paint($0) } == [red])
    }
}

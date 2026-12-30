import Foundation
import Testing
@testable import LiveTools

@Suite struct WhiteBalanceTests {
    /// Places and what macOS says they are in kelvin and tint, on the scale that Adobe and Apple share.
    @Test(arguments: [(0.37597, 0.39964, 4267.0, 35.4), (0.4193, 0.42246, 3459, 31.2), (0.34379, 0.34494, 5029, -8.6), (0.39551, 0.42259, 3942, 47.8)])
    func readsKelvinAndTint(_ x: Double, _ y: Double, _ kelvin: Double, _ tint: Double) {
        let found = WhiteBalance(Chromaticity(x: x, y: y))
        #expect(abs(found.kelvin - kelvin) < 2 && abs(found.tint - tint) < 0.1, "\(found)")
    }

    @Test(arguments: [2000.0, 2850, 5000, 6500, 12_000, 50_000]) func findsTheWayBack(_ kelvin: Double) {
        for tint in [-150.0, -20, 0, 90] {
            let found = WhiteBalance(WhiteBalance(kelvin: kelvin, tint: tint).chromaticity)
            #expect(abs(found.mired - 1e6 / kelvin) < 0.6 && abs(found.tint - tint) < 1, "\(kelvin) \(tint) \(found)")
        }
    }

    /// The levels of real photos, with the temperatures their cameras wrote beside them. Adobe's scale differs a little from Canon's.
    @Test(arguments: [("Canon EOS R5", 1659.0, 2315.0, 4000.0), ("Canon EOS R5", 1771, 2175, 4331), ("Canon EOS R5 C", 1577, 2503, 3726), ("Canon EOS 5DS R", 2068, 2265, 3975)])
    func readsWhatTheCameraChose(_ camera: String, _ red: Double, _ blue: Double, _ canon: Double) throws {
        let light = try #require(RawLight(camera: camera, neutral: SIMD3(1024 / red, 1, 1024 / blue)))
        #expect(abs(light.asShot.kelvin - canon) < 400 && abs(light.asShot.tint) < 45, "\(light.asShot)")
        #expect(light.asShot.kelvin.truncatingRemainder(dividingBy: 50) == 0)
    }

    /// A photo of an R6 Mark II says "R6m2", and one from America says "REBEL".
    @Test(arguments: [("Canon EOS R6m2", "Canon EOS R6 Mark II"), ("Canon EOS REBEL T7i", "Canon EOS 800D")])
    func knowsTheColorsOfACameraByEachOfItsNames(_ reported: String, _ name: String) throws {
        let gray = SIMD3(0.5, 1, 0.6)
        let one = try #require(RawLight(camera: reported, neutral: gray)), other = try #require(RawLight(camera: name, neutral: gray))
        #expect(one.asShot == other.asShot)
        #expect(one.asShot != RawLight(camera: "Canon EOS R5", neutral: gray)?.asShot)
    }

    @Test func changesNothingForTheLightAsShot() throws {
        let light = RawLight(camera: "Canon EOS R5", chromaticity: Chromaticity(x: 0.3457, y: 0.3585)), same = light.change(to: light.asShot)
        for (row, wanted) in zip(same.rows, [SIMD3<Double>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)]) { #expect(abs((row - wanted).sum()) < 1e-9) }
    }

    /// A higher temperature says that the light was bluer, so the photo gets warmer.
    @Test func getsWarmerWithMoreKelvin() {
        let light = RawLight(camera: "Canon EOS R5", chromaticity: WhiteBalance(kelvin: 5000, tint: 0).chromaticity), gray = SIMD3<Double>(1, 1, 1)
        let warm = light.change(to: WhiteBalance(kelvin: 8000, tint: 0)) * gray, pink = light.change(to: WhiteBalance(kelvin: 5000, tint: 60)) * gray
        #expect(warm.x > 1.1 && warm.z < 0.8 && abs(warm.y - 1) < 0.1, "\(warm)")
        #expect(pink.x > 1.05 && pink.z > 1.05 && pink.y < 1, "\(pink)")
    }

    @Test(arguments: [SIMD3<Double>(0.3, 0.2, 0.1), SIMD3(0.1, 0.12, 0.2), SIMD3(0.5, 0.48, 0.47)]) func makesGrayGray(_ color: SIMD3<Double>) throws {
        let light = RawLight(camera: "Canon EOS R5", chromaticity: WhiteBalance(kelvin: 5200, tint: 6).chromaticity)
        let made = light.change(to: try #require(light.balance(makingGray: color))) * color
        #expect(made.max() / made.min() < 1.02, "\(made)")
        #expect(light.balance(makingGray: SIMD3(0.5, 0.01, 0.01)) == nil && light.balance(makingGray: .zero) == nil)
    }

    @Test func staysInBounds() throws {
        #expect(WhiteBalance(kelvin: 900, tint: 400) == WhiteBalance(kelvin: 2000, tint: 150))
        #expect(WhiteBalance.words(kelvin: 5050) == "5,050 K" && WhiteBalance.words(kelvin: 12_000) == "12,000 K")
        #expect(RawLight(camera: nil, neutral: SIMD3(0, 1, 1)) == nil)
    }
}

@Suite struct CameraLookTests {
    private let width = 120, height = 80

    /// A picture with every brightness and many colors, and what some camera would make of it.
    private func photo(_ finish: (SIMD3<Float>, Float) -> SIMD3<Float>) -> (light: [SIMD3<Float>], shown: [SIMD3<Float>]) {
        var (light, shown) = ([SIMD3<Float>](), [SIMD3<Float>]())
        for y in 0..<height {
            for x in 0..<width {
                let bright = exp2(Float(x) / Float(width) * 9 - 8), hue = Float(y) / Float(height) * 6
                let color = bright * SIMD3(1 + 0.4 * sin(hue), 1, 1 + 0.4 * cos(hue))
                light.append(color)
                shown.append(finish(color, Float(x) / Float(width)))
            }
        }
        return (light, shown)
    }

    private func style(_ color: SIMD3<Float>) -> SIMD3<Float> {
        func level(_ light: Float) -> Float { pow(min(light / (light + 0.18) * 1.15, 1), 0.8) }
        let made = SIMD3(level(color.x), level(color.y), level(color.z)), gray = made.sum() / 3
        return (gray + (made - gray) * 1.2).clamped(lowerBound: .zero, upperBound: .one)
    }

    private func error(_ look: CameraLook, _ light: [SIMD3<Float>], _ shown: [SIMD3<Float>]) -> Float {
        var sum: Float = 0
        for (index, color) in light.enumerated() {
            let off = look.shown(color, x: (Float(index % width) + 0.5) / Float(width), y: (Float(index / width) + 0.5) / Float(height)) - shown[index]
            sum += (abs(off.x) + abs(off.y) + abs(off.z)) / 3
        }
        return sum / Float(light.count)
    }

    @Test func learnsHowACameraFinishes() throws {
        let (light, shown) = photo { color, _ in style(color) }
        let look = try #require(CameraLook(light: light, shown: shown, width: width, height: height))
        #expect(error(look, light, shown) < 0.012, "\(error(look, light, shown))")
        #expect(zip(look.curve, look.curve.dropFirst()).allSatisfy { $0 <= $1 } && look.curve.last! > 0.99)
        // More light is brighter, and black is black.
        let gray = [Float](arrayLiteral: 0, 0.01, 0.1, 0.4, 2, 7).map { look.shown(SIMD3(repeating: $0), x: 0.5, y: 0.5).y }
        #expect(gray[0] < 0.03 && gray.last! > 0.98 && zip(gray, gray.dropFirst()).allSatisfy { $0 <= $1 + 0.01 }, "\(gray)")
    }

    /// A camera that brightens one side, as Canon's Auto Lighting Optimizer does.
    @Test func followsWhatWasBrightenedInPlaces() throws {
        let (light, shown) = photo { color, x in style(color * exp2(0.3 * x)) }
        let look = try #require(CameraLook(light: light, shown: shown, width: width, height: height))
        #expect(error(look, light, shown) < 0.015, "\(error(look, light, shown))")
    }

    @Test func continuesADarkPhotoAsACameraWould() throws {
        let (light, shown) = photo { color, _ in style(color) }
        let dark = light.map { $0 * 0.05 }, look = try #require(CameraLook(light: dark, shown: dark.map(style), width: width, height: height))
        #expect(look.shown(SIMD3(repeating: 0.6), x: 0.5, y: 0.5).y > 0.8 && look.shown(SIMD3(repeating: 6), x: 0.5, y: 0.5).y > 0.97)
        #expect(shown.count == light.count && CameraLook(light: [], shown: [], width: 0, height: 0) == nil)
    }

    @Test func leavesAGrayStyleGray() throws {
        let (light, shown) = photo { color, _ in SIMD3(repeating: style(color).sum() / 3) }
        let look = try #require(CameraLook(light: light, shown: shown, width: width, height: height))
        #expect(error(look, light, shown) < 0.015, "\(error(look, light, shown))")
    }
}

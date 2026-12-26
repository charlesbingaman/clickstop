import CoreVideo
import Foundation
import Library
import Metal
import Shoots
import Testing
@testable import Clickstop
@testable import LiveTools

/// Finishes RAWs that are made here, as the smallest kind of DNG: a stripe for each of six colors, from dark on the left to bright on the right.
@MainActor @Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct RawPhotoTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let width = 1200, height = 800
    /// What the sensor gives for gray in the light of the photo.
    private let neutral = SIMD3<Double>(0.62, 1, 0.44)

    private func light(_ x: Int, _ y: Int) -> SIMD3<Double> {
        let hues: [SIMD3<Double>] = [SIMD3(1, 1, 1), SIMD3(1.3, 0.9, 0.7), SIMD3(0.7, 1, 1.2), SIMD3(0.9, 1.1, 0.8), SIMD3(1, 1, 1), SIMD3(1.1, 0.9, 1.1)]
        return exp2(Double(x) / Double(width) * 7 - 7) * hues[y * hues.count / height]
    }

    private func raw(_ name: String = "R1") throws -> URL {
        var pixels = Data(capacity: width * height * 2)
        for y in 0..<height {
            for x in 0..<width {
                let seen = light(x, y) * neutral, level = y % 2 == 0 ? (x % 2 == 0 ? seen.x : seen.y) : (x % 2 == 0 ? seen.y : seen.z)
                withUnsafeBytes(of: UInt16(min(level * 16_000, 16_000)).littleEndian) { pixels.append(contentsOf: $0) }
            }
        }
        func bytes(_ values: [UInt32]) -> Data { values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
        func parts(_ values: [Double]) -> Data { bytes(values.flatMap { [UInt32(bitPattern: Int32(($0 * 10_000).rounded())), 10_000] }) }
        func shorts(_ values: [UInt16]) -> Data { values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
        let model = Data("Canon EOS R5\0".utf8)
        let matrix = [0.9766, -0.2953, -0.1254, -0.4276, 1.2116, 0.2433, -0.0437, 0.1336, 0.5131]
        // Tag, kind, count and value, in the order of the tags.
        var tags: [(UInt16, UInt16, UInt32, Data)] = [
            (254, 4, 1, bytes([0])), (256, 4, 1, bytes([UInt32(width)])), (257, 4, 1, bytes([UInt32(height)])), (258, 3, 1, shorts([16])), (259, 3, 1, shorts([1])),
            (262, 3, 1, shorts([32_803])), (271, 2, 6, Data("Canon\0".utf8)), (272, 2, UInt32(model.count), model), (273, 4, 1, bytes([0])), (274, 3, 1, shorts([1])),
            (277, 3, 1, shorts([1])), (278, 4, 1, bytes([UInt32(height)])), (279, 4, 1, bytes([UInt32(pixels.count)])), (284, 3, 1, shorts([1])),
            (33_421, 3, 2, shorts([2, 2])), (33_422, 1, 4, Data([0, 1, 1, 2])), (50_706, 1, 4, Data([1, 4, 0, 0])), (50_708, 2, UInt32(model.count), model),
            (50_714, 4, 1, bytes([0])), (50_717, 4, 1, bytes([16_000])), (50_721, 10, 9, parts(matrix)), (50_728, 5, 3, parts([neutral.x, neutral.y, neutral.z])),
            (50_778, 3, 1, shorts([21])),
        ]
        let start = 8 + 2 + tags.count * 12 + 4, extra = tags.reduce(0) { $0 + ($1.3.count > 4 ? ($1.3.count + 1) / 2 * 2 : 0) }
        tags[tags.firstIndex { $0.0 == 273 }!].3 = bytes([UInt32(start + extra)])
        var file = Data([0x49, 0x49, 0x2A, 0]) + bytes([8]) + shorts([UInt16(tags.count)]), rest = Data()
        for (tag, kind, count, value) in tags {
            file += shorts([tag, kind]) + bytes([count])
            if value.count > 4 {
                file += bytes([UInt32(start + rest.count)])
                rest += value + Data(count: value.count % 2)
            } else {
                file += value + Data(count: 4 - value.count)
            }
        }
        file += bytes([0]) + rest + pixels
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let place = folder.appendingPathComponent("\(name).dng")
        try file.write(to: place)
        return place
    }

    /// Opened once for all tests, and learned from fewer places than in the app, as code for tests is slow at that.
    private static var ready: (shown: Clickstop.Picture, photo: RawPhoto)?

    private func opened() throws -> (shown: Clickstop.Picture, photo: RawPhoto) {
        if let ready = Self.ready { return ready }
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try raw(), bytes = try Data(contentsOf: file), shown = try shown(), ready = (shown, try #require(RawPhoto(file, shown: shown, places: 100)))
        #expect(try Data(contentsOf: file) == bytes, "the file is only read")
        Self.ready = ready
        return ready
    }

    /// What a camera with a curve of its own would show.
    private func shown() throws -> Clickstop.Picture {
        let picture = try #require(Clickstop.Picture.buffer(width, height, kCVPixelFormatType_32BGRA, CGColorSpace(name: CGColorSpace.sRGB)))
        CVPixelBufferLockBaseAddress(picture, [])
        defer { CVPixelBufferUnlockBaseAddress(picture, []) }
        let start = try #require(CVPixelBufferGetBaseAddress(picture)), row = CVPixelBufferGetBytesPerRow(picture)
        for y in 0..<height {
            for x in 0..<width {
                let light = light(x, y)
                func level(_ light: Double) -> UInt8 { UInt8(min(pow(light / (light + 0.2) * 1.2, 0.8), 1) * 255) }
                for (index, value) in [level(light.z), level(light.y), level(light.x), 255].enumerated() { start.storeBytes(of: value, toByteOffset: y * row + x * 4 + index, as: UInt8.self) }
            }
        }
        return Clickstop.Picture(picture)
    }

    private func patch(_ picture: Clickstop.Picture?, _ x: Double, _ y: Double) throws -> Patch { try #require(picture?.color(at: CGPoint(x: x, y: y))).patch }

    @Test func looksAsTheCameraMadeItUntilItIsChanged() throws {
        let (shown, photo) = try opened()
        let same = photo.finished(PhotoAdjustment(), size: shown.size)
        for y in [0.08, 0.25, 0.42, 0.58, 0.9] {
            for x in [0.1, 0.3, 0.5, 0.7, 0.9] {
                let (a, b) = (try patch(shown, x, y), try patch(same, x, y))
                #expect(abs(a.red - b.red) < 9 && abs(a.green - b.green) < 9 && abs(a.blue - b.blue) < 9, "\(x) \(y) \(a) \(b)")
            }
        }
    }

    @Test func changesLightAndTemperature() throws {
        let (shown, photo) = try opened(), start = photo.light.asShot
        #expect((3000...9000).contains(start.kelvin), "\(start)")
        func made(_ look: PhotoAdjustment, _ x: Double = 0.6) throws -> Patch { try patch(photo.finished(look, size: shown.size), x, 0.08) }
        let plain = try made(PhotoAdjustment())
        // The photo has a stop on each seventh of its width, so one stop more looks like the place one stop to the right.
        let brighter = try made(PhotoAdjustment(exposure: 1)), there = try patch(shown, 0.6 + 1 / 7, 0.08)
        #expect(abs(brighter.green - there.green) < 9, "\(brighter) \(there)")
        #expect(try made(PhotoAdjustment(exposure: -2)).green < plain.green - 40)
        let warm = try made(PhotoAdjustment(balance: WhiteBalance(kelvin: start.kelvin * 1.4, tint: start.tint)))
        #expect(warm.red > plain.red + 8 && warm.blue < plain.blue - 8, "\(warm) \(plain)")
        let pink = try made(PhotoAdjustment(balance: WhiteBalance(kelvin: start.kelvin, tint: start.tint + 50)))
        #expect((pink.red + pink.blue) / 2 - pink.green > (plain.red + plain.blue) / 2 - plain.green + 10, "\(pink) \(plain)")
        // The bright end of the crop, and the other size.
        let crop = PhotoAdjustment(exposure: 0.5, crop: PhotoCrop(CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)))
        let part = try #require(photo.finished(crop, size: shown.size))
        #expect(part.width == 600 && part.height == 400)
        #expect(photo.finished(crop, size: CGSize(width: 77, height: 50)) == nil)
    }

    @Test func findsTheBalanceForGray() throws {
        let (shown, photo) = try opened(), place = CGPoint(x: 0.6, y: 0.25)
        let balance = try #require(photo.color(at: place).flatMap(photo.light.balance)), made = try patch(photo.finished(PhotoAdjustment(balance: balance), size: shown.size), place.x, place.y)
        #expect(balance.kelvin < photo.light.asShot.kelvin, "the stripe is amber")
        #expect(max(made.red, made.green, made.blue) - min(made.red, made.green, made.blue) < 14, "\(made) \(balance)")
    }

    @Test func slidersAreInKelvinForARAW() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let marks = MarkBook(file: folder.appendingPathComponent("marks.json")), desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        let file = try raw(), item = CullItem(PhotoRecord(id: file.deletingPathExtension(), files: [file], size: 1, modified: Date(), facts: PhotoFile(file)?.facts))
        desk.fill([item])
        desk.show(at: 0)
        for _ in 0..<1000 where desk.fullPicture == nil { try await Task.sleep(for: .milliseconds(10)) }
        desk.openRaw()
        for _ in 0..<1000 where desk.light == nil { try await Task.sleep(for: .milliseconds(10)) }
        let start = try #require(desk.light?.asShot)
        #expect(desk.isRaw && desk.value(of: .temperature) == start.kelvin && desk.value(of: .tint) == start.tint)
        desk.adjust(.temperature, to: 6200)
        desk.letGo()
        #expect(marks.adjustment(of: item.id).balance == WhiteBalance(kelvin: 6200, tint: start.tint) && desk.words(for: .temperature) == "6,200 K")
        desk.step(.temperature, by: 1)
        #expect(desk.value(of: .temperature) > 6200)
        desk.adjust(.temperature, to: start.kelvin)
        desk.letGo()
        #expect(marks.adjustment(of: item.id).isEmpty, "back as shot is no change")
        for _ in 0..<4 { desk.step(.exposure, by: 1) }
        #expect(desk.words(for: .exposure) == "+1.33")
        desk.step(.exposure, by: -1)
        #expect(desk.value(of: .exposure) == 1)
        desk.drag(.exposure, to: -1.94, isHeld: false)
        #expect(desk.value(of: .exposure) == -2)
        desk.letGo()
    }

    @Test func tellsLightroom() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try raw(), jpeg = folder.appendingPathComponent("P.jpg")
        let look = PhotoAdjustment(exposure: 0.33, balance: WhiteBalance(kelvin: 5600, tint: 4), crop: PhotoCrop(CGRect(x: 0.25, y: 0, width: 0.5, height: 1)))
        #expect(LightroomLook(look, of: file) == LightroomLook(exposure: 0.33, balance: .kelvin(5600, 4), crop: .init(left: 0.25, top: 0, right: 0.75, bottom: 1)))
        #expect(LightroomLook(PhotoAdjustment(warmth: 10), of: jpeg).balance == .relative(10, 0) && LightroomLook(PhotoAdjustment(), of: jpeg).balance == .asShot)
    }

    /// Not a limit for slow machines, but the numbers are in the log.
    @Test func followsAFinger() throws {
        let (shown, ready) = try opened(), clock = ContinuousClock()
        let step = (0..<9).map { index in clock.measure { _ = ready.finished(PhotoAdjustment(exposure: Double(index) / 10), size: shown.size) } }.sorted()[4]
        print("Each change of a RAW took \(step)")
        #expect(step < .milliseconds(200))
    }
}

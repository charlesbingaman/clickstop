import AppKit
import ImageIO
import Library
import Shoots
import Testing
import UniformTypeIdentifiers
@testable import Clickstop
@testable import LiveTools

@MainActor private func until(_ isDone: () -> Bool) async throws {
    for _ in 0..<500 {
        if isDone() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Waited for too long")
}

/// Exposure, white balance and crop on real pictures.
@MainActor @Suite struct PhotoAdjustingTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var marks: MarkBook { MarkBook(file: folder.appendingPathComponent("marks.json")) }

    /// The left half is gray, the right half a warm gray.
    private func photo(_ width: Int = 1920, _ height: Int = 1280, name: String = "P1") throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(colorSpace: space, components: [118 / 255, 118 / 255, 118 / 255, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(colorSpace: space, components: [170 / 255, 150 / 255, 128 / 255, 1])!)
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        let file = folder.appendingPathComponent("\(name).jpg")
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        try #require(CGImageDestinationFinalize(target))
        return file
    }

    private func item(_ file: URL) -> CullItem {
        CullItem(PhotoRecord(id: file.deletingPathExtension(), files: [file], size: 1, modified: Date(), facts: PhotoFile(file)?.facts))
    }

    private func patch(_ picture: Clickstop.Picture?, _ x: Double, _ y: Double = 0.5) throws -> Patch { try #require(picture?.color(at: CGPoint(x: x, y: y))).patch }

    @Test func changesLightAsItSays() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let plain = try #require(PhotoDecoder.surface(of: try photo(), isPreview: false))
        #expect(plain.adjusted(PhotoAdjustment()) == plain)
        let look = PhotoAdjustment(exposure: 1, warmth: 20, tint: -10), tables = look.tables()
        for x in [0.25, 0.75] {
            let before = try patch(plain, x), after = try patch(plain.adjusted(look), x)
            #expect(abs(after.red - Double(tables.red[Int(before.red.rounded())])) <= 3, "\(before) \(after)")
            #expect(abs(after.green - Double(tables.green[Int(before.green.rounded())])) <= 3, "\(before) \(after)")
            #expect(abs(after.blue - Double(tables.blue[Int(before.blue.rounded())])) <= 3, "\(before) \(after)")
        }
        // Without any change of light, the colors are those that were there.
        let cropped = plain.adjusted(PhotoAdjustment(crop: PhotoCrop(CGRect(x: 0.5, y: 0.25, width: 0.5, height: 0.5))))
        #expect(cropped.width == 960 && cropped.height == 640)
        let whole = try patch(plain, 0.75), left = try patch(cropped, 0.5)
        #expect(abs(whole.red - left.red) <= 2 && abs(whole.green - left.green) <= 2 && abs(whole.blue - left.blue) <= 2, "\(whole) \(left)")
    }

    @Test func keepsWhatWasChangedAndTakesItBack() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try photo(), bytes = try Data(contentsOf: file), undo = UndoManager(), marks = marks
        undo.groupsByEvent = false
        marks.undo = undo
        let desk = PhotoDesk(marks: marks, loader: PhotoLoader()), photo = item(file)
        desk.fill([photo])
        desk.show(at: 0)
        try await until { desk.fullPicture != nil }
        let before = try patch(desk.picture, 0.25)
        undo.beginUndoGrouping()
        for value in [0.2, 0.5, 1.0] { desk.adjust(.exposure, to: value, isHeld: true) }
        #expect(marks.adjustment(of: photo.id).isEmpty && desk.adjustment.exposure == 1)
        #expect(try patch(desk.picture, 0.25).red > before.red + 20)
        desk.letGo()
        undo.endUndoGrouping()
        #expect(marks.adjustment(of: photo.id) == PhotoAdjustment(exposure: 1) && desk.draft == nil)
        try await until { desk.measuredPicture == desk.fullPicture && desk.fullPicture != nil }
        #expect(try patch(desk.fullPicture, 0.25).red > before.red + 20)
        // Another start of the app finds it.
        #expect(self.marks.adjustment(of: photo.id).exposure == 1)
        undo.undo()
        #expect(marks.adjustment(of: photo.id).isEmpty)
        #expect(abs(try patch(desk.picture, 0.25).red - before.red) <= 1)
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func cropsAndTurns() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let marks = marks, desk = PhotoDesk(marks: marks, loader: PhotoLoader()), photo = item(try photo())
        desk.fill([photo])
        desk.show(at: 0)
        try await until { desk.fullPicture != nil }
        desk.toggleCropping()
        #expect(desk.cropping?.isWhole == true)
        desk.chooseCropRatio(FrameRatio(1, 1))
        let shape = desk.shape(of: photo)
        #expect(shape.width / shape.height > 1.4, "all of the photo shows while it is cropped")
        desk.finishCrop()
        #expect(desk.picture?.width == 1280 && desk.picture?.height == 1280)
        #expect(abs(desk.shape(of: photo).width - desk.shape(of: photo).height) <= 1)
        // Turned, the frame lies where the same part of the photo is, and the crop itself stays.
        let crop = marks.adjustment(of: photo.id).crop
        desk.turn(by: 90)
        desk.toggleCropping()
        #expect(desk.cropRatio == FrameRatio(1, 1))
        desk.finishCrop()
        let again = try #require(marks.adjustment(of: photo.id).crop)
        #expect(abs(again.x - crop!.x) < 0.001 && abs(again.width - crop!.width) < 0.001)
        desk.toggleCropping()
        desk.crop(to: CropBox(CGRect(x: 0, y: 0, width: 0.2, height: 0.2)))
        #expect(desk.stepBack() && desk.cropping == nil && marks.adjustment(of: photo.id).crop == again)
        // Places in the file are found again on what is left.
        let middle = desk.shownPlace(CGPoint(x: 0.5, y: 0.5))
        #expect(abs(middle.x - 0.5) < 0.001 && abs(middle.y - 0.5) < 0.001, "\(middle)")
    }

    @Test func makesGrayGrayWithAClick() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.fill([item(try photo())])
        desk.show(at: 0)
        try await until { desk.fullPicture != nil }
        desk.togglePickingGray()
        desk.pickGray(at: CGPoint(x: 0.75, y: 0.5))
        #expect(!desk.isPickingGray)
        let patch = try patch(desk.picture, 0.75)
        #expect(max(abs(patch.red - patch.green), abs(patch.blue - patch.green)) <= 4, "\(patch)")
    }

    @Test func givesItToOtherPhotosAndNewOnes() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let marks = marks, desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        let wide = item(try photo()), other = item(try photo(name: "P2")), upright = item(try photo(800, 1200, name: "P3")), new = item(try photo(name: "P4"))
        desk.fill([wide, other, upright])
        desk.show(at: 0)
        let look = PhotoAdjustment(exposure: 0.5, crop: PhotoCrop(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)))
        marks.adjust([wide.id: look], name: "Test")
        desk.giveLook(to: desk.items)
        #expect(marks.adjustment(of: other.id) == look && marks.adjustment(of: upright.id) == look.light)
        desk.welcome(new.record)
        #expect(marks.adjustment(of: new.id).isEmpty)
        desk.useForNewPhotos(true)
        desk.welcome(new.record)
        #expect(marks.adjustment(of: new.id) == look)
    }

    @Test func makesAFinishedJPEG() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try photo(), data = try AdjustedPicture.jpeg(of: file, with: PhotoAdjustment(exposure: 1, crop: PhotoCrop(CGRect(x: 0, y: 0, width: 0.5, height: 1))), turn: .right)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 1280 && image.height == 960)
        #expect(try patch(Clickstop.Picture(image), 0.5).red > 140)
    }

    @Test func exportsWhatWasAdjusted() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = PhotoAdjustment(exposure: 1, crop: PhotoCrop(CGRect(x: 0, y: 0, width: 0.5, height: 1)))
        let data = try ExportPicture.jpeg(of: try photo(), longEdge: 640, turn: .none, look: look, notes: PhotoNotes())
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 480 && image.height == 640)
        #expect(try patch(Clickstop.Picture(image), 0.5).red > 140)
    }

    @Test func itsSymbolsExist() {
        for name in [ToolSymbol.adjust, ToolSymbol.crop, ToolSymbol.gray, "aspectratio", "rectangle.portrait.rotate", "arrow.up.left.and.arrow.down.right", "thermometer.medium", "ellipsis.circle"] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    /// Not a limit for slow machines, but the numbers are in the log.
    @Test func isFastEnoughToFollowAFinger() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let full = try #require(PhotoDecoder.surface(of: try photo(8192, 5464), isPreview: false)), screen = try #require(full.shrunk(to: 3456))
        let look = PhotoAdjustment(exposure: 0.7, warmth: 12), clock = ContinuousClock()
        func median(_ picture: Clickstop.Picture) -> Duration { (0..<9).map { _ in clock.measure { _ = picture.adjusted(look) } }.sorted()[4] }
        let (small, large) = (median(screen), median(full))
        print("Adjusting took \(small) for the screen and \(large) for 45 megapixels")
        #expect(small < .milliseconds(100))
    }
}

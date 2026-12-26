import CoreGraphics
import Foundation
import ImageIO
import Library
import Shoots
import Testing
import UniformTypeIdentifiers
@testable import Clickstop
@testable import LiveTools

/// The assistants for photos that have been taken.
@MainActor
@Suite struct PhotoToolsTests {
    /// Gray, with a white square in the top left corner, a black one in the top right, and a skin tone below on the left.
    private func photo(_ width: Int = 1920, _ height: Int = 1280) throws -> URL {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        func fill(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ area: CGRect) {
            context.setFillColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
            context.fill(area)
        }
        let side = height / 4
        fill(128, 128, 128, CGRect(x: 0, y: 0, width: width, height: height))
        // This canvas counts from the bottom.
        fill(255, 255, 255, CGRect(x: 0, y: height - side, width: side, height: side))
        fill(0, 0, 0, CGRect(x: width - side, y: height - side, width: side, height: side))
        fill(204, 153, 128, CGRect(x: 0, y: 0, width: side, height: side))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifExposureProgram: 3, kCGImagePropertyExifMeteringMode: 5, kCGImagePropertyExifFlash: 16],
        ] as CFDictionary)
        try #require(CGImageDestinationFinalize(target))
        return file
    }

    private func item(_ file: URL) -> CullItem {
        CullItem(PhotoRecord(id: file.deletingPathExtension(), files: [file], size: 1, modified: Date(), facts: PhotoFile(file)?.facts))
    }

    @Test func readsTheColorsThatWerePainted() throws {
        let file = try photo()
        defer { try? FileManager.default.removeItem(at: file) }
        let picture = try #require(PhotoDecoder.surface(of: file, isPreview: false))
        func near(_ spot: CGPoint, _ red: Double, _ green: Double, _ blue: Double) throws {
            let patch = try #require(picture.color(at: spot)).patch
            let apart = max(abs(patch.red - red), abs(patch.green - green), abs(patch.blue - blue))
            #expect(apart <= 2, "\(spot): \(patch)")
        }
        try near(CGPoint(x: 0.05, y: 0.05), 255, 255, 255)
        try near(CGPoint(x: 0.95, y: 0.05), 0, 0, 0)
        try near(CGPoint(x: 0.05, y: 0.95), 204, 153, 128)
        try near(CGPoint(x: 0.5, y: 0.5), 128, 128, 128)
        #expect(picture.color(at: CGPoint(x: 0.5, y: 0.5))?.spaceName == "sRGB")
    }

    /// The same numbers as in Photoshop, which also counts in the light of D50.
    @Test func givesLab() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let red = ColorReading(Patch(red: 255, green: 0, blue: 0), space).lab, gray = ColorReading(Patch(red: 128, green: 128, blue: 128), space).lab
        try #require(red.count == 3 && gray.count == 3)
        #expect(abs(red[0] - 54.3) < 0.7 && abs(red[1] - 80.8) < 0.9 && abs(red[2] - 69.9) < 0.9, "\(red)")
        #expect(abs(gray[0] - 53.6) < 0.5 && abs(gray[1]) < 0.5 && abs(gray[2]) < 0.5, "\(gray)")
    }

    @Test func paintsWhatIsBlownAndBlocked() throws {
        let file = try photo()
        defer { try? FileManager.default.removeItem(at: file) }
        let picture = try #require(PhotoDecoder.surface(of: file, isPreview: false))
        let tones = try #require(picture.read(ScopeWish())).tones
        // Two squares of a quarter of the height. The edges of a JPEG are not quite sharp.
        let part = 320.0 * 320 / (1920 * 1280)
        #expect(abs(tones.blown(at: ToneLimits()) - part) < 0.002 && abs(tones.blocked(at: ToneLimits()) - part) < 0.002)
        let paint = try #require(picture.paint(PhotoMeter.Paint()))
        #expect(paint.width == 960 && paint.height == 640)
        let left = try #require(paint.color(at: CGPoint(x: 0.05, y: 0.05))).patch, right = try #require(paint.color(at: CGPoint(x: 0.95, y: 0.05))).patch
        #expect(left == Patch(red: 255, green: 64, blue: 51) && right == Patch(red: 60, green: 120, blue: 255))
        #expect(paint.color(at: CGPoint(x: 0.5, y: 0.5))?.patch == Patch(red: 0, green: 0, blue: 0))
    }

    @Test func measuresOnlyWhatIsAskedForAndOnlyForItsPhoto() async throws {
        let file = try photo(1024, 768)
        defer { try? FileManager.default.removeItem(at: file) }
        let picture = PhotoDecoder.surface(of: file, isPreview: false), meter = PhotoMeter(), other = URL(fileURLWithPath: "/other")
        await meter.follow(PhotoMeter.Wish(photo: file, picture: picture))
        #expect(meter.tones == nil && meter.paint == nil)
        await meter.follow(PhotoMeter.Wish(photo: file, picture: picture, scope: ScopeWish(), paint: PhotoMeter.Paint()))
        #expect(meter.tones != nil && meter.paint?.photo == file)
        // The next photo is not open yet. The histogram waits, but nothing may be painted.
        await meter.follow(PhotoMeter.Wish(photo: other, picture: nil, scope: ScopeWish(), paint: PhotoMeter.Paint()))
        #expect(meter.tones != nil && meter.paint == nil)
        await meter.follow(PhotoMeter.Wish())
        #expect(meter.tones == nil)
    }

    @Test func turnsWithoutTouchingTheFile() throws {
        let file = try photo(900, 600), folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { for each in [file, folder] { try? FileManager.default.removeItem(at: each) } }
        let before = try Data(contentsOf: file), book = MarkBook(file: folder.appendingPathComponent("marks.json")), undo = UndoManager()
        undo.groupsByEvent = false
        book.undo = undo
        let desk = PhotoDesk(marks: book, loader: PhotoLoader()), item = item(file)
        desk.fill([item])
        desk.show(item.id)
        undo.beginUndoGrouping()
        desk.turn(by: 90)
        undo.endUndoGrouping()
        #expect(book.turn(of: item.id) == .right && desk.look(of: item.id).turn == .right && undo.undoActionName == "Rotate Right")
        #expect(MarkBook(file: folder.appendingPathComponent("marks.json")).turn(of: item.id) == .right)
        #expect(item.record.shape(turned: .right) == CGSize(width: 600, height: 900))
        undo.undo()
        #expect(book.turn(of: item.id) == LiveTurn.none)
        #expect(try Data(contentsOf: file) == before)
        // Photos on a card have no place to keep it yet.
        desk.isOnCard = true
        desk.turn(by: 90)
        #expect(book.turn(of: item.id) == LiveTurn.none)
    }

    @Test func aTurnedDrawingComesBackAsItWas() {
        let line = Sketch.Line(.arrow, .red, width: 0.004, points: [.init(x: 0.1, y: 0.2), .init(x: 0.7, y: 0.4)])
        for turn in LiveTurn.allCases {
            let back = line.moved(turn.shown).moved(turn.sent)
            for (a, b) in zip(line.points, back.points) { #expect(abs(a.x - b.x) < 0.0001 && abs(a.y - b.y) < 0.0001) }
            // The layer turns the same way as the places do.
            let place = CGPoint(x: 0.2, y: -0.3).applying(turn.transform), shown = turn.shown(CGPoint(x: 0.7, y: 0.2))
            #expect(abs(place.x + 0.5 - shown.x) < 0.0001 && abs(place.y + 0.5 - shown.y) < 0.0001)
        }
    }

    @Test func readsTheNotesOfAnyPhoto() async throws {
        let file = try photo(900, 600)
        defer { try? FileManager.default.removeItem(at: file) }
        let groups = await CameraNotes.read(item(file)).groups
        let lines = groups.flatMap(\.lines).reduce(into: [String: String]()) { $0[$1.name] = $1.value }
        #expect(lines["Mode"] == "Aperture priority (Av)" && lines["Metering"] == "Evaluative" && lines["Flash"] == "Did not fire")
        #expect(!groups.contains { $0.lines.isEmpty })
    }

    @Test func offersOtherAppsButNotItself() throws {
        let record = item(URL(fileURLWithPath: "/tmp/a.jpg")).record, apps = OpenWith.apps(for: [record])
        let all = [apps.usual].compactMap { $0 } + apps.others
        #expect(!all.isEmpty && Set(all.map(\.name)).count == all.count)
        #expect(!all.contains { Bundle(url: $0.url)?.bundleIdentifier == Bundle.main.bundleIdentifier })
    }

    @Test func closesTheColumnAndOpensItAgain() throws {
        var choices = CullChoices()
        #expect(choices.showsAdjusting && choices.showsTones && choices.showsDetails, "All three are there from the start")
        choices.showsColumn = false
        #expect(!PhotoColumn.isShown(choices) && !choices.showsTones && !choices.showsDetails && !choices.showsCloseUps)
        choices = try JSONDecoder().decode(CullChoices.self, from: JSONEncoder().encode(choices))
        #expect(!PhotoColumn.isShown(choices), "It stays closed")
        choices.showsTones = true
        #expect(choices.showsTones && choices.showsDetails, "What was in it comes back")
        (choices.showsAdjusting, choices.showsTones, choices.showsDetails) = (false, false, false)
        #expect(!PhotoColumn.isShown(choices, hasCloseUps: false) && PhotoColumn.isShown(choices))
        // Off was only the usual choice of an older version.
        #expect(try JSONDecoder().decode(CullChoices.self, from: Data(#"{"showsTones":false,"showsDetails":false}"#.utf8)).showsTones)
    }

    @Test func theSameButtonsAreForTheLiveViewAndForPhotos() {
        let settings = ScreenSettings()
        settings.choices = ScreenChoices()
        for tool in [settings.histogramTool, settings.gridTool, settings.infoTool] {
            let live = tool(false), photo = tool(true)
            #expect(live.symbol == photo.symbol && live.name == photo.name && live.command == photo.command)
            // Each view keeps its own choice.
            photo.toggle()
            #expect(tool(true).isOn != photo.isOn && tool(false).isOn == live.isOn)
            live.toggle()
            #expect(tool(false).isOn != live.isOn)
        }
    }

    @Test func keepsTheChoices() throws {
        var choices = CullChoices()
        #expect(choices.paint == nil)
        (choices.showsTones, choices.showsShadows, choices.showsGuides, choices.limits.highlights) = (true, true, true, 91)
        #expect(try JSONDecoder().decode(CullChoices.self, from: JSONEncoder().encode(choices)) == choices)
        #expect(choices.paint == PhotoMeter.Paint(limits: ToneLimits(highlights: 91), highlights: false, shadows: true))
        // Saved before there were any of these.
        #expect(try JSONDecoder().decode(CullChoices.self, from: Data(#"{"showsBar":false}"#.utf8)).limits == ToneLimits())
        // Older versions went on to the next photo unless told otherwise. That was nobody's choice.
        #expect(try !JSONDecoder().decode(CullChoices.self, from: Data(#"{"movesOn":true}"#.utf8)).movesOn)
        choices.movesOn = true
        #expect(try JSONDecoder().decode(CullChoices.self, from: JSONEncoder().encode(choices)).movesOn)
    }
}

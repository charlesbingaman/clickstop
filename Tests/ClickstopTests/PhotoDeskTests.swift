import AppKit
import Combine
import CoreGraphics
import Foundation
import ImageIO
import Library
import LiveTools
import Shoots
import Testing
import UniformTypeIdentifiers
@testable import Clickstop

@MainActor private func until(_ isDone: () -> Bool) async throws {
    for _ in 0..<500 {
        if isDone() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Waited for too long")
}

private func picture(_ width: Int, _ height: Int, gray: CGFloat = 0.5) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(gray: gray, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// Going through photos and marking them, without a window.
@MainActor @Suite struct PhotoDeskTests {
    private let marks = MarkBook(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/marks.json"))
    private let undo = UndoManager()

    /// Three photos in a second, one alone, two in a second.
    private func desk(_ seconds: [Double] = [0, 0.3, 0.6, 60, 120, 120.4]) -> PhotoDesk {
        undo.groupsByEvent = false
        marks.undo = undo
        let desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.fill(seconds.enumerated().map { index, second in
            var facts = PhotoFacts()
            facts.taken = Date(timeIntervalSince1970: 1_797_984_000 + second)
            (facts.width, facts.height) = (300, 200)
            let photo = PhotoRecord(id: URL(fileURLWithPath: "/shoot/P\(index)"), files: [], size: 1, modified: Date(), facts: facts)
            return CullItem(photo) { _ in picture(300, 200) }
        })
        return desk
    }

    private func name(_ desk: PhotoDesk) -> String? { desk.current?.name }
    private func flags(_ desk: PhotoDesk) -> [PhotoMarks.Flag?] { desk.items.map { marks[$0.id].flag } }

    /// A warning belongs to its photo, and only that photo and the one that had it before draw anew.
    @Test func showsWhatChangedOnThePhotoItself() {
        let desk = desk(), (new, old) = (desk.items[0].id, desk.items[1].id)
        desk.alerts = [old: "Something moved"]
        var told: [[String]?] = []
        let watch = desk.touched.sink { told.append($0?.map(\.lastPathComponent).sorted()) }
        defer { watch.cancel() }
        desk.alerts = [new: "Camera moved slightly"]
        #expect(told == [["P0", "P1"]])
        #expect(desk.look(of: new).alert == "Camera moved slightly" && desk.look(of: old).alert == nil)
        desk.alerts = [new: "Camera moved slightly"]
        #expect(told.count == 1)
    }

    /// Below the name of the shoot there is room for a few words only.
    @Test func cutsWhatWasHeard() {
        #expect(VoiceControl.fit("Aperture f/8", in: 24) == "Aperture f/8")
        #expect(VoiceControl.fit("Sound comes in, but no words. Speak closer to it", or: "Speak closer to it", in: 24) == "Speak closer to it")
        #expect(VoiceControl.fit("Say Camera first: Camera, next set", in: 24) == "Say Camera first: Camer\u{2026}")
        #expect(VoiceControl.quote("next set", in: 24) == "\u{201C}next set\u{201D}")
        let long = VoiceControl.quote("next set, two stops down, mark that one", in: 24)
        #expect(long.count == 24 && long.hasSuffix("mark that one\u{201D}"))
    }

    /// A row keeps every photo that was in view once. If all of them drew anew with each step, long shoots would get slow.
    @Test func tellsOnlyThePhotosThatLookDifferent() {
        let desk = desk()
        desk.show(at: 0)
        var told: [[String]?] = []
        let watch = desk.touched.merge(with: marks.changed.map(Optional.some)).sink { told.append($0?.map(\.lastPathComponent).sorted()) }
        defer { watch.cancel() }

        desk.next(1)
        #expect(told == [["P0", "P1"]])
        #expect(desk.look(of: desk.items[1].id).isCurrent && !desk.look(of: desk.items[0].id).isCurrent)

        told = []
        step { marks.set([desk.items[1].id: PhotoMarks(flag: .pick)], name: "Pick") }
        #expect(told == [["P1"]])
        #expect(desk.look(of: desk.items[1].id).marks.flag == .pick)

        // The group's best and softest are found again when more is known.
        told = []
        desk.know([desk.items[0].id: PhotoCheck(sharpness: 1, sharpest: .infinity)])
        #expect(told == [nil])
    }

    /// Every mark is a step of its own, as it is when keys are pressed one after the other.
    private func step(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    @Test func goesFromPhotoToPhotoAndGroupToGroup() async throws {
        let desk = desk()
        desk.show(at: 0)
        try await until { desk.picture?.width == 300 }
        desk.next(1)
        #expect(name(desk) == "P1")
        desk.nextGroup(1)
        #expect(name(desk) == "P3")
        desk.nextGroup(1)
        #expect(name(desk) == "P4")
        desk.next(1)
        desk.next(1)
        #expect(name(desk) == "P5", "It stays on the last photo")
        desk.nextGroup(-1)
        #expect(["P3", "P4"].contains(name(desk) ?? ""))
        desk.close()
        #expect(desk.current == nil && desk.picture == nil)
    }

    /// Arrow keys that run through wide and upright photos must not make the filmstrip jump from place to place.
    @Test func thePageFollowsThePhotoOneStopsAt() async throws {
        let marks = marks, desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.fill((0..<8).map { index in
            var facts = PhotoFacts()
            // Every other one is upright, and what the last one is like is not known yet.
            if index < 7 { (facts.width, facts.height) = index % 2 == 0 ? (300, 200) : (200, 300) }
            return CullItem(PhotoRecord(id: URL(fileURLWithPath: "/shapes/P\(index)"), files: [], size: 1, modified: Date(), facts: facts)) { _ in picture(300, 200) }
        })
        var changes: [Bool] = []
        let watch = desk.$isUpright.dropFirst().sink { changes.append($0) }
        defer { watch.cancel() }
        desk.show(at: 1)
        #expect(desk.isUpright, "At once when a photo is opened")
        for _ in 0..<3 { desk.next(1) }
        #expect(desk.current?.name == "P4" && changes == [true])
        try await until { changes == [true, false] }

        // After a rest, one step is no run.
        try await Task.sleep(for: PhotoDesk.rest + .milliseconds(100))
        desk.next(1)
        #expect(desk.isUpright)
        desk.turn(by: 90)
        #expect(!desk.isUpright, "It goes by what is on screen")
        desk.turn(by: -90)
        desk.toggleCompare()
        desk.nextCompared(1)
        #expect(desk.isUpright, "Side by side, nothing moves")
        desk.toggleCompare()
        try await Task.sleep(for: PhotoDesk.rest + .milliseconds(100))
        let before = desk.isUpright
        desk.show(at: 7)
        #expect(desk.isUpright == before, "Nobody knows yet")
    }

    @Test func aPhotoGetsStarsAndAColor() {
        let desk = desk()
        desk.movesOn = CullChoices().movesOn
        desk.show(at: 0)
        step { desk.run(.stars(5)) }
        step { desk.run(.color(.green)) }
        step { desk.run(.flag(.pick)) }
        #expect(marks[desk.items[0].id] == PhotoMarks(flag: .pick, stars: 5, color: .green) && name(desk) == "P0")
    }

    @Test func marksGoOnAndComeBack() throws {
        let desk = desk()
        desk.movesOn = true
        desk.show(at: 0)
        step { desk.run(.flag(.pick)) }
        #expect(marks[desk.items[0].id].flag == .pick && name(desk) == "P1")
        step { desk.run(.stars(4)) }
        #expect(marks[desk.items[1].id].stars == 4 && name(desk) == "P2")
        #expect(desk.said?.text == "4 stars")
        // The same again takes it away, and the photo stays.
        desk.next(-1)
        step { desk.run(.stars(4)) }
        #expect(marks[desk.items[1].id].isEmpty && name(desk) == "P1" && desk.said?.text == "4 stars removed")
        undo.undo()
        #expect(marks[desk.items[1].id].stars == 4)
        // Also if other marks are left, or stars would get lost unseen.
        marks.set(PhotoMarks(flag: .pick, stars: 3), for: desk.items[4].id)
        desk.show(at: 4)
        step { desk.run(.stars(3)) }
        #expect(marks[desk.items[4].id] == PhotoMarks(flag: .pick) && name(desk) == "P4" && desk.said?.text == "3 stars removed")
        undo.undo()
        marks.set(PhotoMarks(), for: desk.items[4].id)
        undo.undo()
        undo.undo()
        #expect(desk.items.allSatisfy { marks[$0.id].isEmpty })
        undo.redo()
        #expect(marks[desk.items[0].id].flag == .pick)
    }

    @Test func keepsOneOfAGroupInOneStep() {
        let desk = desk()
        desk.show(at: 1)
        step { desk.keepOnly() }
        #expect(flags(desk) == [.reject, .pick, .reject, nil, nil, nil])
        #expect(name(desk) == "P3")
        undo.undo()
        #expect(flags(desk) == [nil, nil, nil, nil, nil, nil])
        // One photo alone is picked and nothing else.
        step { desk.keepOnly() }
        #expect(flags(desk) == [nil, nil, nil, .pick, nil, nil])
    }

    @Test func findsWhatIsLeft() {
        let desk = desk()
        for place in [1, 2, 3, 5] { marks.set(PhotoMarks(stars: 1), for: desk.items[place].id) }
        desk.show(at: 0)
        desk.nextUnrated()
        #expect(name(desk) == "P4")
        desk.nextUnrated()
        #expect(name(desk) == "P0", "It starts again from the front")
        marks.set(PhotoMarks(flag: .reject), for: desk.items[0].id)
        marks.set(PhotoMarks(flag: .reject), for: desk.items[4].id)
        desk.nextUnrated()
        #expect(name(desk) == "P0" && desk.said?.canUndo == false)
    }

    @Test func comparesAGroup() {
        let desk = desk()
        desk.show(at: 1)
        desk.toggleCompare()
        #expect(desk.compared.map(\.name) == ["P0", "P1", "P2"])
        desk.nextCompared(1)
        desk.nextCompared(1)
        #expect(name(desk) == "P0", "Tab goes round")
        desk.nextGroup(1)
        #expect(desk.isComparing && desk.compared.contains { $0.name == "P3" })
        desk.toggleCompare()
        #expect(!desk.isComparing)
        // A photo that stands alone is compared with its neighbor.
        desk.show(at: 5)
        desk.toggleCompare()
        #expect(desk.compared.map(\.name) == ["P4", "P5"])
    }

    @Test func runsAMarkingButton() {
        let desk = desk()
        desk.toggleMarking(0)
        #expect(name(desk) == "P0" && desk.markSet == 0)
        let button = MarkButton(.flag(.pick), .stars(5), .next, hold: [.color(.red)])
        step { desk.press(button) }
        #expect(marks[desk.items[0].id] == PhotoMarks(flag: .pick, stars: 5) && name(desk) == "P1")
        step { desk.press(button, isHeld: true) }
        #expect(marks[desk.items[1].id] == PhotoMarks(color: .red) && name(desk) == "P1")
        desk.toggleMarking(0)
        #expect(desk.markSet == nil)
    }

    @Test func drawsOnAPhotoAndTakesItBack() {
        let desk = desk()
        desk.toggleDrawing()
        #expect(!desk.isDrawing, "There is no photo to draw on")
        desk.show(at: 1)
        desk.toggleCompare()
        desk.toggleDrawing()
        #expect(desk.isDrawing && !desk.isComparing)
        let photo = desk.items[1].id
        let arrow = Sketch.Line(.arrow, .red, width: 0.004, points: [.init(x: 0.1, y: 0.1), .init(x: 0.5, y: 0.5)])
        step { marks.draw(Sketch([arrow]), on: photo, name: "Draw Arrow") }
        step { marks.draw(Sketch([arrow, arrow]), on: photo, name: "Draw Arrow") }
        #expect(desk.look(of: photo).isDrawnOn && !desk.look(of: desk.items[0].id).isDrawnOn && marks[photo].isEmpty)
        undo.undo()
        #expect(marks.sketch(on: photo) == Sketch([arrow]))
        undo.undo()
        #expect(!desk.look(of: photo).isDrawnOn)
        undo.redo()
        #expect(marks.sketch(on: photo) == Sketch([arrow]))
        // The next photo can be drawn on at once. The marking buttons are in the filmstrip, so both can be on.
        desk.next(1)
        #expect(desk.isDrawing)
        desk.toggleMarking(0)
        #expect(desk.isDrawing && desk.markSet == 0)
        #expect(desk.stepBack() && !desk.isDrawing && desk.markSet == 0)
        #expect(desk.stepBack() && desk.markSet == nil && desk.current != nil)
        desk.isOnCard = true
        desk.toggleDrawing()
        #expect(!desk.isDrawing && desk.said != nil)
    }

    @Test func putsTheDrawingOnACopy() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        // A photo taken with the camera on its side: stored 200 by 300, seen 300 by 200.
        CGImageDestinationAddImage(target, picture(200, 300), [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:24 09:12:00"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Canon EOS R5"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 42.36, kCGImagePropertyGPSLatitudeRef: "N"],
        ] as [CFString: Any] as CFDictionary)
        try #require(CGImageDestinationFinalize(target))
        let before = try Data(contentsOf: file)
        // Across the upper part, so that a drawing upside down would show.
        let line = Sketch.Line(.pen, .red, width: 0.05, points: [.init(x: 0.1, y: 0.25), .init(x: 0.5, y: 0.25), .init(x: 0.9, y: 0.25)])
        let copy = try SketchPicture.jpeg(of: file, with: Sketch([line]))
        let source = try #require(CGImageSourceCreateWithData(copy as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 300 && image.height == 200)
        let notes = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(notes[kCGImagePropertyOrientation] as? Int ?? 1 == 1 && notes[kCGImagePropertyGPSDictionary] == nil)
        #expect((notes[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:12:24 09:12:00")
        #expect((notes[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "Canon EOS R5")
        func pixel(_ x: Int, _ y: Int) throws -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return pixel
        }
        let (drawn, plain) = (try pixel(150, 50), try pixel(150, 150))
        #expect(drawn[0] > 200 && drawn[1] < 110 && drawn[2] < 110)
        #expect(plain.prefix(3).allSatisfy { abs(Int($0) - 128) < 6 })
        #expect(try Data(contentsOf: file) == before, "The photo itself stays as it is")
    }

    /// On a photo in the filmstrip there is little room, and a finger needs some.
    @Test func markingZonesFitThePhotoInTheStrip() {
        let photo = CGRect(x: 306, y: 6, width: 147, height: 98), strip = CGSize(width: 2000, height: 110)
        #expect(MarkZones.place(on: photo, in: strip, for: ZoneLayout.quarters.zones()) == photo, "Large enough as it is")
        let wide = MarkSet(name: "", symbol: "", key: "", layout: .sixths, buttons: [])
        #expect(wide.fitted(to: 147).splitX == 1.0 / 3 && wide.fitted(to: 400) == wide)
        for layout in ZoneLayout.allCases {
            for photo in [photo, CGRect(x: 6, y: 6, width: 120, height: 80), CGRect(x: 1874, y: 6, width: 120, height: 80)] {
                let zones = MarkSet(name: "", symbol: "", key: "", layout: layout, buttons: []).fitted(to: photo.width).zones
                let place = MarkZones.place(on: photo, in: strip, for: zones)
                #expect(place.contains(photo))
                #expect(place.minX >= 0 && place.maxX <= strip.width && place.minY >= 0 && place.maxY <= strip.height)
                for zone in zones {
                    let frame = MarkZones.frame(of: zone, in: place.size, gap: 4)
                    #expect(frame.width >= 42 && frame.height >= 38, "\(layout)")
                }
            }
        }
    }

    /// Labels of one kind, and with their keys, wherever there is room for them.
    @Test func smallLabelsSayTheSameKindOfThing() throws {
        func detail(_ name: String, _ width: CGFloat, _ change: (inout MarkSet) -> Void = { _ in }) throws -> MarkLabel.Detail {
            var set = try #require(MarkSet.library.first { $0.name == name })
            change(&set)
            return .most(for: set, PhotoMarks(), in: set.buttons.map { _ in width })
        }
        #expect(try detail("Rate", 60) == .init(hasSymbol: true, hasKey: true), "The culling strip")
        #expect(try detail("Label", 60) == .init(hasSymbol: true, hasKey: true))
        #expect(try detail("Client", 60) == .init(hasName: true), "Names that the photographer chose")
        #expect(try detail("Stars", 34) == .init(hasSymbol: true))
        #expect(try detail("Rate", 160) == .init(hasSymbol: true, hasName: true, hasKey: true))
        #expect(try detail("Rate", 160) { $0.look.labels = .symbol } == .init(hasSymbol: true))
        #expect(try detail("Rate", 160) { $0.look.labels = .name } == .init(hasSymbol: true, hasName: true))
    }

    /// The JPEG comes first. Its picture gives way to the RAW's, and what was found in it is found again.
    @Test func theRawTakesThePlaceOfItsJPEG() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ name: String, _ width: Int, _ height: Int) throws -> URL {
            let file = folder.appendingPathComponent(name)
            let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(target, picture(width, height), nil)
            #expect(CGImageDestinationFinalize(target))
            return file
        }
        // macOS tells a file by what is in it, so a JPEG can stand for the RAW.
        let jpeg = try write("P0.JPG", 300, 200), raw = try write("P0.CR3", 600, 400)
        func record(_ files: URL...) -> PhotoRecord { PhotoRecord(id: folder.appendingPathComponent("P0"), files: files, size: files.count, modified: Date()) }

        let desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.add(CullItem(record(jpeg)), at: 0)
        desk.show(at: 0)
        try await until { desk.fullPicture?.width == 300 }
        desk.know([desk.items[0].id: PhotoCheck(sharpness: 1, sharpest: 1)])
        marks.set(PhotoMarks(flag: .pick), for: desk.items[0].id)

        desk.add(CullItem(record(jpeg, raw)), at: 0)
        #expect(desk.items.count == 1 && desk.picture != nil && desk.checks.isEmpty, "One photo, and never a gap on screen")
        try await until { desk.fullPicture?.width == 600 && desk.picture?.width == 600 }
        #expect(desk.look(of: desk.items[0].id).marks.flag == .pick && desk.group(of: desk.items[0].id).count < 2)
        #expect(desk.suggestedBest(of: desk.items[0].id) == nil, "A photo is never compared with itself")
    }

    @Test func staysOnThePhotoWhileOthersArrive() {
        let desk = desk([0, 60])
        desk.show(at: 0)
        let new = PhotoRecord(id: URL(fileURLWithPath: "/shoot/New"), files: [], size: 1, modified: Date())
        desk.add(CullItem(new), at: 0)
        #expect(desk.items.map(\.name) == ["New", "P0", "P1"] && name(desk) == "P0" && desk.currentPlace == 1)
        desk.fill([desk.items[0], desk.items[2]])
        #expect(name(desk) == "P1", "A photo that is gone gives way to the one in its place")
        desk.fill([])
        #expect(desk.current == nil)
    }
}

/// The library on made-up shoots in a folder of its own.
@MainActor @Suite struct LibraryModelTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let marks = MarkBook(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/marks.json"))

    private func write(_ path: String, taken: String) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, picture(120, 80), [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: taken, kCGImagePropertyExifISOSpeedRatings: [400]],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Canon EOS R5"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
    }

    private func library() async throws -> LibraryModel {
        for index in 1...5 { try write("2026.12.23 Pears/Bowl/Pears_000\(index).jpg", taken: "2026:12:23 10:0\(index):00") }
        for index in 1...3 { try write("2026.12.24 Apples/Apples_000\(index).jpg", taken: "2026:12:24 11:00:0\(index)") }
        let library = LibraryModel(shoots: ShootBook(), marks: marks, loader: PhotoLoader(), only: root)
        marks.onChange = { [weak library] _ in library?.marksChanged() }
        library.isOpen = true
        try await until { library.shelves.count == 2 && library.cameras == ["Canon EOS R5"] }
        return library
    }

    private func names(_ library: LibraryModel) -> [String] { library.shelves.flatMap { $0.items.map(\.name) } }

    @Test func showsShootsNewestFirst() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library()
        #expect(library.shelves.map(\.title) == ["Apples", "Pears"])
        #expect(library.counts.all == 8 && library.counts.unrated == 8)
        #expect(library.order == .newest && names(library).prefix(4) == ["Apples_0003", "Apples_0002", "Apples_0001", "Pears_0005"])
        #expect(library.days.map(\.id) == ["2026-12-24", "2026-12-23"] && library.days.map(\.count) == [3, 5])
        let pear = library.shelves[1].items[0].id
        #expect(library.title == "All Photos" && library.shootTitle(of: pear) == "Pears")
        library.source = .shoot(library.shoots[1].folder)
        #expect(library.title == "Pears" && library.shootTitle(of: pear) == nil)
        try await until { names(library).count == 5 }
        #expect(library.sets == ["Bowl"] && names(library).first == "Pears_0005")
        #expect(library.days.map(\.id) == [""], "One shoot is shown by its sets, without a day above them")
        library.order = .oldest
        try await until { names(library).first == "Pears_0001" }
        library.source = .all
        try await until { names(library).count == 8 }
        #expect(library.days.map(\.id) == ["2026-12-23", "2026-12-24"] && names(library).last == "Apples_0003")
    }

    /// While nothing else is going on, the library gets ready for its first opening. Photos are opened only when it is.
    @Test func looksAheadWithoutOpeningAPhoto() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 1...3 { try write("2026.12.24 Apples/Apples_000\(index).jpg", taken: "2026:12:24 11:00:0\(index)") }
        let library = LibraryModel(shoots: ShootBook(), marks: marks, loader: PhotoLoader(), only: root)
        library.lookAhead()
        try await until { library.hasLooked && library.shelves.count == 1 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(names(library).count == 3 && library.cameras.isEmpty && !library.isOpen)
        library.isOpen = true
        try await until { library.cameras == ["Canon EOS R5"] }
    }

    @Test func standsByDayAndThenByShoot() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library()
        try write("2026.12.24 Plums/Plums_0001.jpg", taken: "2026:12:24 15:00:00")
        library.refresh()
        try await until { library.shelves.count == 3 }
        #expect(library.days.map { $0.shelves.map(\.title) } == [["Plums", "Apples"], ["Pears"]], "The shoot with the newest photo first")
        #expect(library.shelves.map(\.start) == [0, 1, 4])
    }

    /// Uses the folder for shoots that all tests share, so it looks only at folders of its own.
    @Test func opensAnyFolderAndMovesItWithItsMarks() async throws {
        let name = "Trip \(UUID().uuidString.prefix(8))", old = root.appendingPathComponent(name, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 1...3 { try write("\(name)/IMG_\(index).jpg", taken: "2026:12:20 10:0\(index):00") }
        try write("\(name)/Second day/IMG_4.jpg", taken: "2026:12:21 10:00:00")
        let undo = UndoManager()
        marks.undo = undo
        let library = LibraryModel(shoots: ShootBook(), marks: marks, loader: PhotoLoader())
        library.describer.reasonToWait = { "A test" }
        library.add([old])
        try await until { library.count == 4 }
        let shown = try #require(library.extraRoots.last)
        defer { library.removeFolder(shown) }
        #expect(library.isOpen && library.source == .shoot(shown) && library.title == name && library.sets == ["Second day"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: old.path).count == 4, "Nothing is written into it")

        let second = try #require(library.shelves.flatMap(\.items).first { $0.name == "IMG_2" })
        library.select([second.id])
        library.run(.stars(4))
        await library.askToMove([ShootFolder(folder: shown)])
        var moves = try #require(library.toMove)
        #expect(moves.place(of: moves.items[0]).lastPathComponent == "2026.12.20 \(name)" && moves.items[0].photos == 4 && moves.staying.isEmpty)
        #expect(moves.problem(with: moves.items[0]) == nil)
        moves.items[0].name = " "
        #expect(moves.problem(with: moves.items[0]) != nil)
        moves.items[0].name = name + " B"
        let new = moves.place(of: moves.items[0])
        defer { try? FileManager.default.removeItem(at: new) }
        library.move(moves)
        let hasArrived = { library.shoots.contains { $0.title == name + " B" && $0.day == "2026-12-20" } }
        try await until { library.mover.report != nil && hasArrived() && library.shelves.flatMap(\.items).first?.id.path.contains(name + " B") == true }
        #expect(library.count == 4 && library.title == name + " B")
        #expect(library.mover.report?.problems == [] && !FileManager.default.fileExists(atPath: old.path) && !library.extraRoots.contains(shown))
        let moved = try #require(library.shelves.flatMap(\.items).first { $0.name == "IMG_2" })
        #expect(marks[moved.id].stars == 4 && marks[second.id].isEmpty)

        undo.undo()
        try await until { library.mover.report?.isUndo == true && !hasArrived() && library.shelves.flatMap(\.items).first?.id.path.contains(name + " B") == false }
        #expect(library.count == 4 && library.title == name)
        #expect(marks[second.id].stars == 4 && FileManager.default.fileExists(atPath: old.path) && !FileManager.default.fileExists(atPath: new.path))
        #expect(library.extraRoots.contains(shown))

        // Again, and back while something else has the old name. That can be tried once more.
        undo.redo()
        try await until { !library.isMoving && library.source == .shoot(library.shoots.first { $0.title == name + " B" }?.folder ?? old) }
        #expect(!FileManager.default.fileExists(atPath: old.path) && marks[moved.id].stars == 4)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        undo.undo()
        try await until { !library.isMoving && library.mover.report?.problems.count == 1 }
        #expect(marks[moved.id].stars == 4 && FileManager.default.fileExists(atPath: new.path))
        try FileManager.default.removeItem(at: old)
        undo.undo()
        try await until { !library.isMoving && library.source == .shoot(shown) }
        #expect(marks[second.id].stars == 4 && FileManager.default.fileExists(atPath: old.path))
    }

    @Test func aFolderOfShootsShowsAllOfThem() async throws {
        let folder = root.appendingPathComponent("Old \(UUID().uuidString.prefix(8))", isDirectory: true), name = folder.lastPathComponent
        defer { try? FileManager.default.removeItem(at: root) }
        for path in ["2026.12.20 Cups/a.jpg", "2026.12.21 Bread/b.jpg", "2026.12.21 Bread/c.jpg", "loose.jpg"] { try write("\(name)/\(path)", taken: "2026:12:21 10:00:00") }
        let library = LibraryModel(shoots: ShootBook(), marks: marks, loader: PhotoLoader())
        library.describer.reasonToWait = { "A test" }
        library.add([folder])
        try await until { library.count == 4 }
        let shown = try #require(library.extraRoots.last)
        #expect(library.source == .folder(shown) && library.title == name && Set(library.shelves.map(\.title)) == ["Cups", "Bread", name])
        #expect(library.shoots(in: shown).count == 3 && library.shoots(in: shown).allSatisfy(library.isAdded))

        // Renamed in the Finder. Choosing it again notices.
        try FileManager.default.moveItem(at: folder, to: root.appendingPathComponent("Elsewhere"))
        library.source = .all
        library.source = .folder(shown)
        try await until { library.count == 0 }
        library.removeFolder(shown)
        #expect(library.source == .all && !library.extraRoots.contains(shown))
    }

    @Test func leavesFoldersThatMustNotMove() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("Shoots"), trip = root.appendingPathComponent("Trip")
        for folder in [home, trip] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        func reason(_ folder: URL, current: URL? = nil) -> String? { FolderMoves.reasonToStay(folder, root: home, current: current) }
        #expect(reason(trip) == nil && reason(root) != nil && reason(home) != nil && reason(trip, current: trip) != nil)
        #expect(reason(FileManager.default.homeDirectoryForCurrentUser) != nil && reason(URL(fileURLWithPath: "/")) != nil)
        // A name that is taken gets a number, and is never written into.
        var moves = FolderMoves(root: home)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("2026.12.20 Trip"), withIntermediateDirectories: true)
        moves.add(ShootFolder(folder: trip), day: "2026-12-20", photos: 1)
        #expect(moves.items[0].name == "Trip 2")
        moves.items[0].name = "Trip"
        #expect(moves.problem(with: moves.items[0]) != nil)
    }

    @Test func searchesAndFilters() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library()
        library.filter.text = "pears"
        try await until { names(library).count == 5 }
        library.filter = PhotoFilter()
        try await until { names(library).count == 8 }
        library.select([library.shelves[0].items[1].id])
        library.run(.flag(.pick))
        library.source = .picks
        try await until { names(library) == ["Apples_0002"] }
        #expect(library.counts.picks == 1 && library.picks.count == 1)
    }

    @Test func marksManyAndCullsThem() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library()
        let first = library.shelves[0].items
        library.click(first[0].id, [])
        library.click(first[2].id, .shift)
        #expect(library.selection.count == 3)
        library.run(.stars(3))
        #expect(first.allSatisfy { marks[$0.id].stars == 3 })
        library.run(.stars(3))
        #expect(first.allSatisfy { marks[$0.id].isEmpty }, "All had it, so it goes away")
        library.cull()
        #expect(library.isCulling && library.desk.items.count == 3)
        library.desk.next(1)
        library.stopCulling()
        #expect(library.active != nil && library.desk.items.isEmpty)
    }

    @Test func movesThroughTheGrid() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library()
        let all = library.shelves.flatMap(\.items)
        library.click(all[0].id, [])
        // Two columns: three photos in the first shoot, five in the second.
        library.move(.down, columns: 2, extends: false)
        #expect(library.active == all[2].id)
        library.move(.down, columns: 2, extends: false)
        #expect(library.active == all[3].id)
        library.move(.right, columns: 2, extends: true)
        #expect(library.selection == [all[3].id, all[4].id])
        library.move(.up, columns: 2, extends: false)
        #expect(library.active == all[2].id, "The row above is shorter")
    }

    @Test func photosJoinWhileAnImportGoesOn() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library()
        let shoot = Shoot(name: "Plums", day: "2026-12-24", root: root)
        try write("2026.12.24 Plums/Plums_0001.jpg", taken: "2026:12:24 15:00:00")
        library.saved(shoot.folder.appendingPathComponent("Plums_0001.jpg"), into: shoot)
        library.cullLastImport()
        try await until { library.isCulling }
        #expect(library.desk.items.map(\.name) == ["Plums_0001"] && library.desk.current?.name == "Plums_0001")
        try write("2026.12.24 Plums/Plums_0002.jpg", taken: "2026:12:24 15:00:10")
        library.saved(shoot.folder.appendingPathComponent("Plums_0002.jpg"), into: shoot)
        try await until { library.desk.items.count == 2 }
        #expect(library.desk.current?.name == "Plums_0001", "The photo on screen stays")
        library.stopCulling()
        try await until { names(library) == ["Plums_0002", "Plums_0001"] }
    }

    @Test func pastesPhotosIntoAnotherShoot() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try await library(), board = NSPasteboard.withUniqueName(), undo = UndoManager()
        defer { board.releaseGlobally() }
        let apples = library.shelves[0].items, pears = library.shelves[1].items.map(\.id), shoot = try #require(library.shoots.first { $0.name == "Pears" })
        let photo = apples[0].id
        marks.set(PhotoMarks(stars: 4), for: photo)
        marks.adjust(PhotoAdjustment(exposure: 1), for: photo)
        marks.undo = undo
        library.putOnClipboard(Array(apples.prefix(2)), board)
        #expect(LibraryModel.holdsFiles(board))
        // It is not clear where they should go as long as all shoots show.
        library.paste(from: board)
        try await Task.sleep(for: .milliseconds(200))
        #expect(library.counts.all == 8 && library.copier.progress == nil)

        library.source = .shoot(shoot.folder)
        library.paste(from: board)
        try await until { library.selection.count == 2 }
        let copy = shoot.folder.appendingPathComponent(photo.lastPathComponent)
        #expect(marks[copy].stars == 4 && marks.adjustment(of: copy).exposure == 1)
        #expect(FileManager.default.fileExists(atPath: copy.path + ".jpg") && FileManager.default.fileExists(atPath: photo.path + ".jpg"))
        try await until { library.counts.all == 10 && library.copier.result?.copied == 2 }

        library.paste(from: board)
        try await until { library.copier.result?.known == 2 }
        #expect(library.copier.result?.files == [])

        undo.undo()
        try await until { library.counts.all == 8 }
        #expect(!FileManager.default.fileExists(atPath: copy.path + ".jpg") && marks[copy].isEmpty && marks[photo].stars == 4)
        #expect(FileManager.default.fileExists(atPath: photo.path + ".jpg") && pears.allSatisfy { FileManager.default.fileExists(atPath: $0.path + ".jpg") })
    }

    @Test func copyAndPasteComeAfterTheWindow() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        let clipboard = PhotoClipboard(), before = window.nextResponder
        clipboard.join(window)
        clipboard.join(window)
        #expect(window.nextResponder === clipboard && clipboard.nextResponder === before)
        #expect(clipboard.responds(to: #selector(NSText.copy(_:))) && clipboard.responds(to: #selector(NSText.paste(_:))))
        #expect(!clipboard.validateMenuItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")), "There is nothing to copy")
    }

    @Test func leavesPhotosAlone() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        func contents() throws -> [String: Date] {
            let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]))
            return Dictionary(uniqueKeysWithValues: files.compactMap { $0 as? URL }.map {
                ($0.path, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            })
        }
        let library = try await library()
        let before = try contents()
        library.selectAll()
        library.run(.flag(.reject))
        library.cull()
        library.desk.nextUnrated()
        library.stopCulling()
        library.refresh()
        try await until { library.counts.rejected == 8 }
        #expect(try contents() == before)
    }
}

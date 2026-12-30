import CameraSimulator
import Cameras
import Foundation
import ImageIO
import Library
import LiveTools
import Shoots
import Testing
@testable import Clickstop

/// Photos on their way out, and what a new user meets first.
@MainActor @Suite(.serialized) struct ExportTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func photo(_ name: String) throws -> PhotoRecord {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name).JPG")
        try DemoPicture.jpeg(width: 1200, phase: 0).write(to: file)
        return PhotoRecord(id: folder.appendingPathComponent(name), files: [file], size: 1, modified: Date())
    }

    private func facts(_ file: URL) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone())
    }

    /// The Mac writes the words in another order now and then, which made a second file of the same photo.
    @Test func theSamePhotoIsKnownWhateverTheOrderOfItsWords() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try photo("P_1").files[0]
        func made(_ caption: String, longEdge: Int = 600) throws -> Data {
            let notes = PhotoNotes(creator: "A Name", copyright: "© 2026 A Name", caption: caption, keywords: "fruit, still life")
            return try ExportPicture.jpeg(of: file, longEdge: longEdge, turn: .none, notes: notes)
        }
        let first = try made("Pears")
        #expect(try (0..<30).allSatisfy { _ in try ExportPicture.isSame(first, made("Pears")) })
        #expect(try !ExportPicture.isSame(first, made("Plums")) && !ExportPicture.isSame(first, made("Pears", longEdge: 500)))
    }

    @Test func aSmallerJPEGCarriesTheCopyright() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let pear = try photo("P_1"), original = try Data(contentsOf: pear.files[0])
        let target = folder.appendingPathComponent("Client", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let notes = PhotoNotes(creator: "A Name", copyright: "© 2026 A Name", caption: "Pears", keywords: "fruit, still life")
        let copier = PhotoCopier()
        copier.export([ExportedPhoto(record: pear, turn: .right, notes: notes)], longEdge: 600, to: target)
        try await until { copier.result != nil }
        let copy = target.appendingPathComponent("P_1.jpg"), all = try facts(copy)
        #expect(copier.result?.copied == 1 && all[kCGImagePropertyPixelWidth] as? Int == 400 && all[kCGImagePropertyPixelHeight] as? Int == 600, "Upright as on screen")
        let tiff = all[kCGImagePropertyTIFFDictionary] as? [CFString: Any], iptc = all[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFCopyright] as? String == "© 2026 A Name" && tiff?[kCGImagePropertyTIFFArtist] as? String == "A Name")
        #expect(iptc?[kCGImagePropertyIPTCCopyrightNotice] as? String == "© 2026 A Name" && iptc?[kCGImagePropertyIPTCKeywords] as? [String] == ["fruit", "still life"])
        #expect(try Data(contentsOf: pear.files[0]) == original)

        // Once more is nothing new, and another size stands beside it.
        copier.export([ExportedPhoto(record: pear, turn: .right, notes: notes)], longEdge: 600, to: target)
        try await until { copier.result?.known == 1 }
        copier.export([ExportedPhoto(record: pear, turn: .none, notes: notes)], longEdge: nil, to: target)
        try await until { copier.result?.copied == 1 }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).sorted() == ["P_1 2.jpg", "P_1.jpg"])
        #expect(try facts(target.appendingPathComponent("P_1 2.jpg"))[kCGImagePropertyPixelWidth] as? Int == 1200)
    }

    @Test func photosForSomeoneElseAreHandedOnAsFiles() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let copier = PhotoCopier(), target = try ShareDesk.makeFolder()
        defer { try? FileManager.default.removeItem(at: target) }
        var sent: [String]?
        let lost = PhotoRecord(id: folder.appendingPathComponent("P_9"), files: [folder.appendingPathComponent("P_9.JPG")], size: 1, modified: Date())
        copier.export([ExportedPhoto(record: try photo("P_1"), turn: .none, notes: PhotoNotes()), ExportedPhoto(record: lost, turn: .none, notes: PhotoNotes())],
                      longEdge: 500, to: target) { sent = $0.map(\.lastPathComponent) }
        try await until { sent != nil }
        #expect(sent == ["P_1.jpg"] && copier.progress == nil && copier.result?.failed == ["P_9"], "What is missing is said")
    }

    @Test func aNewPhotoIsLargeForAMoment() async throws {
        let model = ShootingModel()
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 900, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        try await until { model.isConnected && model.hasFrame }
        model.takePhoto(autofocus: false)
        try await until { model.lastPhotoImage != nil }
        #expect(model.glance == nil, "Only when the screen asks for it")

        model.showsNewPhotos = true
        try await until { !model.isShooting }
        model.takePhoto(autofocus: false)
        try await until { model.glance != nil }
        #expect(model.desk.current == nil && model.hasFrame, "The live view goes on")
        try await until { model.glance == nil }

        try await until { !model.isShooting }
        model.takePhoto(autofocus: false)
        try await until { model.glance != nil }
        try await until { !model.isShooting }
        model.takePhoto(autofocus: false)
        #expect(model.glance == nil, "The next shot does not wait for it")
        try await until { model.glance != nil }
        model.openGlance()
        #expect(model.glance == nil && model.desk.current != nil)

        // With any other drive mode the live view stays.
        model.closeReview()
        for drive in ["Continuous Low", "Timer 2 s"] {
            let value = try #require(model.camera.choices[.drive]?.first { $0.name == drive })
            model.set(.drive, to: value)
            try await until { model.value(of: .drive) == value && !model.camera.isSingle && !model.isShooting }
            let known = model.desk.items.count
            model.takePhoto(autofocus: false)
            try await until { model.desk.items.count > known }
            // Enough for its picture to open.
            try await Task.sleep(for: .milliseconds(500))
            #expect(model.glance == nil, "\(drive)")
        }
        await model.shutDown()
    }

    @Test func onlyNewUsersBeginWithFewControls() throws {
        let kept = ["screen", "shoots"].map { ($0, Storage.defaults.data(forKey: $0)) }
        defer { for (key, data) in kept { Storage.defaults.set(data, forKey: key) } }
        for (key, _) in kept { Storage.defaults.removeObject(forKey: key) }
        let new = ScreenSettings()
        #expect(new.choices.showsAllControls, "Nothing changes for anyone by itself")
        new.beginSimpleIfNew()
        #expect(new.shownDials == [.shutterSpeed, .aperture, .iso] && new.shownTiles.prefix(2) == [.quality, .focusMode] && new.shownTiles.count == 3)
        #expect(new.choices.dials == CameraSetting.standardDials && new.choices.tiles == CameraSetting.standardTiles, "Everything waits as it was")
        new.choices.showsAllControls = true
        #expect(new.shownDials == CameraSetting.standardDials && new.shownTiles == CameraSetting.standardTiles)

        // After a restart it stays with what was chosen.
        let later = ScreenSettings()
        later.beginSimpleIfNew()
        #expect(later.choices.showsAllControls && later.choices.beganSimple)
        // Someone from before has their shoots.
        Storage.defaults.removeObject(forKey: "screen")
        ShootBook().start(Shoot(name: "Pears", root: Storage.photos))
        let old = ScreenSettings()
        old.beginSimpleIfNew()
        #expect(old.choices.showsAllControls && !old.choices.beganSimple && old.choices.showsGuides)
    }

    @Test func arrowsGoThroughAChoiceAndEndAtItsLast() {
        typealias Choice = ArrowChoice<Int, Int>
        let all = ExportSheet.edges
        #expect(Choice.step(from: 2048, by: 1, in: all) == 3000 && Choice.step(from: 2048, by: -1, in: all) == 1500)
        #expect(Choice.step(from: 4096, by: 1, in: all) == 4096 && Choice.step(from: 1500, by: -1, in: all) == 1500)
        #expect(Choice.step(from: 7, by: 1, in: all) == 1500, "A size from another version")
    }

    @Test func aNameIsAskedForOnceThereIsACamera() {
        let kept = Storage.defaults.data(forKey: "shoots")
        defer { Storage.defaults.set(kept, forKey: "shoots") }
        Storage.defaults.removeObject(forKey: "shoots")
        let book = ShootBook()
        #expect(book.isDue && !book.isChoosing, "The window opens without a question")
        book.isChoosing = true
        book.isChoosing = false
        #expect(!book.isDue, "Skipped means skipped")
        book.start(Shoot(name: "Pears", root: Storage.photos))
        #expect(!ShootBook().isDue)
    }
}

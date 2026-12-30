import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Shoots
import Testing
@testable import Library

@Suite struct PhotoCopiesTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var target: URL { root.appendingPathComponent("To the client", isDirectory: true) }

    private func photo(_ name: String, in shoot: String = "Pears", _ files: [String: String]) throws -> PhotoRecord {
        let folder = root.appendingPathComponent(shoot, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = try files.sorted { $0.key < $1.key }.map { kind, content in
            let file = folder.appendingPathComponent("\(name).\(kind)")
            try Data(content.utf8).write(to: file)
            return file
        }
        return PhotoRecord(id: folder.appendingPathComponent(name), files: made.filter { $0.pathExtension != "xmp" }, size: 1, modified: Date())
    }

    private func names() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: target.path)) ?? []).sorted() }
    private func text(_ name: String) throws -> String { try String(contentsOf: target.appendingPathComponent(name), encoding: .utf8) }

    @Test func copiesOnceAndReplacesNothing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let copies = PhotoCopies(folder: target)
        let pear = try photo("P_1", ["CR3": "raw", "JPG": "jpeg"])
        var result = PhotoCopies.Result()
        copies.copy(pear, marks: PhotoMarks(flag: .pick, stars: 4, color: .red), into: &result)
        #expect(names() == ["P_1.CR3", "P_1.JPG", "P_1.xmp"] && result.copied == 1)
        let notes = try text("P_1.xmp")
        #expect(notes.contains(#"xmp:Rating="4""#) && notes.contains(#"xmp:Label="Red""#) && notes.contains(#"xmpDM:pick="1""#))
        copies.copy(pear, marks: PhotoMarks(), into: &result)
        #expect(result.known == 1 && result.copied == 1 && names().count == 3)
        // Another photo with the same name stands beside it.
        copies.copy(try photo("P_1", in: "Apples", ["CR3": "another raw", "JPG": "jpeg"]), marks: PhotoMarks(), into: &result)
        #expect(names() == ["P_1 2.CR3", "P_1 2.JPG", "P_1.CR3", "P_1.JPG", "P_1.xmp"])
        #expect(try text("P_1.CR3") == "raw" && text("P_1 2.CR3") == "another raw")
        #expect(result.summary == "2 photos copied, 1 was there already")
    }

    @Test func pastedFilesBecomePhotosAndSayWhereTheyWent() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let pear = try photo("P_1", ["CR3": "raw", "JPG": "jpeg", "xmp": "notes"]), plum = try photo("P_2", ["JPG": "plum"])
        let list = root.appendingPathComponent("list.txt")
        try Data("no photo".utf8).write(to: list)
        let photos = PhotoRecord.photos(from: [pear.files[1], list, plum.files[0], pear.files[0], pear.files[1], root, root.appendingPathComponent("gone.JPG")])
        #expect(photos.map(\.id) == [pear.id, plum.id] && photos.map(\.files.count) == [2, 1])

        let copies = PhotoCopies(folder: target, writesMarks: false)
        var result = PhotoCopies.Result()
        for photo in photos { copies.copy(photo, marks: PhotoMarks(flag: .pick), into: &result) }
        #expect(names() == ["P_1.CR3", "P_1.JPG", "P_1.xmp", "P_2.JPG"] && Set(result.files.map(\.lastPathComponent)) == Set(names()))
        #expect(result.arrived.mapValues(\.path) == [pear.id: target.path + "/P_1", plum.id: target.path + "/P_2"])
        #expect(try text("P_1.xmp") == "notes")

        var again = PhotoCopies.Result()
        copies.copy(pear, marks: PhotoMarks(), into: &again)
        copies.copy(try photo("P_2", in: "Apples", ["JPG": "another"]), marks: PhotoMarks(), into: &again)
        #expect(again.known == 1 && again.files.map(\.lastPathComponent) == ["P_2 2.JPG"] && again.arrived.values.map(\.lastPathComponent) == ["P_2 2"])
    }

    @Test func takesCaptionAndKeywordsAlong() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var result = PhotoCopies.Result()
        let copies = PhotoCopies(folder: target), words = PhotoDescription(caption: "Pears & <plums>", keywords: ["pear", "still life"])
        copies.copy(try photo("P_1", ["CR3": "raw"]), marks: PhotoMarks(stars: 2), words: words, into: &result)
        copies.copy(try photo("P_2", ["CR3": "raw 2"]), marks: PhotoMarks(), words: words, into: &result)
        copies.copy(try photo("P_3", ["CR3": "raw 3"]), marks: PhotoMarks(), words: PhotoDescription(caption: "", keywords: []), into: &result)
        #expect(names() == ["P_1.CR3", "P_1.xmp", "P_2.CR3", "P_2.xmp", "P_3.CR3"])
        for name in ["P_1.xmp", "P_2.xmp"] {
            let notes = try text(name)
            #expect(notes.contains("Pears &amp; &lt;plums&gt;</rdf:li>") && notes.contains("<rdf:li>still life</rdf:li>") && notes.contains(#"xmlns:dc="http://purl.org/dc/elements/1.1/""#))
            let parser = XMLParser(data: Data(notes.utf8))
            #expect(parser.parse(), "\(notes)")
        }
        #expect(try text("P_1.xmp").contains(#"xmp:Rating="2""#))
    }

    @Test func tellsPhotosOfEqualLengthApart() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var result = PhotoCopies.Result()
        let copies = PhotoCopies(folder: target)
        copies.copy(try photo("P_1", ["CR3": "pear"]), marks: PhotoMarks(), into: &result)
        copies.copy(try photo("P_1", in: "Plums", ["CR3": "plum"]), marks: PhotoMarks(), into: &result)
        #expect(result.copied == 2 && result.known == 0)
        #expect(try text("P_1.CR3") == "pear" && text("P_1 2.CR3") == "plum")
    }

    @Test func takesOnlyWhatIsAskedFor() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var result = PhotoCopies.Result()
        let copies = PhotoCopies(folder: target, files: .finished)
        copies.copy(try photo("P_1", ["CR3": "raw", "JPG": "jpeg"]), marks: PhotoMarks(stars: 1), subfolder: "2026.12.24 Pears", into: &result)
        copies.copy(try photo("P_2", ["CR3": "raw"]), marks: PhotoMarks(), into: &result)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.appendingPathComponent("2026.12.24 Pears").path) == ["P_1.JPG"])
        #expect(result.copied == 1 && result.missing == 1)
    }

    @Test func addsTheDrawing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var result = PhotoCopies.Result()
        let copies = PhotoCopies(folder: target), pear = try photo("P_1", ["CR3": "raw"])
        copies.copy(pear, marks: PhotoMarks(), drawn: { Data("arrow".utf8) }, into: &result)
        #expect(names() == ["P_1 drawing.jpg", "P_1.CR3"] && result.copied == 1 && result.newest.count == 2)
        // Once more, with the same drawing and with another one.
        copies.copy(pear, marks: PhotoMarks(), drawn: { Data("arrow".utf8) }, into: &result)
        #expect(names().count == 2 && result.known == 1)
        copies.copy(pear, marks: PhotoMarks(), drawn: { Data("circle".utf8) }, into: &result)
        #expect(names() == ["P_1 drawing 2.jpg", "P_1 drawing.jpg", "P_1.CR3"] && result.copied == 2)
        #expect(try text("P_1 drawing.jpg") == "arrow" && text("P_1 drawing 2.jpg") == "circle" && text("P_1.CR3") == "raw")
        copies.copy(pear, marks: PhotoMarks(), adjusted: { Data("brighter".utf8) }, into: &result)
        #expect(try String(contentsOf: copies.folder.appendingPathComponent("\(pear.name) adjusted.jpg"), encoding: .utf8) == "brighter")
        copies.copy(pear, marks: PhotoMarks(), drawn: { throw CocoaError(.fileReadCorruptFile) }, into: &result)
        #expect(result.failed == ["P_1"] && names().count == 4)
    }

    @Test func bringsNotesAlongAndSaysWhatFailed() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var result = PhotoCopies.Result()
        let copies = PhotoCopies(folder: target)
        copies.copy(try photo("P_1", ["CR3": "raw", "xmp": "from Lightroom"]), marks: PhotoMarks(stars: 5), into: &result)
        #expect(try text("P_1.xmp") == "from Lightroom")
        let gone = PhotoRecord(id: root.appendingPathComponent("Gone"), files: [root.appendingPathComponent("Gone.CR3")], size: 1, modified: Date())
        copies.copy(gone, marks: PhotoMarks(), into: &result)
        #expect(result.failed == ["Gone"] && names() == ["P_1.CR3", "P_1.xmp"], "No half file is left")
        #expect(PhotoMarks(flag: .reject).xmp().contains(#"xmp:Rating="-1""#))
    }
}

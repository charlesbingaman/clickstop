import Foundation
import Testing
@testable import Shoots

struct ShootsTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func shoot(_ name: String = "Winter still life", set: String = "Pears",
                       parts: [Shoot.NamePart] = [.shoot, .set], separatesRaw: Bool = false) -> Shoot {
        Shoot(name: name, set: set, day: "2026-12-24", root: root, nameParts: parts, separatesRaw: separatesRaw)
    }

    private func write(_ place: Place) throws {
        try FileManager.default.createDirectory(at: place.folder, withIntermediateDirectories: true)
        try Data().write(to: place.folder.appendingPathComponent(place.fileName))
    }

    private func path(_ place: Place) -> String {
        place.folder.appendingPathComponent(place.fileName).path.replacingOccurrences(of: root.path + "/", with: "")
    }

    @Test func filesPhotosByShootAndSet() {
        var numbers = PhotoNumbers()
        #expect(path(numbers.place(for: "IMG_0412.CR3", in: shoot(), camera: "Canon EOS R5"))
            == "2026/2026-12-24 Winter still life/Pears/Winter-still-life_Pears_0001.CR3")
        #expect(path(numbers.place(for: "IMG_0413.CR3", in: shoot(set: ""), camera: "Canon EOS R5"))
            == "2026/2026-12-24 Winter still life/Winter-still-life_0001.CR3")
        let all = shoot(parts: [.camera, .set, .date, .shoot])
        #expect(numbers.nextName(in: all, camera: "Canon EOS R5 C") == "20261224_Winter-still-life_Pears_R5C_0001")
        #expect(numbers.nextName(in: shoot(parts: []), camera: "") == "0001")
    }

    @Test func rawAndJPEGShareANumber() {
        var numbers = PhotoNumbers()
        let split = shoot(separatesRaw: true)
        let jpeg = numbers.place(for: "IMG_0001.JPG", in: split, camera: "R5")
        // The set changes while the RAW is still on its way.
        let raw = numbers.place(for: "IMG_0001.CR3", in: shoot(set: "Plums", separatesRaw: true), camera: "R5")
        #expect(jpeg.fileName == "Winter-still-life_Pears_0001.JPG" && raw.fileName == "Winter-still-life_Pears_0001.CR3")
        #expect(jpeg.folder.lastPathComponent == "JPEG" && raw.folder.lastPathComponent == "RAW")
        #expect(jpeg.folder.deletingLastPathComponent() == raw.folder.deletingLastPathComponent())
        // The same camera name again is a new photo.
        #expect(numbers.place(for: "IMG_0001.JPG", in: split, camera: "R5").fileName == "Winter-still-life_Pears_0002.JPG")
    }

    @Test func continuesAfterFilesAlreadyThere() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var before = PhotoNumbers()
        for name in ["A.JPG", "B.JPG", "C.JPG"] { try write(before.place(for: name, in: shoot(), camera: "")) }
        try write(Place(folder: shoot().setFolder, fileName: "Winter-still-life_Pears_0007-2.JPG", shoot: nil))
        try write(Place(folder: shoot().setFolder, fileName: "Winter-still-life_Pears_99 edit.JPG", shoot: nil))
        #expect(PhotoNumbers().nextNumber(in: shoot(), camera: "") == 8)
        #expect(PhotoNumbers().nextNumber(in: shoot(set: "Plums"), camera: "") == 1)
        // Without the set in the name, numbers run on through the whole shoot.
        var plain = PhotoNumbers()
        try write(plain.place(for: "D.JPG", in: shoot(parts: [.shoot]), camera: ""))
        #expect(PhotoNumbers().nextNumber(in: shoot(set: "Plums", parts: [.shoot]), camera: "") == 2)
    }

    @Test func namesAreSafe() {
        #expect(shoot("../a/b: c").title == "-a-b- c")
        #expect(shoot("  ").title == "Untitled shoot")
        #expect(shoot("..").title == "Untitled shoot")
        #expect(shoot("a\nb").folderTitle == "2026-12-24 a-b")
        #expect(shoot(set: "/").setFolder.deletingLastPathComponent().path == shoot().folder.path)
        #expect(Shoot.fileWord("Été à la plage, nº 2") == "Été-à-la-plage-nº-2")
        let long = shoot(String(repeating: "雪", count: 200), set: String(repeating: "é", count: 200), parts: Shoot.NamePart.allCases)
        #expect(long.folderTitle.utf8.count < 255 && long.prefix(camera: "Canon EOS R5").utf8.count < 240)
    }

    @Test func lightroomNotesWaitOnDisk() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = LightroomInbox(folder: root)
        #expect(inbox.waiting == 0 && !inbox.isPluginRunning())
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try inbox.add(photo: URL(fileURLWithPath: "/p/b.CR3"), to: shoot(), date: start.addingTimeInterval(0.01))
        try inbox.add(photo: URL(fileURLWithPath: "/p/a.JPG"), to: shoot(), date: start)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(try String(contentsOf: root.appendingPathComponent(names[0]), encoding: .utf8)
            == "photo=/p/a.JPG\nshoot=2026-12-24 Winter still life\nset=Pears\n")

        let failed = root.appendingPathComponent("failed")
        try FileManager.default.createDirectory(at: failed, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: root.appendingPathComponent(names[0]), to: failed.appendingPathComponent(names[0]))
        #expect(inbox.waiting == 1 && inbox.failed == 1)
        try inbox.retryFailed()
        #expect(inbox.waiting == 2 && inbox.failed == 0)

        let life = root.appendingPathComponent("plugin.txt")
        try "123".write(to: life, atomically: true, encoding: .utf8)
        #expect(inbox.isPluginRunning() && !inbox.isPluginRunning(at: Date().addingTimeInterval(60)))
        try "stopped".write(to: life, atomically: true, encoding: .utf8)
        #expect(!inbox.isPluginRunning())
    }
}

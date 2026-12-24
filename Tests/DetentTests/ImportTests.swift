import CameraSimulator
import Foundation
import Shoots
import Testing
@testable import CanonPTP
@testable import Detent

/// Imports from a simulated camera into a folder of its own.
@MainActor @Suite struct ImportTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    /// 2026-12-23 at midnight, by the camera's clock.
    private static let midnight = Date(timeIntervalSince1970: 1_797_984_000)

    /// A photo each minute from the given hour. Every photo has its own content and size.
    private static func photos(_ count: Int, from hour: Double, first: Int = 1, kinds: [String] = ["JPG"]) -> [SimulatedCamera.StoredFile] {
        (0..<count).flatMap { index in
            kinds.map { kind in
                let number = first + index
                return .init(name: String(format: "IMG_%04d.\(kind)", number), taken: midnight + hour * 3600 + Double(index) * 60,
                             data: Data(repeating: UInt8(number), count: 1000 + number * 10 + (kind == "CR3" ? 5000 : 0)))
            }
        }
    }

    private func importer(_ camera: SimulatedCamera) async throws -> (ImportModel, CameraSession) {
        let session = CameraSession(transport: camera)
        try await session.open()
        let importer = ImportModel(shoots: ShootBook(), lightroom: LightroomLink())
        importer.options = Shoot(name: "", root: root)
        // Another test, which runs at the same time, tries second copies.
        importer.secondRoot = nil
        importer.connect(session, camera: "Canon EOS R5", isDemo: true)
        try await until { importer.phase == .ready }
        return (importer, session)
    }

    private func camera(_ files: [SimulatedCamera.StoredFile]) async -> SimulatedCamera {
        let camera = SimulatedCamera(photo: Data([1]), frame: Data([2]))
        await camera.insertCard(files)
        return camera
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(condition())
    }

    /// Every file below the folder, also hidden ones, as "2026.12.23 Morning/Morning_0001.JPG".
    private func files() -> [String] {
        let all = FileManager.default.enumerator(atPath: root.path)?.compactMap { $0 as? String } ?? []
        return all.filter { !(($0 as NSString).pathExtension.isEmpty) && !$0.hasSuffix("Morning") && !$0.hasSuffix("Afternoon") }.sorted()
    }

    @Test func filesPhotosByDayAndTime() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8) + Self.photos(2, from: 14.5, first: 4)))
        #expect(importer.shoots.map(importer.suggestedName) == ["Morning", "Afternoon"] && importer.chosenCount == 5)
        importer.choices.names[importer.shoots[1].id] = "Harbor walk"
        importer.start()
        try await until { importer.phase == .ready }

        #expect(files() == ["2026.12.23 Harbor walk/Harbor-walk_0001.JPG", "2026.12.23 Harbor walk/Harbor-walk_0002.JPG",
                            "2026.12.23 Morning/Morning_0001.JPG", "2026.12.23 Morning/Morning_0002.JPG", "2026.12.23 Morning/Morning_0003.JPG"])
        let second = root.appendingPathComponent("2026.12.23 Morning/Morning_0002.JPG")
        #expect(try Data(contentsOf: second) == Data(repeating: 2, count: 1020))
        // Finder shows the camera's clock: one minute past eight.
        let dates = try second.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        for date in [dates.creationDate, dates.contentModificationDate] {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: try #require(date))
            #expect(parts == DateComponents(year: 2026, month: 12, day: 23, hour: 8, minute: 1))
        }
        #expect(importer.summary?.photos == 5 && importer.summary?.problems == [] && importer.summary?.left == 0)
        // The same photos are not offered twice.
        #expect(importer.chosenCount == 0 && importer.suggestedCount == 0 && !importer.shoots.contains(where: importer.isChosen))
    }

    @Test func neverReplacesAFile() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("2026.12.23 Morning")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: folder.appendingPathComponent("Morning_0001.JPG"))
        let (importer, _) = try await importer(camera(Self.photos(2, from: 8)))
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files().map { ($0 as NSString).lastPathComponent } == ["Morning_0001.JPG", "Morning_0002.JPG", "Morning_0003.JPG"])
        #expect(try Data(contentsOf: folder.appendingPathComponent("Morning_0001.JPG")) == Data("mine".utf8))

        // Choosing a copied shoot again is a wish for a second copy.
        importer.toggle(importer.shoots[0])
        #expect(importer.chosenCount == 2)
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files().count == 5)
    }

    @Test func goesOnAfterAStop() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = await camera(Self.photos(20, from: 8, kinds: ["CR3", "JPG"]))
        let (importer, _) = try await importer(camera)
        await camera.setReadDelay(.milliseconds(10))
        importer.start()
        // An odd number stops between a RAW and its JPEG.
        try await until { importer.progress.files >= 7 }
        importer.stop()
        try await until { importer.phase == .ready }
        let first = files()
        let summary = try #require(importer.summary)
        #expect(first.count >= 7 && first.count < 40 && summary.left == 40 - first.count && summary.problems == [])
        #expect(!first.contains { $0.hasSuffix(".partial") })

        importer.start()
        try await until { importer.phase == .ready }
        let expected = (1...20).flatMap { number in
            ["CR3", "JPG"].map { "2026.12.23 Morning/" + String(format: "Morning_%04d.\($0)", number) }
        }
        #expect(files() == expected)
        for number in 1...20 {
            for (kind, size) in [("CR3", 6000), ("JPG", 1000)] {
                let file = root.appendingPathComponent("2026.12.23 Morning").appendingPathComponent(String(format: "Morning_%04d.\(kind)", number))
                #expect(try Data(contentsOf: file) == Data(repeating: UInt8(number), count: size + number * 10))
            }
        }
        #expect(importer.chosenCount == 0)
    }

    @Test func stoppingWhileTheCameraIsBusyIsNotAProblem() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = await camera(Self.photos(6, from: 8))
        let (importer, _) = try await importer(camera)
        await camera.fail(CanonOperation.getPartialObject, with: Array(repeating: PTPResponse.deviceBusy, count: 10))
        importer.start()
        try await Task.sleep(for: .milliseconds(60))
        importer.stop()
        try await until { importer.phase == .ready }
        #expect(importer.summary?.problems == [] && importer.summary?.left == 6 && files() == [])
    }

    @Test func aResultBehindTheShootingScreenIsKept() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = await camera(Self.photos(4, from: 8))
        let (importer, _) = try await importer(camera)
        importer.isOpen = true
        try await until { importer.phase == .ready }
        await camera.setReadDelay(.milliseconds(20))
        await camera.fail(CanonOperation.getPartialObject, with: [0x2009])
        importer.start()
        importer.isOpen = false
        try await until { importer.phase == .ready }
        importer.isOpen = true
        #expect(importer.summary?.photos == 3 && importer.summary?.problems.count == 1)
        // What is left must not go to another folder than the rest.
        #expect(importer.options.root == root && importer.chosenCount == 1)
        importer.isOpen = false
        importer.isOpen = true
        #expect(importer.summary == nil)
    }

    @Test func splitsJoinsAndLeavesOut() async throws {
        let (importer, _) = try await importer(camera(Self.photos(6, from: 8) + Self.photos(4, from: 14.5, first: 7)))
        let day = importer.shoots[0].day
        importer.choices.names[importer.shoots[0].id] = "Market"
        importer.startShoot(at: importer.shoots[0].shots[2])
        #expect(importer.shoots.map(\.shots.count) == [2, 4, 4] && importer.partCount(of: day) == 3)
        #expect(importer.shoots.map { importer.target(of: $0).folderTitle } == ["2026.12.23 Market", "2026.12.23 Morning 2", "2026.12.23 Afternoon"])
        importer.setWhole(day, true)
        #expect(importer.isWhole(day) && importer.target(of: importer.shoots[0]).folderTitle == "2026.12.23 Market")
        importer.setWhole(day, false)
        #expect(importer.shoots.map(\.shots.count) == [6, 4])
        importer.join(importer.shoots[1])
        #expect(importer.shoots.map(\.shots.count) == [10])
        importer.toggle(importer.shoots[0].shots[4])
        #expect(importer.chosenCount == 9)
        importer.toggle(importer.shoots[0].shots[4])
        #expect(importer.chosenCount == 10)
    }

    @Test func goesOnByItselfWhenTheCameraIsBack() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = await camera(Self.photos(12, from: 8))
        let (importer, _) = try await importer(camera)
        importer.choices.names[importer.shoots[0].id] = "Market"
        importer.toggle(importer.shoots[0].shots[11])
        await camera.setReadDelay(.milliseconds(10))
        importer.start()
        try await until { importer.progress.files >= 3 }
        importer.disconnect()
        try await until { importer.phase == .noSource }
        #expect(importer.summary?.left ?? 0 > 0 && importer.summary?.problems.count == 1)

        let session = CameraSession(transport: camera)
        try await session.open()
        importer.connect(session, camera: "Canon EOS R5", isDemo: true)
        try await until { importer.summary?.left == 0 && importer.phase == .ready }
        #expect(files() == (1...11).map { "2026.12.23 Market/" + String(format: "Market_%04d.JPG", $0) })
    }

    @Test func copiesACardFolderToTwoPlaces() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let card = root.appendingPathComponent("card"), folder = card.appendingPathComponent("DCIM/100EOSR5")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 1...5 {
            try Data(repeating: UInt8(number), count: 5000 + number).write(to: folder.appendingPathComponent("IMG_000\(number).JPG"))
        }
        let importer = ImportModel(shoots: ShootBook(), lightroom: LightroomLink())
        importer.options = Shoot(name: "", root: root.appendingPathComponent("one"))
        importer.openFolder(card, isDemo: true)
        importer.options.root = root.appendingPathComponent("one")
        let second = root.appendingPathComponent("two")
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        importer.secondRoot = second
        defer { importer.secondRoot = nil }
        try await until { importer.phase == .ready }
        #expect(importer.chosenCount == 5 && importer.isSecondOnSameDrive)
        importer.start()
        try await until { importer.phase == .ready }
        #expect(importer.summary?.photos == 5 && importer.summary?.secondCopies == 5 && importer.summary?.isOnTwoDrives == false
            && importer.summary?.problems == [])
        let all = files()
        let names = all.filter { $0.hasPrefix("one/") }.map { String($0.dropFirst(4)) }
        #expect(names.count == 5 && all.filter { $0.hasPrefix("two/") }.map { String($0.dropFirst(4)) } == names)
        for name in names {
            let copy = try Data(contentsOf: root.appendingPathComponent("one/" + name))
            #expect(try Data(contentsOf: second.appendingPathComponent(name)) == copy)
            #expect(copy.count == 5000 + Int(copy[0]))
        }
        #expect(all.filter { $0.hasPrefix("card/") }.count == 5)
    }

    @Test func leavesOutARunAndTakesItBack() async throws {
        let (importer, _) = try await importer(camera(Self.photos(10, from: 8)))
        let undo = UndoManager()
        undo.groupsByEvent = false
        importer.undo = undo
        let shoot = importer.shoots[0]
        undo.beginUndoGrouping()
        importer.toggle(shoot.shots[2])
        undo.endUndoGrouping()
        undo.beginUndoGrouping()
        importer.toggle(Array(shoot.shots[2...6]))
        undo.endUndoGrouping()
        #expect(importer.chosenCount == 5)
        undo.undo()
        #expect(importer.chosenCount == 9)
        undo.redo()
        #expect(importer.chosenCount == 5 && importer.leftOut.count == 5)
        // All of them are out, so the next time takes them back in.
        importer.undo = nil
        importer.toggle(Array(shoot.shots[2...6]))
        #expect(importer.chosenCount == 10 && importer.leftOut.isEmpty)
    }

    @Test func leavingOutKeepsTheShootsAndUndoRestoresThem() async throws {
        let (importer, _) = try await importer(camera(Self.photos(10, from: 8)))
        let undo = UndoManager()
        undo.groupsByEvent = false
        importer.undo = undo
        func step(_ edit: () -> Void) { undo.beginUndoGrouping(); edit(); undo.endUndoGrouping() }
        let shots = importer.shoots[0].shots
        step { importer.startShoot(at: shots[6]) }
        step { importer.toggle(shots[1]) }
        #expect(importer.shoots.map(\.shots.count) == [6, 4] && importer.chosenCount == 9)
        // One of the two is out already. The check of the other one leaves both out.
        step { importer.leave(out: true, Array(shots[1...2])) }
        #expect(importer.shoots.map(\.shots.count) == [6, 4] && importer.leftOut == Array(shots[1...2]))
        undo.undo()
        #expect(importer.leftOut == [shots[1]])
        undo.undo()
        undo.undo()
        #expect(importer.shoots.map(\.shots.count) == [10] && importer.chosenCount == 10)
        undo.redo()
        #expect(importer.shoots.map(\.shots.count) == [6, 4])
    }

    @Test func undoKeepsANameTypedMeanwhileAndEndsWithAnImport() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8)))
        let undo = UndoManager()
        importer.undo = undo
        let shoot = importer.shoots[0]
        importer.toggle(shoot.shots[1])
        importer.choices.names[shoot.id] = "Market"
        undo.undo()
        #expect(importer.chosenCount == 3 && importer.choices.names[shoot.id] == "Market")
        undo.redo()
        #expect(importer.chosenCount == 2 && importer.choices.names[shoot.id] == "Market")
        importer.start()
        try await until { importer.phase == .ready }
        // Undo would otherwise tick photos that are copied by now, and the next Return copies them again.
        #expect(importer.summary?.photos == 2 && !undo.canUndo)
    }

    @Test func theDemoCardIsOffered() async throws {
        let model = ShootingModel()
        model.startDemo()
        try await until { model.importer.suggestedCount > 0 }
        #expect(model.importer.shoots.map(\.shots.count) == [14, 33, 26] && model.importer.movies == 1)
        #expect(model.importer.shoots.map(model.importer.isChosen) == [false, true, true])
        await model.shutDown()
    }
}

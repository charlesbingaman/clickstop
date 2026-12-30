import CameraSimulator
import Foundation
import Ingest
import Shoots
import Testing
@testable import CanonPTP
@testable import Clickstop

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

    private func importer(_ camera: any PTPTransport) async throws -> (ImportModel, CameraSession) {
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

    /// Every file below the folder, also hidden ones, as "2026.12.23 Morning/2026.12.23_Morning_0001.JPG".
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

        #expect(files() == ["2026.12.23 Harbor walk/2026.12.23_Harbor walk_0004.JPG", "2026.12.23 Harbor walk/2026.12.23_Harbor walk_0005.JPG",
                            "2026.12.23 Morning/2026.12.23_Morning_0001.JPG", "2026.12.23 Morning/2026.12.23_Morning_0002.JPG", "2026.12.23 Morning/2026.12.23_Morning_0003.JPG"])
        let second = root.appendingPathComponent("2026.12.23 Morning/2026.12.23_Morning_0002.JPG")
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
        try Data("mine".utf8).write(to: folder.appendingPathComponent("2026.12.23_Morning_0001.JPG"))
        let (importer, _) = try await importer(camera(Self.photos(2, from: 8)))
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files().map { ($0 as NSString).lastPathComponent } == ["2026.12.23_Morning_0001-2.JPG", "2026.12.23_Morning_0001.JPG", "2026.12.23_Morning_0002.JPG"])
        #expect(try Data(contentsOf: folder.appendingPathComponent("2026.12.23_Morning_0001.JPG")) == Data("mine".utf8))

        // Choosing a copied shoot again is a wish for a second copy.
        importer.toggle(importer.shoots[0])
        #expect(importer.chosenCount == 2)
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files().count == 5)
    }

    @Test func namesPutTogether() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let before = Storage.defaults.data(forKey: "shoots")
        let shoots = ShootBook()
        shoots.naming.file = NamePattern("{time} {counter}")
        shoots.naming.folder = NamePattern("{hours} {shoot} {camera}")
        // Nothing waits before this, so no other test starts with these names.
        Storage.defaults.set(before, forKey: "shoots")
        let importer = ImportModel(shoots: shoots, lightroom: LightroomLink())
        importer.options = Shoot(name: "", root: root)
        importer.secondRoot = nil
        let session = CameraSession(transport: await camera(Self.photos(2, from: 8, kinds: ["CR3", "JPG"])))
        try await session.open()
        importer.connect(session, camera: "Canon EOS R5", isDemo: true)
        try await until { importer.phase == .ready }
        importer.start()
        try await until { importer.phase == .ready }
        let folder = "2026.12.23 08 Morning EOS R5/"
        #expect(files() == ["08.00.00 0001.CR3", "08.00.00 0001.JPG", "08.01.00 0002.CR3", "08.01.00 0002.JPG"].map { folder + $0 })
        Storage.defaults.set(before, forKey: "shoots")
    }

    /// Someone who deletes the copies must not read that the photos are on the Mac.
    @Test func copiesThatAreGoneCanBeMadeAgain() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8, kinds: ["CR3", "JPG"])))
        importer.start()
        try await until { importer.phase == .ready }
        let all = files()
        #expect(all.count == 6 && importer.goneCount == 0 && importer.isOnMac(importer.shoots[0].shots[1]))
        for file in all where file.contains("0002") { try FileManager.default.removeItem(at: root.appendingPathComponent(file)) }
        importer.isOpen = false
        importer.isOpen = true
        try await until { importer.phase == .ready && importer.goneCount == 1 }
        #expect(!importer.isOnMac(importer.shoots[0].shots[1]) && importer.isOnMac(importer.shoots[0].shots[0]))
        #expect(importer.chosenCount == 0 && importer.suggestedCount == 0, "They may have been deleted on purpose")

        importer.toggle(importer.shoots[0])
        #expect(importer.chosenCount == 1, "Only what is missing is copied again")
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files() == all && importer.goneCount == 0)

        // Only the JPEG is gone. It belongs beside its RAW, under the same name.
        for file in all where file.hasSuffix("0003.JPG") { try FileManager.default.removeItem(at: root.appendingPathComponent(file)) }
        importer.isOpen = false
        importer.isOpen = true
        try await until { importer.phase == .ready && importer.goneCount == 1 }
        importer.toggle(importer.shoots[0])
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files() == all)
    }

    /// The JPEGs were copied while shooting, and the RAWs stayed on the card.
    @Test func aRawJoinsTheShootOfItsJPEG() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8, kinds: ["CR3", "JPG"])))
        let look = root.appendingPathComponent("2026.12.23 Pears/Look 1", isDirectory: true)
        try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
        for (index, shot) in importer.shoots[0].shots.prefix(2).enumerated() {
            let copy = look.appendingPathComponent("2026.12.23_Pears_000\(index + 1).JPG")
            try Data([1]).write(to: copy)
            for file in shot.files {
                if file.name.hasSuffix("JPG") { importer.remember(file.object, copy: copy) } else { importer.staysOnCard(file.object) }
            }
        }
        #expect(importer.rawsOnCard(of: importer.shoots[0]) == 2 && importer.leftOnCard.count == 2)
        #expect(importer.unlistedRaws == 0, "They are in the list already")
        #expect(importer.destinations.map(\.title) == ["2026.12.23 Pears", "2026.12.23 Morning"] && importer.destinations.map(\.count) == [2, 1])
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files() == ["2026.12.23 Morning/2026.12.23_Morning_0003.CR3", "2026.12.23 Morning/2026.12.23_Morning_0003.JPG"]
            + ["0001.CR3", "0001.JPG", "0002.CR3", "0002.JPG"].map { "2026.12.23 Pears/Look 1/2026.12.23_Pears_" + $0 })
        #expect(importer.summary?.folders.map(\.lastPathComponent).sorted() == ["2026.12.23 Morning", "2026.12.23 Pears"])
        #expect(importer.leftOnCard.isEmpty)
    }

    @Test func asksBeforeCopyingTwice() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        // Two in the morning, two in the afternoon.
        let (importer, _) = try await importer(camera(Self.photos(2, from: 8) + Self.photos(2, from: 14.5, first: 3)))
        #expect(importer.shoots.count == 2)
        importer.toggle(importer.shoots[1])
        importer.startOrAsk()
        #expect(!importer.asksAboutDuplicates, "All are new")
        try await until { importer.phase == .ready }
        let first = files()
        #expect(first.count == 2 && importer.duplicates.isEmpty)

        if !importer.isChosen(importer.shoots[0]) { importer.toggle(importer.shoots[0]) }
        if !importer.isChosen(importer.shoots[1]) { importer.toggle(importer.shoots[1]) }
        #expect(importer.duplicates.count == 2 && importer.chosenCount == 4)
        importer.startOrAsk()
        #expect(importer.asksAboutDuplicates && importer.phase == .ready && files() == first)
        #expect(importer.duplicateFolders == ["2026.12.23 Morning"])

        importer.asksAboutDuplicates = false
        importer.startWithoutDuplicates()
        try await until { importer.phase == .ready }
        #expect(files().count == 4 && importer.chosenCount == 0 && importer.duplicates.isEmpty)
    }

    /// Brought over with Finder, say, under another name.
    @Test func findsPhotosThatCameAnotherWay() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        func photo(_ time: String) -> Data {
            var tiff = Data([0x49, 0x49, 42, 0, 8, 0, 0, 0])
            for word: UInt16 in [1, 0x0132, 2, 20, 0, 26, 0, 0, 0] { tiff += Data([UInt8(word & 255), UInt8(word >> 8)]) }
            let exif = Data("Exif\0\0".utf8) + tiff + Data("2026:12:23 \(time)\0".utf8)
            return Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(exif.count + 2)]) + exif + Data([0xFF, 0xDA]) + Data(count: 900)
        }
        let files = [("08:00:00", 28_800.0), ("08:01:00", 28_860), ("08:02:00", 28_920)].enumerated().map { index, time in
            SimulatedCamera.StoredFile(name: "IMG_000\(index + 1).JPG", taken: Self.midnight + time.1, data: photo(time.0))
        }
        let other = root.appendingPathComponent("From Finder", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        // All three have the same size, so only the time tells them apart.
        try photo("08:01:00").write(to: other.appendingPathComponent("Pears.jpg"))
        let (importer, _) = try await importer(camera(files))
        let shots = importer.shoots[0].shots
        #expect(shots.map(importer.wasCopied) == [false, true, false] && importer.chosenCount == 2)
    }

    /// Selected for a new photo, which then arrives over the cable: Return must not copy the shoot again.
    @Test func aSelectionEndsWhenAllIsCopied() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(2, from: 8)))
        // Off and on again, so that it is selected by hand.
        importer.toggle(importer.shoots[0])
        importer.toggle(importer.shoots[0])
        #expect(importer.chosenCount == 2)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for shot in importer.shoots[0].shots {
            let copy = root.appendingPathComponent(shot.files[0].name)
            try Data([1]).write(to: copy)
            importer.remember(shot.files[0].object, copy: copy)
        }
        #expect(importer.chosenCount == 0 && importer.duplicates.isEmpty && !importer.canStart)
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
            ["CR3", "JPG"].map { "2026.12.23 Morning/" + String(format: "2026.12.23_Morning_%04d.\($0)", number) }
        }
        #expect(files() == expected)
        for number in 1...20 {
            for (kind, size) in [("CR3", 6000), ("JPG", 1000)] {
                let file = root.appendingPathComponent("2026.12.23 Morning").appendingPathComponent(String(format: "2026.12.23_Morning_%04d.\(kind)", number))
                #expect(try Data(contentsOf: file) == Data(repeating: UInt8(number), count: size + number * 10))
            }
        }
        #expect(importer.chosenCount == 0)
    }

    @Test func stoppingWhileTheCameraIsBusyIsNotAProblem() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = BusyCamera(camera: await camera(Self.photos(6, from: 8)))
        let (importer, _) = try await importer(camera)
        // Stop is pressed while the camera has been asked for a photo and has not said yet that it is busy.
        camera.isBusy.answer = {
            guard importer.phase == .copying else { return false }
            importer.stop()
            return true
        }
        importer.start()
        try await until { importer.phase == .ready }
        camera.isBusy.answer = { false }
        #expect(importer.summary?.problems == [])
        #expect(importer.summary?.left == 6)
        #expect(files() == [])
    }

    /// Says that it is busy, instead of sending a photo, for as long as the test wants.
    private struct BusyCamera: PTPTransport {
        @MainActor final class Answer { var answer: () -> Bool = { false } }

        let camera: SimulatedCamera
        let isBusy: Answer

        @MainActor init(camera: SimulatedCamera) { (self.camera, isBusy) = (camera, Answer()) }

        func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply {
            if operation == CanonOperation.getPartialObject, await isBusy.answer() { return PTPReply(code: PTPResponse.deviceBusy) }
            return try await camera.send(operation, parameters, payload: payload)
        }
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
        #expect(files() == (1...11).map { "2026.12.23 Market/" + String(format: "2026.12.23_Market_%04d.JPG", $0) })
    }

    @Test func copiesACardFolderToTwoPlaces() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let card = root.appendingPathComponent("card"), folder = card.appendingPathComponent("DCIM/100EOSR5")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 1...5 {
            try Data(repeating: UInt8(number), count: 5000 + number).write(to: folder.appendingPathComponent("IMG_000\(number).\(number == 5 ? "CR3" : "JPG")"))
        }
        let importer = ImportModel(shoots: ShootBook(), lightroom: LightroomLink())
        importer.options = Shoot(name: "", root: root.appendingPathComponent("one"))
        importer.openFolder(card, isDemo: true)
        importer.options.root = root.appendingPathComponent("one")
        importer.options.notes = PhotoNotes(creator: "A Name")
        let second = root.appendingPathComponent("two")
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        importer.secondRoot = second
        // Only for this importer, and not for the models of tests that run beside it.
        Storage.defaults.removeObject(forKey: "importSecondRoot")
        defer { importer.secondRoot = nil }
        try await until { importer.phase == .ready }
        #expect(importer.chosenCount == 5 && importer.isSecondOnSameDrive)
        importer.start()
        try await until { importer.phase == .ready }
        #expect(importer.summary?.photos == 5 && importer.summary?.secondCopies == 5 && importer.summary?.isOnTwoDrives == false
            && importer.summary?.problems == [])
        let all = files()
        let names = all.filter { $0.hasPrefix("one/") }.map { String($0.dropFirst(4)) }
        // The RAW has its notes beside it, in both places.
        #expect(names.filter { $0.hasSuffix(".xmp") }.count == 1)
        #expect(names.count == 6 && all.filter { $0.hasPrefix("two/") }.map { String($0.dropFirst(4)) } == names)
        for name in names {
            let copy = try Data(contentsOf: root.appendingPathComponent("one/" + name))
            #expect(try Data(contentsOf: second.appendingPathComponent(name)) == copy)
            if name.hasSuffix(".xmp") { continue }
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

    @Test func saysWhatIsStillOnlyOnTheCard() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8) + Self.photos(4, from: 14.5, first: 4)))
        let (morning, afternoon) = (importer.shoots[0], importer.shoots[1])
        importer.toggle(afternoon)
        #expect(importer.uncopiedCount == 7 && importer.chosenCount == 3 && importer.forgotten == afternoon.shots)
        importer.toggle(morning.shots[0])
        // Leaving a photo out does not make the number smaller.
        #expect(importer.uncopiedCount == 7 && importer.chosenCount == 2)
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        // They were taken after the newest copy, so they are suggested for the next import.
        #expect(importer.uncopiedCount == 5 && importer.remaining == afternoon.shots && importer.chosenCount == 4)
        importer.toggle(afternoon)
        #expect(importer.remaining == afternoon.shots && importer.forgotten == afternoon.shots)
        importer.chooseForgotten()
        #expect(importer.chosenCount == 4 && importer.forgotten.isEmpty)
    }

    @Test func photosLeftOutInAShootThatWasNotChosenAreNotForgotten() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8) + Self.photos(4, from: 14.5, first: 4)))
        let morning = importer.shoots[0]
        // One photo alone leaves the others out, and then the whole shoot is not wanted after all.
        importer.toggle(morning)
        importer.toggle(morning.shots[0])
        importer.toggle(morning)
        importer.cull.marks.set([importer.cull.address(of: morning.shots[2]): PhotoMarks(flag: .reject)], name: "Reject")
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        #expect(importer.uncopiedCount == 3 && importer.summary?.leftOut == [] && importer.remaining == morning.shots)
        #expect(importer.forgotten == Array(morning.shots[0...1]))
        importer.chooseForgotten()
        #expect(importer.chosenCount == 2 && importer.forgotten.isEmpty)
    }

    @Test func moviesThatAreTurnedOffStillCountAsNotCopied() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let movie = SimulatedCamera.StoredFile(name: "MVI_0003.MP4", taken: Self.midnight + 8 * 3600 + 300, data: Data(repeating: 3, count: 3000))
        let (importer, _) = try await importer(camera(Self.photos(2, from: 8) + [movie]))
        importer.toggle(importer.shoots[0].shots[2])
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        // The choice is kept for all, so it is changed back before another test has its turn.
        importer.includesMovies = false
        #expect(importer.shoots[0].shots.count == 2 && importer.allCount == 3 && importer.uncopiedCount == 1)
        importer.includesMovies = true
        #expect(importer.allCount == 3 && importer.uncopiedCount == 1)
    }

    @Test func onePhotoOfAShootThatIsNotChosenComesAlone() async throws {
        let (importer, _) = try await importer(camera(Self.photos(5, from: 8)))
        let shoot = importer.shoots[0]
        importer.toggle(shoot)
        #expect(importer.chosenCount == 0 && !importer.isIncluded(shoot.shots[2], in: shoot))
        importer.toggle(shoot.shots[2])
        #expect(importer.chosenCount == 1 && importer.isIncluded(shoot.shots[2], in: shoot) && importer.leftOut.count == 4)
        importer.toggle(shoot.shots[3])
        #expect(importer.chosenCount == 2)
        importer.toggle(Array(shoot.shots[2...3]))
        #expect(importer.chosenCount == 0)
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

    @Test func marksOnTheCardLeaveOutPhotosAndFollowTheCopies() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera(Self.photos(4, from: 8, kinds: ["CR3", "JPG"])))
        var given: [String: PhotoMarks] = [:]
        importer.onMarked = { marks, _, copy in given[copy.lastPathComponent] = marks }
        let shots = importer.shoots[0].shots, cull = importer.cull
        let photos = shots.map(cull.address)
        cull.open(shots, at: shots[0], from: try #require(importer.source).photos)
        #expect(cull.current == shots[0].id && cull.desk.items.map(\.name) == ["IMG_0001", "IMG_0002", "IMG_0003", "IMG_0004"])
        cull.marks.set([photos[0]: PhotoMarks(flag: .reject), photos[1]: PhotoMarks(flag: .reject)], name: "Reject")
        #expect(importer.chosenCount == 2)
        cull.marks.set([photos[1]: PhotoMarks(stars: 4)], name: "Rate")
        #expect(importer.chosenCount == 3)
        // Left out by hand, a photo does not come back for a star.
        importer.toggle(shots[3])
        cull.marks.set([photos[3]: PhotoMarks(stars: 1)], name: "Rate")
        #expect(importer.chosenCount == 2)
        cull.close()
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        #expect(importer.summary?.photos == 2 && importer.summary?.leftOut.count == 2)
        #expect(given.count == 2 && given.values.allSatisfy { $0 == PhotoMarks(stars: 4) })
        // Marks that are given after the copy was made go to it as well.
        cull.marks.set([photos[2]: PhotoMarks(flag: .pick)], name: "Pick")
        #expect(given.count == 4)
    }

    @Test func aRejectDuringAnImportCountsAfterAStop() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = await camera(Self.photos(20, from: 8))
        let (importer, _) = try await importer(camera)
        var given: [String: PhotoMarks] = [:]
        importer.onMarked = { marks, _, copy in given[copy.lastPathComponent] = marks }
        await camera.setReadDelay(.milliseconds(10))
        let shots = importer.shoots[0].shots, cull = importer.cull
        cull.open(shots, at: shots[0], from: try #require(importer.source).photos)
        cull.marks.set([cull.address(of: shots[18]): PhotoMarks(flag: .reject)], name: "Reject")
        #expect(importer.chosenCount == 19)
        importer.start()
        try await until { importer.progress.files >= 4 }
        // One that is copied, one that is still on the card, and one that is wanted after all.
        cull.marks.set([cull.address(of: shots[0]): PhotoMarks(stars: 5), cull.address(of: shots[19]): PhotoMarks(flag: .reject),
                        cull.address(of: shots[18]): PhotoMarks()], name: "Mark")
        #expect(given == ["2026.12.23_Morning_0001.JPG": PhotoMarks(stars: 5)])
        importer.stop()
        try await until { importer.phase == .ready }
        #expect(importer.leftOut == [shots[19]])
        importer.start()
        try await until { importer.phase == .ready }
        #expect(files().count == 19 && importer.leftOut == [shots[19]] && importer.chosenCount == 0)
    }

    @Test func starsFromTheCameraGoToTheCopies() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        func photo(_ number: Int, _ stars: Int) -> SimulatedCamera.StoredFile {
            let notes = Data("http://ns.adobe.com/xap/1.0/\0<rdf:Description xmp:Rating=\"\(stars)\"/>".utf8)
            let data = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(notes.count + 2)]) + notes + Data([0xFF, 0xDA]) + Data(repeating: UInt8(number), count: 900 + number)
            return .init(name: "IMG_000\(number).JPG", taken: Self.midnight + 36_000 + Double(number), data: data)
        }
        let (importer, _) = try await importer(camera([photo(1, 0), photo(2, 3), photo(3, 5), photo(4, 1)]))
        var given: [Int] = []
        importer.onMarked = { marks, _, _ in given.append(marks.stars) }
        let shots = importer.shoots[0].shots
        // Over a cable nobody looks for them without being asked.
        #expect(importer.rated.isEmpty && importer.canFindStars)
        importer.cull.marks.set([importer.cull.address(of: shots[1]): PhotoMarks(stars: 4)], name: "Rate")
        importer.findStars()
        try await until { importer.starsToFind == 0 }
        #expect(importer.rated == Array(shots[1...3]) && !importer.canFindStars)
        // What was given here counts more than what the camera says.
        #expect(shots.map { importer.cull.marks(of: $0).stars } == [0, 4, 5, 1])
        importer.keepOnlyRated()
        #expect(importer.chosenCount == 3)
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        #expect(given.sorted() == [1, 4, 5])
    }

    private static func rated(_ number: Int, _ stars: Int, hour: Double = 10) -> SimulatedCamera.StoredFile {
        let notes = Data("http://ns.adobe.com/xap/1.0/\0<rdf:Description xmp:Rating=\"\(stars)\"/>".utf8)
        let data = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(notes.count + 2)]) + notes + Data([0xFF, 0xDA]) + Data(count: 900)
        return .init(name: String(format: "IMG_%04d.JPG", number), taken: midnight + hour * 3600 + Double(number), data: data)
    }

    /// Otherwise "Keep Only These" would leave out photos with stars that nobody has seen yet.
    @Test func starsAreLookedForAgainAfterAnImport() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera((1...90).map { Self.rated($0, 3) } + [Self.rated(91, 5, hour: 15)]))
        let shoots = importer.shoots
        importer.toggle(shoots[0].day == shoots[1].day && shoots[0].shots.count == 90 ? shoots[0] : shoots[1])
        #expect(importer.chosenCount == 1)
        importer.findStars()
        importer.start()
        #expect(importer.starsToFind == 0)
        try await until { importer.phase == .ready && importer.summary != nil && importer.rated.count == 90 }
        #expect(importer.starsToFind == 0 && !importer.canFindStars)
    }

    @Test func starsThatWereTakenAwayStayAway() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (importer, _) = try await importer(camera([Self.rated(1, 3), Self.rated(2, 0)]))
        var given: [Int] = []
        importer.onMarked = { marks, _, _ in given.append(marks.stars) }
        #expect(!importer.hasNoStars)
        importer.findStars()
        try await until { importer.starsToFind == 0 }
        #expect(importer.rated.count == 1 && !importer.hasNoStars)
        importer.cull.marks.set([importer.cull.address(of: importer.rated[0]): PhotoMarks()], name: "Rate")
        #expect(importer.rated.isEmpty && importer.hasNoStars && !importer.canFindStars)
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        // The copy is told, because the file still says 3.
        #expect(given == [0])
    }

    @Test func starsComeAlongWithoutBeingLookedFor() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = Data("http://ns.adobe.com/xap/1.0/\0<rdf:Description xmp:Rating=\"3\"/>".utf8)
        let data = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(notes.count + 2)]) + notes + Data([0xFF, 0xDA]) + Data(count: 900)
        let (importer, _) = try await importer(camera([.init(name: "IMG_0001.JPG", taken: Self.midnight + 36_000, data: data)]))
        var given: [Int] = []
        importer.onMarked = { marks, _, _ in given.append(marks.stars) }
        importer.start()
        try await until { importer.phase == .ready && importer.summary != nil }
        #expect(given == [3])
    }

    @Test func keepsOnlyThePicks() async throws {
        let (importer, _) = try await importer(camera(Self.photos(3, from: 8) + Self.photos(2, from: 14.5, first: 4)))
        let shots = importer.shoots.flatMap(\.shots), cull = importer.cull
        importer.keepOnlyPicks()
        #expect(importer.chosenCount == 5)
        cull.open(shots, at: shots[0], from: try #require(importer.source).photos)
        cull.marks.set([cull.address(of: shots[1]): PhotoMarks(flag: .pick), cull.address(of: shots[4]): PhotoMarks(flag: .pick)], name: "Pick")
        importer.keepOnlyPicks()
        #expect(importer.chosenCount == 2 && importer.choices.excluded == [shots[0].id, shots[2].id, shots[3].id])
        cull.marks.set([cull.address(of: shots[2]): PhotoMarks(flag: .pick)], name: "Pick")
        #expect(importer.chosenCount == 3)
    }

    @Test func photosOfTwoCardsKeepTheirOwnMarks() {
        let cull = CardCull()
        func shot(_ size: Int) -> CardShot {
            let object = CameraObject(handle: 1, format: 0xB108, size: size, name: "IMG_0001.CR3", isHeldForHost: false)
            return CardShot.shots(from: [CardFile(object: object, taken: Self.midnight)])[0]
        }
        cull.marks.set([cull.address(of: shot(10)): PhotoMarks(flag: .reject)], name: "Reject")
        #expect(cull.marks(of: shot(11)).isEmpty && cull.marks(of: shot(10)).flag == .reject)
        #expect(cull.address(of: shot(10)).lastPathComponent == cull.address(of: shot(11)).lastPathComponent)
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

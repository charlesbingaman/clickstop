import AppKit
import AVFoundation
import Cameras
import CameraSimulator
import Foundation
import Library
import Shoots
import Testing
@testable import Clickstop

/// A real drive of a few megabytes, from a disk image, that is filled to the last byte.
@MainActor
private final class SmallDrive {
    let root: URL
    private let image: URL
    private var filler: URL { root.appendingPathComponent(".filler") }

    init(megabytes: Int) throws {
        let name = "Small \(UUID().uuidString.prefix(8))", place = FileManager.default.temporaryDirectory
        image = place.appendingPathComponent(name + ".dmg")
        root = place.appendingPathComponent(name, isDirectory: true)
        try Self.run("create", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", name, image.path)
        // Not in the Finder, and in a place of its own.
        try Self.run("attach", "-nobrowse", "-mountpoint", root.path, image.path)
    }

    private static func run(_ words: String...) throws {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        tool.arguments = words
        (tool.standardOutput, tool.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        try tool.run()
        tool.waitUntilExit()
        guard tool.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// - Parameter leaving: how many bytes stay free, more or less.
    func fill(leaving: Int = 0) throws {
        FileManager.default.createFile(atPath: filler.path, contents: nil)
        let file = try FileHandle(forWritingTo: filler)
        for size in [65_536, 4096, 512] { while (try? file.write(contentsOf: Data(count: size))) != nil {} }
        try? file.truncate(atOffset: file.offset() - UInt64(leaving))
        try? file.synchronize()
        try file.close()
    }

    func makeRoom() throws { try FileManager.default.removeItem(at: filler) }

    func remove() {
        try? Self.run("detach", "-force", root.path)
        try? FileManager.default.removeItem(at: image)
        try? FileManager.default.removeItem(at: root)
    }

    var files: [String] {
        (FileManager.default.enumerator(atPath: root.path)?.compactMap { $0 as? String } ?? [])
            .filter { name in !name.hasPrefix(".") && !name.hasPrefix("HFS+") && (try? FileManager.default.attributesOfItem(atPath: root.path + "/" + name))?[.type] as? FileAttributeType == .typeRegular }
    }
}

@MainActor
@Suite(.serialized) struct FullDriveTests {
    private func until(_ what: Comment, _ isDone: () -> Bool) async throws {
        for _ in 0..<1000 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone(), what)
    }

    @Test func marksOutliveAFullDrive() throws {
        let drive = try SmallDrive(megabytes: 4)
        defer { drive.remove() }
        let file = drive.root.appendingPathComponent("marks.json")
        var store = MarkStore(file: file)
        var number = 0
        // Up to the end of a block, so that the next line fits only in part.
        while try number < 5 || (FileManager.default.attributesOfItem(atPath: drive.root.path + "/marks.journal")[.size] as? Int ?? 0) % 4096 < 4060 {
            number += 1
            try store.set(["/photo \(number)": PhotoMarks(stars: 3)])
        }
        try drive.fill()
        var refused = 0
        for lost in 1...5 { do { try store.set(["/lost \(lost)": PhotoMarks(stars: 5)]) } catch { refused += 1 } }
        #expect(refused > 0, "The drive has room after all")
        // What is there cannot be written anew now, and must stay.
        #expect(MarkStore(file: file).all == store.all)
        try drive.makeRoom()
        try store.set(["/after": PhotoMarks(stars: 4)])
        #expect(MarkStore(file: file).all == store.all && store["/after"].stars == 4)
    }

    /// As from a later version of the app. It is set aside before the file is written anew, and here nothing can be.
    @Test func marksThatCannotBeSetAsideAreNotWrittenOver() throws {
        let drive = try SmallDrive(megabytes: 4)
        defer { drive.remove() }
        let file = drive.root.appendingPathComponent("marks.json")
        let old = Data(("{\"/new\":\"unknown\"" + (0..<3000).map { ",\"/photo \($0)\":{\"stars\":3}" }.joined() + "}").utf8)
        try old.write(to: file)
        try drive.fill()
        var store = MarkStore(file: file)
        try drive.makeRoom()
        try store.set(["/after": PhotoMarks(stars: 4)])
        try store.tidy()
        #expect(try Data(contentsOf: file) == old)
        #expect(MarkStore(file: file)["/after"].stars == 4)
    }

    @Test func aPhotoThatFindsNoRoomComesLater() async throws {
        let drive = try SmallDrive(megabytes: 12)
        defer { drive.remove() }
        let size = 2_212_211, model = ShootingModel(), camera = SimulatedCamera(photo: Data(count: size), frame: DemoPicture.jpeg(width: 480, phase: 0))
        // The other tests would shoot into this one's folder.
        model.shoots.keepsNothing = true
        model.startDemo(with: camera)
        try await until("connected") { model.isConnected && model.hasFrame }
        model.startShoot(Shoot(name: "Full", root: drive.root))
        try drive.fill(leaving: 500_000)
        for count in 1...2 {
            try await until("ready") { !model.isShooting }
            model.takePhoto(autofocus: false)
            try await until("told") { model.notCopied.count == count }
        }
        #expect(model.problem?.contains("still on the memory card") == true)
        #expect(drive.files.isEmpty, "No half photo is left")
        try drive.makeRoom()
        model.copyAgain()
        try await until("copied") { model.photosNotSaved == 0 && drive.files.count == 2 }
        #expect(model.notCopied.isEmpty)
        await model.shutDown()
    }

    @Test func secondCopiesFollowOnceThereIsRoom() async throws {
        let drive = try SmallDrive(megabytes: 12)
        defer { drive.remove() }
        let first = FileManager.default.temporaryDirectory.appendingPathComponent("first \(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: first) }
        let book = ShootBook()
        book.keepsNothing = true
        let shoot = Shoot(name: "Pears", root: first)
        try FileManager.default.createDirectory(at: shoot.folder, withIntermediateDirectories: true)
        for number in 1...6 { try Data(repeating: UInt8(number), count: 1_000_000).write(to: shoot.folder.appendingPathComponent("P\(number).CR3")) }
        let importer = ImportModel(shoots: book, lightroom: LightroomLink()), copies = SecondCopies()
        importer.secondRoot = drive.root
        // Every model that another test makes now would read it from the settings, and put its photos on this drive too.
        Storage.defaults.removeObject(forKey: "importSecondRoot")
        defer { importer.secondRoot = nil }
        try drive.fill(leaving: 2_500_000)
        book.start(shoot)
        copies.start(importer, book)
        try await until("full") { copies.fault?.contains("full") == true }
        #expect(copies.left > 0 && copies.left < 6 && copies.left + drive.files.count == 6, "\(copies.left) wait, \(drive.files)")
        // Nobody has to do anything but make room.
        try drive.makeRoom()
        try await until("followed") { copies.left == 0 }
        #expect(drive.files.count == 6 && copies.fault == nil, "\(drive.files)")
        #expect(copies.hasBoth(ShootFiles.photos(in: shoot).flatMap { $0 }))
        await copies.finish()
    }

    @Test func aRecordingEndsWithWhatFits() async throws {
        let drive = try SmallDrive(megabytes: 12)
        defer { drive.remove() }
        let recorder = LiveRecorder()
        var faults = 0
        recorder.onFault = { faults += 1 }
        try drive.fill(leaving: 1_500_000)
        recorder.start(in: drive.root, as: "Live.mov", turnedBy: 0)
        var random = SystemRandomNumberGenerator()
        // Noise needs many bytes.
        let pictures = try (0..<6).map { _ in
            let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 960, pixelsHigh: 640, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            for place in 0..<image.bytesPerRow * 640 { image.bitmapData?[place] = UInt8.random(in: 0...255, using: &random) }
            return try #require(image.representation(using: .jpeg, properties: [.compressionFactor: 0.9]))
        }
        for frame in 0..<1500 where faults == 0 {
            recorder.add(pictures[frame % 6])
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(faults > 0, "It does not go on as if nothing were wrong")
        do {
            let (file, fault) = try #require(try await recorder.stop())
            #expect(fault != nil)
            #expect(try await AVURLAsset(url: file).load(.duration).seconds > 0)
            #expect(drive.files == ["Live.mov"])
        } catch { #expect(drive.files.isEmpty) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: drive.root.path).allSatisfy { !$0.hasSuffix(".partial") })
    }
}

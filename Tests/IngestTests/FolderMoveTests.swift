import Foundation
import Ingest
import Testing

@Suite struct FolderMoveTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var old: URL { root.appendingPathComponent("Trip", isDirectory: true) }
    private var new: URL { root.appendingPathComponent("Shoots/2026.12.20 Trip", isDirectory: true) }

    private func fill() throws {
        for (index, path) in ["IMG_1.CR3", "IMG_1.JPG", "Day 2/IMG_2.JPG", "Day 2/.notes", "Empty.txt", ".DS_Store"].enumerated() {
            let file = old.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: UInt8(index), count: path == "Empty.txt" ? 0 : 1000 + index).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: file.path)
        }
        try FileManager.default.createDirectory(at: old.appendingPathComponent("Nothing here"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: old.appendingPathComponent("Link").path, withDestinationPath: "IMG_1.JPG")
    }

    private func files(in folder: URL) -> [String] { (FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []).sorted() }

    @Test func givesAFolderItsNewPlace() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try fill()
        let before = files(in: old), move = FolderMove(from: old, to: new)
        #expect(move.staysOnDrive)
        try move.place(old)
        #expect(files(in: new) == before && !FolderMove.isTaken(old))
    }

    @Test func copiesAndChecksEveryFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try fill()
        let before = files(in: old), move = FolderMove(from: old, to: new)
        let copy = try move.copy { _ in }
        // Hidden until it is whole, and the original is as it was.
        #expect(copy.lastPathComponent.hasPrefix(".") && !FolderMove.isTaken(new) && files(in: old) == before)
        try move.place(copy)
        #expect(files(in: new) == before.filter { $0 != ".DS_Store" } && files(in: old) == before)
        for path in ["IMG_1.CR3", "Day 2/IMG_2.JPG", "Day 2/.notes", "Empty.txt"] {
            #expect(try Data(contentsOf: new.appendingPathComponent(path)) == Data(contentsOf: old.appendingPathComponent(path)))
            let date = try FileManager.default.attributesOfItem(atPath: new.appendingPathComponent(path).path)[.modificationDate] as? Date
            #expect(date == Date(timeIntervalSince1970: 1_700_000_000))
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: new.appendingPathComponent("Link").path) == "IMG_1.JPG")
    }

    @Test func neverWritesIntoAnotherFolder() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try fill()
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        let before = files(in: old), move = FolderMove(from: old, to: new)
        #expect(throws: FolderMove.Problem.taken) { try move.place(old) }
        #expect(throws: FolderMove.Problem.taken) { _ = try move.copy { _ in } }
        #expect(files(in: new).isEmpty && files(in: old) == before)
    }

    @Test func leavesNoHalfFolderBehind() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try fill()
        let before = files(in: old), extra = old.appendingPathComponent("New.jpg")
        // A photo that joins while the others are copied is not left out unnoticed.
        #expect(throws: FolderMove.Problem.changed) {
            _ = try FolderMove(from: old, to: new).copy { _ in try? Data([1]).write(to: extra) }
        }
        #expect(files(in: new.deletingLastPathComponent()).isEmpty && files(in: old) == (before + ["New.jpg"]).sorted())
    }

    #if os(macOS)
    /// A photo that is locked in the Finder stays locked, and must not keep a copy that failed from being taken away.
    @Test func copesWithLockedPhotos() throws {
        let locked = old.appendingPathComponent("IMG_1.CR3")
        defer {
            for place in [old, new] { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: place.appendingPathComponent("IMG_1.CR3").path) }
            try? FileManager.default.removeItem(at: root)
        }
        try fill()
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        let move = FolderMove(from: old, to: new), extra = old.appendingPathComponent("New.jpg")
        #expect(throws: FolderMove.Problem.changed) { _ = try move.copy { _ in try? Data([1]).write(to: extra) } }
        #expect(files(in: new.deletingLastPathComponent()).isEmpty)
        try move.place(try move.copy { _ in })
        #expect(try Data(contentsOf: new.appendingPathComponent("IMG_1.CR3")) == Data(contentsOf: locked))
    }
    #endif

    @Test func stopsWithoutATrace() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try fill()
        let move = FolderMove(from: old, to: new), before = files(in: old)
        let work = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try move.copy { _ in }
        }
        await #expect(throws: CancellationError.self) { _ = try await work.value }
        #expect(files(in: new.deletingLastPathComponent()).isEmpty && files(in: old) == before)
    }
}

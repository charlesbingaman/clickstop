import Foundation
import Testing
@testable import Shoots

/// Full drives, cut-off files and very many photos.
@Suite struct HardTimesTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hard times \(UUID())", isDirectory: true)
    private var journal: URL { folder.appendingPathComponent("marks.journal") }

    private func store() throws -> MarkStore {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return MarkStore(file: folder.appendingPathComponent("marks.json"))
    }

    /// On a full drive the start of a line can be written. The marks that follow once there is room must not hang on it.
    @Test func aMarkAfterACutLineIsKept() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var store = try store()
        try store.set(["/a": PhotoMarks(stars: 1)])
        let handle = try FileHandle(forWritingTo: journal)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"photo":"/lost","ma"#.utf8))
        try handle.close()
        try store.set(["/b": PhotoMarks(stars: 2)])
        try store.set(["/c": PhotoMarks(stars: 3)])
        let again = try self.store()
        #expect(["/a", "/b", "/c"].map { again[$0].stars } == [1, 2, 3])
    }

    @Test func aSmallFileIsWrittenWholeAndReplacesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("a.xmp")
        try Data("one".utf8).writeNew(to: file)
        #expect(throws: (any Error).self) { try Data("two".utf8).writeNew(to: file) }
        #expect(try Data(contentsOf: file) == Data("one".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["a.xmp"], "No half file is left")
    }

    @Test func filesWaitInOrderAndFailuresGoLast() {
        let root = URL(fileURLWithPath: "/shoots")
        let files = (0..<5).map { SecondQueue.File(url: root.appendingPathComponent("\($0).CR3"), root: root) }
        var queue = SecondQueue(files)
        queue.add([files[0], files[4]])
        #expect(queue.count == 5, "Each waits once")
        queue.parkFirst()
        queue.finishFirst()
        #expect(queue.first == files[2] && queue.files == [files[0], files[2], files[3], files[4]])
        for _ in 0..<3 { queue.finishFirst() }
        #expect(queue.first == nil && queue.count == 1 && !queue.isEmpty)
        // One that comes now does not wait for the one that failed, and one try later both are there.
        queue.add([files[1], files[0]])
        #expect(queue.first == files[1] && queue.count == 2)
        queue.retry()
        #expect(queue.first == files[0] && queue.files == [files[0], files[1]])
        queue.finishFirst()
        queue.finishFirst()
        #expect(queue.isEmpty && queue.files.isEmpty)
    }

    /// This took minutes when each file looked through all others.
    @Test func fiftyThousandFilesCanWait() {
        let root = URL(fileURLWithPath: "/shoots"), count = 50_000
        let files = (0..<count).map { SecondQueue.File(url: root.appendingPathComponent("\($0).CR3"), root: root) }
        var queue = SecondQueue()
        for file in files { queue.add([file]) }
        var done = 0
        while let file = queue.first {
            #expect(file == files[done])
            queue.finishFirst()
            done += 1
        }
        #expect(done == count && queue.isEmpty)
    }
}

import Foundation

/// Gives a file its name once it is complete and can be read. It is passed the file under a name for the time being.
public typealias PhotoNamer = @Sendable (URL) async -> String

/// Copies photos to the computer. A photo appears under its final name only once it is
/// complete and has been read back, and an existing file is never replaced.
public enum PhotoStore {
    public static func save(_ object: CameraObject, from camera: any RemoteCamera, in folder: URL,
                            as fileName: String, turn: @escaping @Sendable () async throws -> Void = {}) async throws -> URL {
        try await save(object, from: camera, in: folder, turn: turn) { _ in fileName }
    }

    /// - Parameter turn: waits between the parts of a long file until it may go on.
    public static func save(_ object: CameraObject, from camera: any RemoteCamera, in folder: URL,
                            turn: @escaping @Sendable () async throws -> Void = {}, namer: @escaping PhotoNamer) async throws -> URL {
        try await save(in: folder, namer: namer) { try await camera.download(object, turn: turn, receive: $0) }
    }

    /// - Parameter progress: is told how many more bytes have arrived.
    public static func save(_ file: CardFile, from source: any PhotoSource, in folder: URL, as fileName: String,
                            progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> URL {
        try await save(file, from: source, in: folder, progress: progress) { _ in fileName }
    }

    public static func save(_ file: CardFile, from source: any PhotoSource, in folder: URL,
                            progress: @escaping @Sendable (Int) -> Void = { _ in }, namer: @escaping PhotoNamer) async throws -> URL {
        try await save(in: folder, namer: namer) { receive in
            try await source.read(file) { part in
                try receive(part)
                progress(part.count)
            }
        }
    }

    /// Puts a copy of a file on another drive. Nothing is copied if it is there already.
    public static func duplicate(_ file: URL, in folder: URL) async throws -> URL {
        let there = folder.appendingPathComponent(file.lastPathComponent)
        let files = FileManager.default
        if files.fileExists(atPath: there.path), files.contentsEqual(atPath: file.path, andPath: there.path) { return there }
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let object = CameraObject(handle: 0, format: 0, size: size, name: file.lastPathComponent, isHeldForHost: false)
        let copy = try await save(CardFile(object: object, taken: .distantPast, url: file), from: CardFolder(root: folder),
                                  in: folder, as: file.lastPathComponent)
        let dates = try files.attributesOfItem(atPath: file.path).filter { [.creationDate, .modificationDate].contains($0.key) }
        try? files.setAttributes(dates, ofItemAtPath: copy.path)
        return copy
    }

    /// Takes away the unfinished files of an app that was forced to end. Only its own kind, and none that may still be written to.
    public static func clearLeftovers(in folder: URL, before: Date = Date(timeIntervalSinceNow: -86_400)) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(".") && name.hasSuffix(".partial") {
            guard UUID(uuidString: String(name.dropFirst().dropLast(8))) != nil else { continue }
            let file = folder.appendingPathComponent(name)
            guard let changed = (try? files.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date, changed < before else { continue }
            discard(file)
        }
    }

    /// Takes away an unfinished copy, also one of photos that are locked in the Finder. Only for what the app made itself.
    public static func discard(_ copy: URL) {
        let files = FileManager.default
        if (try? files.removeItem(at: copy)) != nil { return }
        let inside = files.enumerator(atPath: copy.path)?.compactMap { $0 as? String } ?? []
        for place in [copy.path] + inside.map({ copy.path + "/" + $0 }) { try? files.setAttributes([.immutable: false], ofItemAtPath: place) }
        try? files.removeItem(at: copy)
    }

    private static func save(in folder: URL, namer: PhotoNamer,
                             read: (@escaping @Sendable (Data) throws -> Void) async throws -> Void) async throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        try Data().write(to: partial, options: .withoutOverwriting)
        do {
            let writer = try Writer(partial)
            try await read { try writer.write($0) }
            try writer.finish()
            guard try Checksum.of(partial) == writer.checksum else { throw CopyError.damaged }
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }

        // Moving fails if the name is taken, so two downloads cannot claim the same one.
        let name = safeName(await namer(partial)) as NSString
        for attempt in 1...9999 {
            var candidate = name.deletingPathExtension + (attempt == 1 ? "" : "-\(attempt)")
            if !name.pathExtension.isEmpty { candidate += "." + name.pathExtension }
            let destination = folder.appendingPathComponent(candidate)
            if files.fileExists(atPath: destination.path) { continue }
            do {
                try files.moveItem(at: partial, to: destination)
                return destination
            } catch where files.fileExists(atPath: destination.path) {
                continue
            }
        }
        // The complete photo is left in place rather than deleted.
        throw CocoaError(.fileWriteFileExists)
    }

    /// Used by one copy at a time, from start to end.
    private final class Writer: @unchecked Sendable {
        private let handle: FileHandle
        private(set) var checksum = Checksum()

        init(_ file: URL) throws { handle = try FileHandle(forWritingTo: file) }

        func write(_ part: Data) throws {
            try handle.write(contentsOf: part)
            checksum.add(part)
        }

        func finish() throws {
            #if canImport(Darwin)
            // Also empties the drive's own memory, so that a power cut cannot take a photo that
            // was reported as copied. Not every network drive can do it.
            if fcntl(handle.fileDescriptor, F_FULLFSYNC) != 0 { try handle.synchronize() }
            #else
            try handle.synchronize()
            #endif
            try handle.close()
        }
    }

    package static func safeName(_ name: String) -> String {
        let cleaned = String(name.map { "/:\\\0".contains($0) ? "_" : $0 })
        return cleaned.hasPrefix(".") ? "_" + cleaned.dropFirst() : cleaned
    }
}

public enum CopyError: Error, LocalizedError {
    case damaged

    public var errorDescription: String? { "What was written to the disk differs from what was read. The disk may be faulty." }
}

/// Tells whether two streams of bytes are the same. It finds faults, not forgery, so it can be
/// far quicker than the reading itself.
package struct Checksum: Equatable {
    private var state: UInt64 = 0xCBF2_9CE4_8422_2325
    private var count = 0
    /// Bytes that do not fill a word yet, because parts can end anywhere.
    private var rest: [UInt8] = []

    package init() {}

    package mutating func add(_ data: Data) {
        count += data.count
        data.withUnsafeBytes { bytes in
            var offset = 0
            if !rest.isEmpty {
                offset = min(8 - rest.count, bytes.count)
                rest.append(contentsOf: bytes[..<offset])
                guard rest.count == 8 else { return }
                mix(rest.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) })
                rest.removeAll(keepingCapacity: true)
            }
            var state = self.state
            while offset + 8 <= bytes.count {
                state = Self.mixed(state, bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
                offset += 8
            }
            self.state = state
            rest.append(contentsOf: bytes[offset...])
        }
    }

    private mutating func mix(_ word: UInt64) { state = Self.mixed(state, word) }

    @inline(__always) private static func mixed(_ state: UInt64, _ word: UInt64) -> UInt64 {
        let next = (state ^ word) &* 0x9E37_79B9_7F4A_7C15
        return next ^ (next >> 32)
    }

    /// Reads a file from the disk itself, not from what the Mac still has in memory.
    package static func of(_ file: URL) throws -> Checksum {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        #if canImport(Darwin)
        // Without this, what was just written comes back from memory, even with F_NOCACHE.
        let size = Int(try handle.seekToEnd())
        try handle.seek(toOffset: 0)
        if size > 0, let map = mmap(nil, size, PROT_READ, MAP_SHARED, handle.fileDescriptor, 0), map != MAP_FAILED {
            msync(map, size, MS_SYNC | MS_INVALIDATE)
            munmap(map, size)
        }
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
        #endif
        var checksum = Checksum()
        while let part = try handle.read(upToCount: 1 << 23), !part.isEmpty { checksum.add(part) }
        return checksum
    }
}

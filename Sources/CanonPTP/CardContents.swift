import Cameras
import Foundation

/// Reading what is already on the memory card. Nothing here can change or delete a file.
extension CameraSession {
    /// The cable carries one thing at a time.
    public nonisolated var width: Int { 1 }
    public nonisolated var chunkSize: Int { Self.chunkSize }
    public nonisolated var isFast: Bool { false }

    public func bytes(of file: CardFile, from offset: Int, count: Int) async throws -> Data {
        guard let start = UInt32(exactly: offset) else { throw CameraError.shortTransfer(expected: file.size, received: offset) }
        let data = try await run(CanonOperation.getPartialObject, [file.id, start, UInt32(min(count, Self.chunkSize))], busyRetries: 20).data
        guard data.count <= count else { throw CameraError.malformedReply }
        return data
    }

    public func contents() async throws -> CardContents {
        var contents = CardContents()
        // With both slots recording, every file exists twice. Once is enough.
        var seen: Set<String> = []
        let storages = PTPList.u32(try await run(CardOperation.getStorageIDs, busyRetries: 40).data)
        // An empty slot has zero in its lower half.
        for storage in storages where storage & 0xFFFF != 0 {
            for file in try await files(on: storage) {
                if seen.insert("\(file.name)|\(file.size)|\(file.taken.timeIntervalSince1970)").inserted { contents.add(file) }
            }
        }
        contents.sort()
        return contents
    }

    /// The small picture the camera keeps for each photo, as a JPEG.
    public func thumbnail(of file: CardFile) async throws -> Data {
        try await run(CardOperation.getThumb, [file.id], busyRetries: 20).data
    }

    /// Which way up the camera was, as the number that photo files use (1 is upright). The
    /// small picture does not say it. Reads only the start of the file.
    public func orientation(of file: CardFile) async throws -> UInt32 {
        let start = try await run(CanonOperation.getPartialObject, [file.id, 0, UInt32(min(file.size, 1 << 17))], busyRetries: 20).data
        return PhotoHeader.orientation(in: start) ?? 1
    }

    private func files(on storage: UInt32) async throws -> [CardFile] {
        do {
            return try await filesByFolder(on: storage)
        } catch CameraError.refused, CameraError.malformedReply {
            // Some bodies do not hand over whole folders, so ask for one file at a time.
            return try await filesOneByOne(on: storage)
        }
    }

    /// Canon's own listing: one question for each folder, so thousands of photos take moments.
    private func filesByFolder(on storage: UInt32) async throws -> [CardFile] {
        var found: [CardFile] = []
        var folders: [UInt32] = [.max] // the top of the card
        var visited: Set<UInt32> = []
        while let folder = folders.popLast() {
            try Task.checkCancellation()
            let data = try await run(CardOperation.getFolder, [storage, folder, 0x0010_0000], busyRetries: 40).data
            for entry in try CardEntry.parse(data) where visited.insert(entry.handle).inserted {
                if entry.format != CameraObject.folderFormat {
                    found.append(entry.file)
                } else if folder != .max || entry.name.uppercased() == "DCIM" {
                    folders.append(entry.handle)
                }
            }
        }
        guard let first = found.first else { return [] }
        // This listing counts seconds without saying in which time zone. The slower question
        // gives the time as the camera shows it, so one file is enough to find the difference.
        let known = try await info(of: first.id)
        let quarter = 900.0
        let shift = ((known.file.taken.timeIntervalSince(first.taken)) / quarter).rounded() * quarter
        return found.map { CardFile(object: $0.object, taken: $0.taken.addingTimeInterval(shift)) }
    }

    private func filesOneByOne(on storage: UInt32) async throws -> [CardFile] {
        var found: [CardFile] = []
        for handle in PTPList.u32(try await run(CardOperation.getObjectHandles, [storage, 0, 0], busyRetries: 40).data) {
            try Task.checkCancellation()
            let entry = try await info(of: handle)
            if entry.format != CameraObject.folderFormat { found.append(entry.file) }
        }
        return found
    }

    private func info(of handle: UInt32) async throws -> CardEntry {
        let data = try await run(CardOperation.getObjectInfo, [handle], busyRetries: 20).data
        guard let entry = CardEntry(info: data, handle: handle) else { throw CameraError.malformedReply }
        return entry
    }
}

public enum CardOperation {
    public static let getStorageIDs: UInt16 = 0x1004
    public static let getObjectHandles: UInt16 = 0x1007
    public static let getObjectInfo: UInt16 = 0x1008
    public static let getThumb: UInt16 = 0x100A
    /// Canon's listing of a whole folder.
    public static let getFolder: UInt16 = 0x9109
}

enum PTPList {
    /// A count, then that many numbers.
    static func u32(_ data: Data) -> [UInt32] {
        let reader = ByteReader(data)
        guard let count = reader.u32(0) else { return [] }
        return (0..<min(Int(count), data.count / 4)).compactMap { reader.u32(4 + $0 * 4) }
    }
}

/// A file or folder on the card, from either kind of listing.
struct CardEntry: Equatable {
    let handle: UInt32
    let format: UInt16
    let size: Int
    let name: String
    let taken: Date

    var file: CardFile {
        CardFile(object: CameraObject(handle: handle, format: format, size: size, name: name, isHeldForHost: false), taken: taken)
    }

    /// Canon's folder listing: a count, then records that each begin with their own length.
    /// A listing that is cut short is an error, because photos would be missing without a word.
    static func parse(_ data: Data) throws -> [CardEntry] {
        if data.isEmpty { return [] }
        let reader = ByteReader(data)
        guard let count = reader.u32(0) else { throw CameraError.malformedReply }
        var entries: [CardEntry] = []
        var offset = 4
        for _ in 0..<count {
            guard let length = reader.u32(offset).map(Int.init), length >= 56,
                  let record = reader.bytes(offset, length).map(ByteReader.init),
                  let handle = record.u32(4), let format = record.u16(12), let size = record.u32(24),
                  let name = record.bytes(36, 16), let time = record.u32(52) else { throw CameraError.malformedReply }
            entries.append(CardEntry(handle: handle, format: format, size: Int(size),
                                     name: String(decoding: name.prefix { $0 != 0 }, as: UTF8.self),
                                     taken: Date(timeIntervalSince1970: Double(time))))
            offset += length
        }
        return entries
    }

    private init(handle: UInt32, format: UInt16, size: Int, name: String, taken: Date) {
        (self.handle, self.format, self.size, self.name, self.taken) = (handle, format, size, name, taken)
    }

    /// The standard description of one file.
    init?(info: Data, handle: UInt32) {
        let reader = ByteReader(info)
        guard let format = reader.u16(4), let size = reader.u32(8), let name = reader.ptpString(52),
              let nameLength = reader.bytes(52, 1)?.first else { return nil }
        let created = 53 + Int(nameLength) * 2
        let modified = created + 1 + Int(reader.bytes(created, 1)?.first ?? 0) * 2
        let times = [created, modified].compactMap(reader.ptpString).compactMap(PhotoHeader.time)
        // A folder can come without a time, a photo cannot.
        guard let taken = times.first ?? (format == CameraObject.folderFormat ? .distantPast : nil) else { return nil }
        self.init(handle: handle, format: format, size: Int(size), name: name, taken: taken)
    }
}

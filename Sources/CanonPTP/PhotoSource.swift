import Foundation

/// Anything that holds photos to copy: a camera on a cable, or a memory card in a reader.
/// Nothing here can change or delete a file.
public protocol PhotoSource: Sendable {
    /// How many files are worth reading at the same time.
    var width: Int { get }
    var chunkSize: Int { get }
    /// Whether a larger picture can be read as fast as the smallest.
    var isFast: Bool { get }

    func contents() async throws -> CardContents
    /// - Returns: at least one byte before the end of the file, and at most `count`.
    func bytes(of file: CardFile, from offset: Int, count: Int) async throws -> Data
    /// A small picture, as a JPEG that can lack the way up.
    func thumbnail(of file: CardFile) async throws -> Data
    /// Which way up the camera was, as the number that photo files use (1 is upright).
    func orientation(of file: CardFile) async throws -> UInt32
    /// Passes the whole file on, in order.
    func read(_ file: CardFile, receive: @Sendable (Data) throws -> Void) async throws
}

extension PhotoSource {
    public func read(_ file: CardFile, receive: @Sendable (Data) throws -> Void) async throws {
        var offset = 0
        while offset < file.size {
            try Task.checkCancellation()
            let part = try await bytes(of: file, from: offset, count: min(chunkSize, file.size - offset))
            guard !part.isEmpty else { throw CameraError.shortTransfer(expected: file.size, received: offset) }
            try receive(part)
            offset += part.count
        }
    }

    public func thumbnail(of file: CardFile) async throws -> Data { try await preview(of: file).jpeg }

    public func orientation(of file: CardFile) async throws -> UInt32 {
        PhotoHeader.orientation(in: try await bytes(of: file, from: 0, count: min(file.size, 1 << 17))) ?? 1
    }

    /// The picture that the camera put into a photo for looking at it, as a JPEG, and which way
    /// up it goes if the JPEG does not say so itself. A RAW gives it without being read whole.
    public func preview(of file: CardFile) async throws -> (jpeg: Data, orientation: UInt32?) {
        let start = try await bytes(of: file, from: 0, count: min(file.size, 1 << 17))
        switch (file.name as NSString).pathExtension.uppercased() {
        case "CR3":
            var offset = 0
            // The preview is the fourth part of the file, before the RAW picture.
            for _ in 0..<8 where offset < file.size {
                guard let box = try await box(of: file, at: offset, start: start) else { break }
                if box.name == "uuid", box.id == PhotoHeader.previewID, box.size < 1 << 24 {
                    let body = try await bytes(of: file, from: offset, upTo: box.size)
                    if let jpeg = body.range(of: Data([0xFF, 0xD8, 0xFF])).map({ body[$0.lowerBound...] }) {
                        return (Data(jpeg), PhotoHeader.orientation(in: start))
                    }
                }
                offset += box.size
            }
            throw CameraError.malformedReply
        case "CR2":
            guard let place = PhotoHeader.cr2Preview(in: start), place.upperBound <= file.size else { throw CameraError.malformedReply }
            return (try await bytes(of: file, from: place.lowerBound, upTo: place.count), PhotoHeader.orientation(in: start))
        default:
            return (try await bytes(of: file, from: 0, upTo: file.size), nil)
        }
    }

    /// Whether the size that the source gives for a movie is the true one. A camera has 32 bits
    /// for it, so a movie over 4 GB would be cut off without a word. The parts of the movie each
    /// say how long they are, and together they must fill it exactly.
    public func isWhole(movie file: CardFile) async throws -> Bool {
        var offset = 0
        for _ in 0..<64 where offset < file.size {
            guard let box = try await box(of: file, at: offset, start: Data()) else { return false }
            offset += box.size
        }
        return offset == file.size
    }

    private func bytes(of file: CardFile, from offset: Int, upTo count: Int) async throws -> Data {
        var data = Data()
        while data.count < count {
            try Task.checkCancellation()
            let part = try await bytes(of: file, from: offset + data.count, count: min(chunkSize, count - data.count))
            guard !part.isEmpty else { throw CameraError.shortTransfer(expected: count, received: data.count) }
            data.append(part)
        }
        return data
    }

    private func box(of file: CardFile, at offset: Int, start: Data) async throws -> (name: String, size: Int, id: Data)? {
        let length = min(32, file.size - offset)
        let head: Data
        if let known = ByteReader(start).bytes(offset, length) { head = known } else {
            head = try await bytes(of: file, from: offset, upTo: length)
        }
        let reader = ByteReader(head)
        guard var size = reader.bigEndian(0, bytes: 4), let name = reader.bytes(4, 4) else { return nil }
        if size == 1 {
            guard let long = reader.bigEndian(8, bytes: 8) else { return nil }
            size = long
        }
        guard size >= 8 else { return nil }
        return (String(decoding: name, as: UTF8.self), size, reader.bytes(8, 16) ?? Data())
    }
}

extension CameraSession: PhotoSource {
    /// The cable carries one thing at a time.
    public nonisolated var width: Int { 1 }
    public nonisolated var chunkSize: Int { Self.chunkSize }
    public nonisolated var isFast: Bool { false }

    public func contents() async throws -> CardContents { try await cardContents() }

    public func bytes(of file: CardFile, from offset: Int, count: Int) async throws -> Data {
        guard let start = UInt32(exactly: offset) else { throw CameraError.shortTransfer(expected: file.size, received: offset) }
        let data = try await run(CanonOperation.getPartialObject, [file.id, start, UInt32(min(count, Self.chunkSize))], busyRetries: 20).data
        guard data.count <= count else { throw CameraError.malformedReply }
        return data
    }
}

/// A memory card in a reader, or any folder with photos from a camera.
public struct CardFolder: PhotoSource {
    public let root: URL

    public init(root: URL) { self.root = root }

    public var width: Int { 3 }
    public var chunkSize: Int { 1 << 23 }
    public var isFast: Bool { true }

    /// Where cameras keep photos and movies on a card.
    private static let folders = ["DCIM", "CONTENTS", "PRIVATE"]

    public static func isCard(_ volume: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: volume.appendingPathComponent("DCIM").path, isDirectory: &isFolder) && isFolder.boolValue
    }

    public func contents() async throws -> CardContents {
        let places = Self.isCard(root) ? Self.folders.map { root.appendingPathComponent($0, isDirectory: true) } : [root]
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        var found: [(url: URL, size: Int, clock: Date)] = []
        for place in places where FileManager.default.fileExists(atPath: place.path) {
            let all = FileManager.default.enumerator(at: place, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            while let url = all?.nextObject() as? URL {
                guard CardFile.kind(of: url.lastPathComponent) != nil else { continue }
                try Task.checkCancellation()
                let values = try url.resourceValues(forKeys: keys)
                guard values.isRegularFile == true, let size = values.fileSize, size > 0, let date = values.contentModificationDate else { continue }
                // As the clock on the wall showed it, which is how the camera's time is kept.
                found.append((url, size, date.addingTimeInterval(Double(TimeZone.current.secondsFromGMT(for: date)))))
            }
        }
        found.sort { ($0.clock, $0.url.path) < ($1.clock, $1.url.path) }

        var contents = CardContents()
        var used: Set<UInt32> = []
        let days = Dictionary(grouping: found) { ($0.clock.timeIntervalSince1970 / 86_400).rounded(.down) }
        // The date of the file is quick to read, but the card can be in another time zone than the
        // Mac. One photo of each day says by how much.
        var shift = 0.0
        for day in days.keys.sorted() {
            if let photo = days[day]!.first(where: { CardFile.kind(of: $0.url.lastPathComponent) == .photo }),
               let taken = taken(photo.url, size: photo.size) {
                shift = (taken.timeIntervalSince(photo.clock) / 900).rounded() * 900
            }
            for file in days[day]! {
                // The same photo gets the same number each time the card is read.
                var id = Self.number(for: file.url.path.dropFirst(root.path.count))
                while !used.insert(id).inserted { id &+= 1 }
                let object = CameraObject(handle: id, format: 0, size: file.size, name: file.url.lastPathComponent, isHeldForHost: false)
                contents.add(CardFile(object: object, taken: file.clock.addingTimeInterval(shift), url: file.url))
            }
        }
        contents.sort()
        return contents
    }

    private func taken(_ url: URL, size: Int) -> Date? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: min(size, 1 << 17))).flatMap(PhotoHeader.taken)
    }

    private static func number(for path: Substring) -> UInt32 {
        path.utf8.reduce(0x811C_9DC5) { ($0 ^ UInt32($1)) &* 0x0100_0193 }
    }

    public func bytes(of file: CardFile, from offset: Int, count: Int) async throws -> Data {
        guard let url = file.url else { throw CocoaError(.fileNoSuchFile) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        return try handle.read(upToCount: count) ?? Data()
    }

    public func read(_ file: CardFile, receive: @Sendable (Data) throws -> Void) async throws {
        guard let url = file.url else { throw CocoaError(.fileNoSuchFile) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var received = 0
        while let part = try handle.read(upToCount: chunkSize), !part.isEmpty {
            try Task.checkCancellation()
            try receive(part)
            received += part.count
            await Task.yield()
        }
        guard received == file.size else { throw CameraError.shortTransfer(expected: file.size, received: received) }
    }
}

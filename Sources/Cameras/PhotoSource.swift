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

    /// The small picture inside a JPEG, and which way up it goes. A photo with 45 megapixels takes
    /// a tenth of a second to be read whole, and this almost none.
    public func smallPicture(inJPEG file: CardFile) async throws -> (jpeg: Data, orientation: UInt32)? {
        guard ["JPG", "JPEG"].contains((file.name as NSString).pathExtension.uppercased()) else { return nil }
        let start = try await bytes(of: file, from: 0, count: min(file.size, 1 << 17))
        return PhotoHeader.thumbnail(inJPEG: start).map { ($0, PhotoHeader.orientation(in: start) ?? 1) }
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
        case "CR2", "ARW":
            guard let place = PhotoHeader.preview(inTIFF: start), place.upperBound <= file.size else { throw CameraError.malformedReply }
            return (try await bytes(of: file, from: place.lowerBound, upTo: place.count), PhotoHeader.orientation(in: start))
        default:
            return (try await bytes(of: file, from: 0, upTo: file.size), nil)
        }
    }

    /// The stars that a photo was given on the back of the camera, or in another program that wrote
    /// them into the file. Only a few small parts of the file are read, in as few requests as possible:
    /// over a cable each one takes its time, however little it asks for.
    public func stars(of file: CardFile) async throws -> Int {
        // The notes are padded with empty space, and what matters is at the front.
        let most = 1 << 13
        switch (file.name as NSString).pathExtension.uppercased() {
        case "CR3":
            var offset = 0
            let start = try await bytes(of: file, from: 0, upTo: min(64, file.size))
            for _ in 0..<8 where offset < file.size {
                guard let box = try await box(of: file, at: offset, start: start) else { return 0 }
                if box.name == "uuid", box.id == PhotoHeader.notesID {
                    return PhotoHeader.stars(in: try await bytes(of: file, from: offset, upTo: min(box.size, most, file.size - offset)))
                }
                offset += box.size
            }
        case "CR2", "ARW":
            let tiff = TIFF(try await bytes(of: file, from: 0, upTo: min(file.size, 1 << 12)))
            guard let place = tiff.firstDirectory.flatMap({ tiff.offset(0x02BC, in: $0) }), place < file.size else { return 0 }
            return PhotoHeader.stars(in: try await bytes(of: file, from: place, upTo: min(most, file.size - place)))
        case "JPG", "JPEG":
            var place = 0, part = Data(), offset = 2
            /// What the file holds at the offset.
            func here(_ count: Int) async throws -> Data {
                let count = min(count, file.size - offset)
                if part.isEmpty || offset + count > place + part.count {
                    place = part.isEmpty ? 0 : offset
                    part = try await bytes(of: file, from: place, upTo: min(most, file.size - place))
                }
                return Data(part.dropFirst(offset - place).prefix(count))
            }
            for _ in 0..<16 where offset + 4 < file.size {
                let head = [UInt8](try await here(40))
                // Notes and the like come first. After them there is only the picture.
                guard head[0] == 0xFF, (0xE0...0xEF).contains(head[1]) || head[1] == 0xFE else { return 0 }
                let length = Int(head[2]) << 8 | Int(head[3])
                if head[1] == 0xE1, head.dropFirst(4).starts(with: Data("http://ns.adobe.com/xap/1.0/".utf8)) {
                    return PhotoHeader.stars(in: try await here(min(length + 2, most)))
                }
                offset += 2 + max(length, 2)
            }
        default: break
        }
        return 0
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
        // A damaged file can give any number, and adding to the largest ones would end the app.
        guard (8...Int.max / 2).contains(size) else { return nil }
        return (String(decoding: name, as: UTF8.self), size, reader.bytes(8, 16) ?? Data())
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
        let isCard = Self.isCard(root)
        let places = isCard ? Self.folders.map { root.appendingPathComponent($0, isDirectory: true) } : [root]
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        var found: [Found] = []
        for place in places where FileManager.default.fileExists(atPath: place.path) {
            // A card that may not be read must never look like an empty one, or someone formats it. This says why, the list below would not.
            _ = try FileManager.default.contentsOfDirectory(atPath: place.path)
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
        var shift = 0.0
        for day in days.keys.sorted() {
            let times: [Date]
            (times, shift) = try await self.times(of: days[day]!, isCard: isCard, before: shift)
            for (file, taken) in zip(days[day]!, times) {
                // The same photo gets the same number each time the card is read.
                var id = Self.number(for: file.url.path.dropFirst(root.path.count))
                while !used.insert(id).inserted { id &+= 1 }
                let object = CameraObject(handle: id, format: 0, size: file.size, name: file.url.lastPathComponent, isHeldForHost: false)
                contents.add(CardFile(object: object, taken: taken, url: file.url))
            }
        }
        contents.sort()
        return contents
    }

    private typealias Found = (url: URL, size: Int, clock: Date)

    /// When the files of one day were taken. The date of a file is quick to read, but the card can
    /// be in another time zone than the Mac, and many programs set it to when they copied a photo.
    /// On a card three photos of the day show whether the dates are right, and how far the zones
    /// are apart. If they disagree, and in any other folder, every photo is asked.
    /// - Parameter before: how far the zones were apart the day before.
    private func times(of files: [Found], isCard: Bool, before: TimeInterval) async throws -> ([Date], TimeInterval) {
        let photos = files.indices.filter { CardFile.kind(of: files[$0].url.lastPathComponent) == .photo }
        guard let first = photos.first, let last = photos.last else { return (files.map { $0.clock + before }, before) }
        func shift(_ index: Int, _ taken: Date) -> TimeInterval { (taken.timeIntervalSince(files[index].clock) / 900).rounded() * 900 }
        if isCard {
            let some = try await taken(of: [first, photos[photos.count / 2], last], in: files)
            let zone = some.first.map(shift) ?? before
            if some.allSatisfy({ abs((files[$0].clock + zone).timeIntervalSince($1)) <= 3 }) { return (files.map { $0.clock + zone }, zone) }
        }
        let all = try await taken(of: Set(photos), in: files)
        let zones = Dictionary(grouping: all.map(shift)) { $0 }.mapValues(\.count)
        // For movies, and for photos that do not say when they were taken.
        let zone = zones.first { $0.value * 2 > all.count }?.key ?? before
        return (files.indices.map { all[$0] ?? files[$0].clock + zone }, zone)
    }

    /// The times that the photos themselves give, by their place in `files`.
    private func taken(of photos: Set<Int>, in files: [Found]) async throws -> [Int: Date] {
        try await withThrowingTaskGroup(of: (Int, Date?).self) { group in
            var waiting = photos.makeIterator(), times: [Int: Date] = [:]
            func add() {
                guard let index = waiting.next() else { return }
                let url = files[index].url
                group.addTask { (index, Self.taken(url)) }
            }
            for _ in 0..<8 { add() }
            while let (index, time) = try await group.next() {
                try Task.checkCancellation()
                times[index] = time
                add()
            }
            return times
        }
    }

    private static func taken(_ url: URL) -> Date? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 1 << 17)).flatMap(PhotoHeader.taken)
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

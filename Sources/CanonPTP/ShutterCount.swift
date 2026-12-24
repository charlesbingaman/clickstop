import Foundation

/// What the camera says about its own wear, over USB.
public enum ShutterCount: Sendable, Equatable {
    /// Older bodies give one exact number.
    case exact(UInt32)
    /// Newer bodies give two numbers, each rounded up to the next thousand:
    /// how often the mechanical shutter moved, and every photo including electronic ones.
    case upTo(mechanical: UInt32, total: UInt32)

    static let exactProperty: UInt32 = 0xD1AC
    static let roundedProperty: UInt32 = 0xD167

    init?(property: UInt32, value: Data) {
        let reader = ByteReader(value)
        switch property {
        case Self.exactProperty:
            guard let count = reader.u32(0), count != 0, count != .max else { return nil }
            self = .exact(count)
        case Self.roundedProperty:
            // Size, 1, then the two counts. Bodies disagree about their order, but
            // the total includes the mechanical photos, so it is never the smaller.
            guard reader.u32(0) == 16, let a = reader.u32(8), let b = reader.u32(12),
                  max(a, b) != 0, max(a, b) != .max else { return nil }
            self = .upTo(mechanical: min(a, b), total: max(a, b))
        default:
            return nil
        }
    }

    /// Reads the exact number of photos taken, mechanical and electronic together,
    /// that the EOS R5 writes into each JPEG and CR3. Other bodies keep it
    /// elsewhere or not at all, so they give nil instead of a guess.
    public static func total(inPhoto data: Data) -> UInt32? {
        let maker: Data?
        let model: String?
        if let exif = exifBlock(inJPEG: data) {
            let tiff = TIFF(exif)
            let main = tiff.firstDirectory
            model = main.flatMap { tiff.string(0x0110, in: $0) }
            maker = main.flatMap { tiff.u32(0x8769, in: $0) }
                .flatMap { tiff.offset(0x927C, in: Int($0)) }
                .flatMap { tiff.value(0x000D, in: $0) }
        } else if let movie = boxes(in: data).first(where: { $0.name == "moov" })?.body {
            let main = child(["uuid"], of: movie).flatMap { child(["CMT1"], of: $0.dropFirst(16)) }.map(TIFF.init)
            model = main.flatMap { tiff in tiff.firstDirectory.flatMap { tiff.string(0x0110, in: $0) } }
            maker = cameraInfo(inCR3: data, movie: movie)
        } else {
            return nil
        }
        guard model == "Canon EOS R5", let maker, let count = ByteReader(maker).u32(0x0AF1),
              count != 0, count != 0xFFFF, count != .max else { return nil }
        return count
    }

    private static func exifBlock(inJPEG data: Data) -> Data? {
        let reader = ByteReader(data)
        guard reader.u16(0) == 0xD8FF else { return nil }
        var offset = 2
        while let marker = reader.bytes(offset, 4).map([UInt8].init), marker[0] == 0xFF, marker[1] != 0xDA {
            let length = Int(marker[2]) << 8 | Int(marker[3])
            guard length >= 2, let body = reader.bytes(offset + 4, length - 2) else { return nil }
            if marker[1] == 0xE1, body.starts(with: Data("Exif\0\0".utf8)) { return Data(body.dropFirst(6)) }
            offset += 2 + length
        }
        return nil
    }

    /// A CR3 file is a small movie. Next to the picture it has a track of camera
    /// records, and some of those hold the same notes as a JPEG.
    private static func cameraInfo(inCR3 data: Data, movie: Data) -> Data? {
        for track in boxes(in: movie) where track.name == "trak" {
            guard let table = child(["mdia", "minf", "stbl"], of: track.body),
                  let kind = child(["stsd"], of: table), ByteReader(kind).bytes(12, 4) == Data("CTMD".utf8),
                  let sizes = child(["stsz"], of: table).map(ByteReader.init),
                  let size = sizes.bigEndian(4, bytes: 4).flatMap({ $0 == 0 ? sizes.bigEndian(12, bytes: 4) : $0 }),
                  let start = child(["co64"], of: table).flatMap({ ByteReader($0).bigEndian(8, bytes: 8) })
                    ?? child(["stco"], of: table).flatMap({ ByteReader($0).bigEndian(8, bytes: 4) }),
                  let records = ByteReader(data).bytes(start, size) else { continue }
            let reader = ByteReader(records)
            var offset = 0
            while let length = reader.u32(offset).map(Int.init), let type = reader.u16(offset + 4), length >= 12 {
                guard let record = reader.bytes(offset + 12, length - 12) else { break }
                if (7...9).contains(type), let info = cameraInfo(inRecord: record) { return info }
                offset += length
            }
        }
        return nil
    }

    /// The record is a list of blocks: a length, the tag it stands for, then a TIFF.
    private static func cameraInfo(inRecord record: Data) -> Data? {
        let reader = ByteReader(record)
        var offset = 0
        while let length = reader.u32(offset).map(Int.init), let tag = reader.u32(offset + 4), length >= 8 {
            guard let block = reader.bytes(offset + 8, length - 8) else { return nil }
            let tiff = TIFF(block)
            if tag == 0x927C, let info = tiff.firstDirectory.flatMap({ tiff.value(0x000D, in: $0) }) { return info }
            offset += length
        }
        return nil
    }

    private static func child(_ path: [String], of data: Data) -> Data? {
        path.reduce(data as Data?) { parent, name in
            parent.flatMap { boxes(in: $0).first { $0.name == name }?.body }
        }
    }

    private static func boxes(in data: Data) -> [(name: String, body: Data)] {
        let reader = ByteReader(data)
        var found: [(name: String, body: Data)] = []
        var offset = 0
        // The picture data uses another size format, and comes after the boxes that are needed.
        while let size = reader.bigEndian(offset, bytes: 4), size >= 8, let name = reader.bytes(offset + 4, 4),
              let body = reader.bytes(offset + 8, size - 8) {
            found.append((String(decoding: name, as: UTF8.self), body))
            offset += size
        }
        return found
    }
}

/// Just enough little-endian TIFF, the layout of Canon's photo information.
private struct TIFF {
    private let reader: ByteReader
    init(_ data: Data) { reader = ByteReader(data) }

    var firstDirectory: Int? {
        reader.u16(0) == 0x4949 ? reader.u32(4).map(Int.init) : nil
    }

    private func entry(_ tag: UInt16, in directory: Int) -> Int? {
        guard let count = reader.u16(directory) else { return nil }
        return (0..<Int(count)).map { directory + 2 + $0 * 12 }.first { reader.u16($0) == tag }
    }

    func u32(_ tag: UInt16, in directory: Int) -> UInt32? {
        entry(tag, in: directory).flatMap { reader.u32($0 + 8) }
    }

    func offset(_ tag: UInt16, in directory: Int) -> Int? {
        u32(tag, in: directory).map(Int.init)
    }

    /// The bytes of a byte, text or undefined value that is too long to sit in its entry.
    func value(_ tag: UInt16, in directory: Int) -> Data? {
        guard let entry = entry(tag, in: directory), let type = reader.u16(entry + 2), [1, 2, 7].contains(type),
              let count = reader.u32(entry + 4), count > 4, let start = reader.u32(entry + 8) else { return nil }
        return reader.bytes(Int(start), Int(count))
    }

    func string(_ tag: UInt16, in directory: Int) -> String? {
        value(tag, in: directory).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

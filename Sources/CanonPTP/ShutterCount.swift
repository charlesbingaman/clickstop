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
        } else if let boxes = canonBoxes(inCR3: data), let first = boxes["CMT1"], let third = boxes["CMT3"] {
            let main = TIFF(first), notes = TIFF(third)
            model = main.firstDirectory.flatMap { main.string(0x0110, in: $0) }
            maker = notes.firstDirectory.flatMap { notes.value(0x000D, in: $0) }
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

    /// The camera information blocks at the start of a CR3 file, by name.
    private static func canonBoxes(inCR3 data: Data) -> [String: Data]? {
        guard let movie = boxes(in: data)["moov"], let canon = boxes(in: movie)["uuid"] else { return nil }
        return boxes(in: canon.dropFirst(16))
    }

    private static func boxes(in data: Data) -> [String: Data] {
        let reader = ByteReader(data)
        var found: [String: Data] = [:]
        var offset = 0
        while let header = reader.bytes(offset, 8).map([UInt8].init) {
            let size = header[0..<4].reduce(0) { $0 << 8 | Int($1) }
            // The large picture data uses another size format, and comes after what is needed.
            guard size >= 8, let body = reader.bytes(offset + 8, size - 8) else { break }
            let name = String(decoding: header[4...], as: UTF8.self)
            if found[name] == nil { found[name] = body }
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

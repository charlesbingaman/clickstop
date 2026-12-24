import Cameras
import Foundation

extension ShutterCount {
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
        if let exif = PhotoHeader.exifBlock(inJPEG: data) {
            let tiff = TIFF(exif)
            let main = tiff.firstDirectory
            model = main.flatMap { tiff.string(0x0110, in: $0) }
            maker = main.flatMap { tiff.u32(0x8769, in: $0) }
                .flatMap { tiff.offset(0x927C, in: Int($0)) }
                .flatMap { tiff.value(0x000D, in: $0) }
        } else if let movie = PhotoHeader.boxes(in: data).first(where: { $0.name == "moov" })?.body {
            let main = PhotoHeader.child(["uuid"], of: movie).flatMap { PhotoHeader.child(["CMT1"], of: $0.dropFirst(16)) }.map(TIFF.init)
            model = main.flatMap { tiff in tiff.firstDirectory.flatMap { tiff.string(0x0110, in: $0) } }
            maker = cameraInfo(inCR3: data, movie: movie)
        } else {
            return nil
        }
        guard model == "Canon EOS R5", let maker, let count = ByteReader(maker).u32(0x0AF1),
              count != 0, count != 0xFFFF, count != .max else { return nil }
        return count
    }

    /// A CR3 file is a small movie. Next to the picture it has a track of camera
    /// records, and some of those hold the same notes as a JPEG.
    private static func cameraInfo(inCR3 data: Data, movie: Data) -> Data? {
        for track in PhotoHeader.boxes(in: movie) where track.name == "trak" {
            guard let table = PhotoHeader.child(["mdia", "minf", "stbl"], of: track.body),
                  let kind = PhotoHeader.child(["stsd"], of: table), ByteReader(kind).bytes(12, 4) == Data("CTMD".utf8),
                  let sizes = PhotoHeader.child(["stsz"], of: table).map(ByteReader.init),
                  let size = sizes.bigEndian(4, bytes: 4).flatMap({ $0 == 0 ? sizes.bigEndian(12, bytes: 4) : $0 }),
                  let start = PhotoHeader.child(["co64"], of: table).flatMap({ ByteReader($0).bigEndian(8, bytes: 8) })
                    ?? PhotoHeader.child(["stco"], of: table).flatMap({ ByteReader($0).bigEndian(8, bytes: 4) }),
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
}

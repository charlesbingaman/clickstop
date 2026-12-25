import Foundation

/// Reads what a camera wrote into the start of a JPEG, CR3, CR2 or ARW.
package enum PhotoHeader {
    /// Marks the part of a CR3 that holds the picture for looking at it.
    package static let previewID = Data([0xEA, 0xF4, 0x2B, 0x5E, 0x1C, 0x98, 0x4B, 0x88, 0xB9, 0xFB, 0xB7, 0xDC, 0x40, 0x6E, 0x4D, 0x16])

    /// Marks the part of a CR3 with notes in the form that Adobe's programs use too.
    package static let notesID = Data([0xBE, 0x7A, 0xCF, 0xCB, 0x97, 0xA9, 0x42, 0xE8, 0x9C, 0x71, 0x99, 0x94, 0x91, 0xE3, 0xAF, 0xAC])

    /// The rating in those notes, from 1 to 5, or 0 for none. It is written in one of two ways.
    package static func stars(in notes: Data) -> Int {
        let match = String(decoding: notes, as: UTF8.self).firstMatch(of: #/xmp:Rating\s*(?:=\s*["']|>)\s*([1-5])\b/#)
        return match.flatMap { Int($0.1) } ?? 0
    }

    /// When a photo was taken, by the camera's clock. See `CardFile.taken`.
    /// - Parameter start: the first part of a JPEG, CR3, CR2 or ARW.
    package static func taken(in start: Data) -> Date? {
        let text: String?
        if let block = child(["moov", "uuid"], of: start).flatMap({ child(["CMT2"], of: $0.dropFirst(16)) }) {
            let tiff = TIFF(block)
            text = tiff.firstDirectory.flatMap { tiff.string(0x9003, in: $0) }
        } else {
            let tiff = TIFF(exifBlock(inJPEG: start) ?? start)
            text = tiff.firstDirectory.flatMap { tiff.offset(0x8769, in: $0) }.flatMap { tiff.string(0x9003, in: $0) }
        }
        // "2026:12:24 08:15:00"
        guard let digits = text?.filter(\.isNumber), digits.count >= 14 else { return nil }
        return time("\(digits.prefix(8))T\(digits.dropFirst(8).prefix(6))")
    }

    /// The small picture at the start of a JPEG, itself a JPEG. Not every program keeps it.
    package static func thumbnail(inJPEG start: Data) -> Data? {
        guard let tiff = exifBlock(inJPEG: start).map(TIFF.init),
              let second = tiff.firstDirectory.flatMap(tiff.directory(after:)),
              let offset = tiff.offset(0x0201, in: second), let length = tiff.offset(0x0202, in: second),
              let jpeg = tiff.bytes(offset, length), jpeg.starts(with: [0xFF, 0xD8]) else { return nil }
        return Data(jpeg)
    }

    /// Where the JPEG for looking at a CR2 or ARW is. Canon keeps it as the main picture, and Sony where others have the thumbnail.
    package static func preview(inTIFF start: Data) -> Range<Int>? {
        let tiff = TIFF(start)
        guard let main = tiff.firstDirectory else { return nil }
        for (place, size) in [(0x0111, 0x0117), (0x0201, 0x0202)] as [(UInt16, UInt16)] {
            if let offset = tiff.offset(place, in: main), let length = tiff.offset(size, in: main), length > 0 { return offset..<(offset + length) }
        }
        return nil
    }

    /// - Parameter start: the first part of a JPEG, CR3, CR2 or ARW.
    package static func orientation(in start: Data) -> UInt32? {
        let block = exifBlock(inJPEG: start)
            ?? child(["moov", "uuid"], of: start).flatMap { child(["CMT1"], of: $0.dropFirst(16)) }
            ?? start
        let tiff = TIFF(block)
        let value = tiff.firstDirectory.flatMap { tiff.u32(0x0112, in: $0) }.map { $0 & 0xFFFF }
        return value.flatMap { (1...8).contains($0) ? $0 : nil }
    }

    /// Reads "20261224T081500", with or without what follows.
    package static func time(_ text: String) -> Date? {
        let digits = text.prefix(15).filter { $0.isASCII && $0.isNumber }.compactMap(\.wholeNumberValue)
        guard digits.count == 14 else { return nil }
        func number(_ range: Range<Int>) -> Int { digits[range].reduce(0) { $0 * 10 + $1 } }
        guard (1...12).contains(number(4..<6)), (1...31).contains(number(6..<8)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: number(0..<4), month: number(4..<6), day: number(6..<8),
                                                  hour: number(8..<10), minute: number(10..<12), second: number(12..<14)))
    }

    // MARK: The parts of a file

    package static func exifBlock(inJPEG data: Data) -> Data? {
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

    package static func child(_ path: [String], of data: Data) -> Data? {
        path.reduce(data as Data?) { parent, name in
            parent.flatMap { boxes(in: $0).first { $0.name == name }?.body }
        }
    }

    package static func boxes(in data: Data) -> [(name: String, body: Data)] {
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

/// Just enough TIFF, the layout of the photo information.
package struct TIFF {
    private let reader: ByteReader
    /// Cameras write the low byte first. Many programs that save photos write the high one first.
    private let isBigEndian: Bool

    package init(_ data: Data) {
        reader = ByteReader(data)
        isBigEndian = reader.u16(0) == 0x4D4D
    }

    private func u16(_ offset: Int) -> UInt16? { reader.u16(offset).map { isBigEndian ? $0.byteSwapped : $0 } }
    private func u32(_ offset: Int) -> UInt32? { reader.u32(offset).map { isBigEndian ? $0.byteSwapped : $0 } }

    package var firstDirectory: Int? {
        reader.u16(0) == 0x4949 || isBigEndian ? u32(4).map(Int.init) : nil
    }

    package func directory(after directory: Int) -> Int? {
        u16(directory).flatMap { u32(directory + 2 + Int($0) * 12) }.flatMap { $0 == 0 ? nil : Int($0) }
    }

    private func entry(_ tag: UInt16, in directory: Int) -> Int? {
        guard let count = u16(directory) else { return nil }
        return (0..<Int(count)).map { directory + 2 + $0 * 12 }.first { u16($0) == tag }
    }

    package func u32(_ tag: UInt16, in directory: Int) -> UInt32? {
        guard let entry = entry(tag, in: directory) else { return nil }
        // A single short number sits in the first half of its place.
        return u16(entry + 2) == 3 && u32(entry + 4) == 1 ? u16(entry + 8).map(UInt32.init) : u32(entry + 8)
    }

    package func offset(_ tag: UInt16, in directory: Int) -> Int? {
        u32(tag, in: directory).map(Int.init)
    }

    /// The bytes of a byte, text or undefined value that is too long to sit in its entry.
    package func value(_ tag: UInt16, in directory: Int) -> Data? {
        guard let entry = entry(tag, in: directory), let type = u16(entry + 2), [1, 2, 7].contains(type),
              let count = u32(entry + 4), count > 4, let start = u32(entry + 8) else { return nil }
        return reader.bytes(Int(start), Int(count))
    }

    package func bytes(_ offset: Int, _ count: Int) -> Data? { reader.bytes(offset, count) }

    package func string(_ tag: UInt16, in directory: Int) -> String? {
        value(tag, in: directory).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

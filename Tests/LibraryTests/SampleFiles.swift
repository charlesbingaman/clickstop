import Foundation
@testable import Library

/// Builds small photo files with the parts the reader looks for.
enum SampleFiles {
    static func big(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }) }
    private static func little(_ value: Int, _ bytes: Int) -> Data { Data(big(value, bytes).reversed()) }

    static func jpeg(_ size: Int, fill: UInt8) -> Data { Data([0xFF, 0xD8]) + Data(repeating: fill, count: size - 4) + Data([0xFF, 0xD9]) }

    enum Value {
        case short([Int]), long([Int]), ratio(Int, Int), text(String)
        /// Another table, as in a photo's main table that points to its Exif table.
        case table([Int: Value]), notes([Int: Value])
    }

    /// A TIFF block in Intel order, as Canon writes it.
    static func tiff(_ tags: [Int: Value], thumbnail: Data? = nil, front: Data = Data()) -> Data {
        let first = 8 + front.count
        var data = Data("II".utf8) + little(42, 2) + little(first, 4) + front
        func write(_ tags: [Int: Value]) {
            let start = data.count
            data += little(tags.count, 2) + Data(count: tags.count * 12 + 4)
            for (row, tag) in tags.keys.sorted().enumerated() {
                let place = start + 2 + row * 12
                var type = 4, count = 1, bytes = Data()
                switch tags[tag]! {
                case .short(let values): (type, count, bytes) = (3, values.count, values.reduce(Data()) { $0 + little($1, 2) })
                case .long(let values): (type, count, bytes) = (4, values.count, values.reduce(Data()) { $0 + little($1, 4) })
                case .ratio(let top, let bottom): (type, bytes) = (5, little(top, 4) + little(bottom, 4))
                case .text(let text): (type, count, bytes) = (2, text.utf8.count + 1, Data(text.utf8) + [0])
                case .table(let inner):
                    bytes = little(data.count, 4)
                    write(inner)
                case .notes(let inner):
                    let from = data.count
                    write(inner)
                    data.replaceSubrange(place..<place + 12, with: little(tag, 2) + little(7, 2) + little(data.count - from, 4) + little(from, 4))
                    continue
                }
                if bytes.count > 4 {
                    data += bytes
                    bytes = little(data.count - bytes.count, 4)
                }
                bytes += Data(count: 4 - bytes.count)
                data.replaceSubrange(place..<place + 12, with: little(tag, 2) + little(type, 2) + little(count, 4) + bytes)
            }
        }
        write(tags)
        if let thumbnail {
            let table = data.count
            let row = first + 2 + tags.count * 12
            data.replaceSubrange(row..<row + 4, with: little(table, 4))
            write([0x0201: .long([table + 2 + 24 + 4]), 0x0202: .long([thumbnail.count])])
            data += thumbnail
        }
        return data
    }

    static func photo(orientation: Int = 1, second: String = "30", fraction: String = "25") -> (main: [Int: Value], exif: [Int: Value], canon: [Int: Value]) {
        // Three focus points of 100 by 50 in a picture of 1000 by 500. The first two are in focus.
        let focus = [0, 2, 3, 3, 1000, 500, 1000, 500] + [100, 100, 100] + [50, 50, 50] + [0, 200, -300].map { $0 & 0xFFFF } + [0, 100, 0] + [0b011]
        // The first value of each list is its length in bytes. 20 is the shooting mode; 8, 9 and 10 are white balance, kelvin and picture style.
        var settings = [Int](repeating: 0, count: 26), developing = [Int](repeating: 0, count: 14)
        (settings[0], settings[20]) = (52, 8)
        (developing[0], developing[8], developing[9], developing[10]) = (28, 9, 5600, 0x88)
        return ([0x0110: .text("Canon EOS R5"), 0x0112: .short([orientation]), 0x013B: .text("A Photographer"), 0x8298: .text(" ")],
                [0x829A: .ratio(1, 250), 0x829D: .ratio(28, 10), 0x8827: .short([400]), 0x920A: .ratio(85, 1),
                 0x9003: .text("2026:12:24 10:15:\(second)"), 0x9291: .text(fraction), 0xA434: .text("RF85mm F1.2 L USM"),
                 0xA002: .long([8192]), 0xA003: .long([5464]), 0x8822: .short([1]), 0x9207: .short([5]), 0x9209: .short([16]),
                 0xA001: .short([65_535]), 0xA403: .short([1]), 0xA431: .text("012345678901"), 0xA435: .text("0000000000")],
                [0x0026: .short(focus), 0x0001: .short(settings), 0x0007: .text("Firmware Version 2.1.0"), 0x00A0: .short(developing)])
    }

    static func box(_ name: String, _ body: Data) -> Data { big(body.count + 8, 4) + Data(name.utf8) + body }

    static func cr3(orientation: Int = 1, second: String = "30", fraction: String = "25",
                    small: Data = jpeg(200, fill: 1), middle: Data = jpeg(2000, fill: 2), full: Data = jpeg(9000, fill: 3), levels: [Int] = []) -> Data {
        let tags = photo(orientation: orientation, second: second, fraction: fraction)
        // Notes of the moment: the time, and then maker notes with how much each color is raised.
        let colors = tiff([0x4001: .short([Int](repeating: 0, count: 0x69) + levels + [Int](repeating: 0, count: 3973 - 0x69 - levels.count))])
        let notes = little(colors.count + 8, 4) + little(0x927C, 4) + colors
        let timed: Data = levels.isEmpty ? Data() : little(24, 4) + little(1, 2) + Data(count: 18) + little(notes.count + 12, 4) + little(8, 2) + Data(count: 6) + notes
        func movie(_ offset: Int) -> Data {
            let thumbnail: [Data] = [big(0, 4), big(160, 2), big(120, 2), big(small.count, 4), big(1, 2), big(0, 2), small]
            let canon: [Data] = [PhotoFile.canonNotes, box("CNCV", Data("CanonCR3".utf8)), box("CMT1", tiff(tags.main)),
                                 box("CMT2", tiff(tags.exif)), box("CMT3", tiff(tags.canon)), box("THMB", join(thumbnail))]
            let sizes = box("stsz", join([big(0, 4), big(0, 4), big(1, 4), big(full.count, 4)]))
            let table = box("stbl", sizes + box("co64", join([big(0, 4), big(1, 4), big(offset, 8)])))
            let track = box("trak", box("tkhd", Data(count: 20)) + box("mdia", box("minf", table)))
            let timedSizes = box("stsz", join([big(0, 4), big(timed.count, 4), big(1, 4)])), kind = box("stsd", join([big(0, 4), big(1, 4), box("CTMD", Data(count: 8))]))
            let timedTable = box("stbl", join([kind, timedSizes, box("co64", join([big(0, 4), big(1, 4), big(offset + full.count, 8)]))]))
            return box("moov", join([box("uuid", join(canon)), track, box("trak", Data(count: 16)), box("trak", box("mdia", box("minf", timedTable)))]))
        }
        let start = box("ftyp", join([Data("crx ".utf8), big(1, 4), Data("crx isom".utf8)]))
        let inner: [Data] = [big(0, 4), big(1, 2), big(1620, 2), big(1080, 2), big(1, 2), big(middle.count, 4), middle]
        let preview = box("uuid", join([PhotoFile.canonPreview, big(0, 4), big(1, 4), box("PRVW", join(inner))]))
        let front = start.count + movie(0).count + preview.count
        let end = join([big(1, 4), Data("mdat".utf8), big(16 + full.count + timed.count + 5000, 8), full, timed, Data(count: 5000)])
        return join([start, movie(front + 16), preview, end])
    }

    private static func join(_ parts: [Data]) -> Data { Data(parts.joined()) }

    static func cr2(full: Data = jpeg(9000, fill: 3)) -> Data {
        var tags = photo()
        tags.exif[0x927C] = .notes(tags.canon)
        func make(_ offset: Int) -> Data {
            tiff(tags.main.merging([0x0103: .short([6]), 0x0100: .short([8688]), 0x0101: .short([5792]), 0x0111: .long([offset]),
                                    0x0117: .long([full.count]), 0x8769: .table(tags.exif)]) { $1 }, thumbnail: jpeg(300, fill: 1),
                 // Canon marks the format here, before the first table.
                 front: Data("CR".utf8) + Data([2, 0, 0, 0, 0, 0]))
        }
        return make(make(0).count) + full
    }

    /// A JPEG that says how large it is.
    static func sized(_ width: Int, _ height: Int, count: Int, fill: UInt8) -> Data {
        join([Data([0xFF, 0xD8, 0xFF, 0xDB]), big(67, 2), Data(repeating: fill, count: 65), Data([0xFF, 0xC0]), big(17, 2), Data([8]), big(height, 2), big(width, 2),
              Data(repeating: fill, count: count)])
    }

    /// As an ILCE-5100 writes it, or with a picture at full size as newer bodies do.
    static func arw(orientation: Int = 1, preview: Data = sized(1616, 1080, count: 3000, fill: 2), full: Data? = nil, camera: String = "ILCE-5100") -> Data {
        var tags = photo(orientation: orientation)
        (tags.exif[0xA002], tags.exif[0xA003], tags.exif[0xA434]) = (.long([6000]), .long([4000]), .text("E PZ 16-50mm F3.5-5.6 OSS"))
        func make(_ offset: Int) -> Data {
            let main = tags.main.merging([0x0110: .text(camera), 0x0103: .short([6]), 0x0201: .long([offset]), 0x0202: .long([preview.count]), 0x8769: .table(tags.exif)]) { $1 }
            var data = tiff(main, thumbnail: jpeg(300, fill: 1))
            guard let full else { return data }
            // The third table hangs on the one of the thumbnail.
            let second = data[(10 + main.count * 12)..<(14 + main.count * 12)].reversed().reduce(0) { $0 << 8 | Int($1) }
            data.replaceSubrange((second + 26)..<(second + 30), with: little(data.count, 4))
            for value in [(2, 2), (0x0201, 2), (4, 2), (1, 4), (offset + preview.count, 4), (0x0202, 2), (4, 2), (1, 4), (full.count, 4), (0, 4)] { data += little(value.0, value.1) }
            return data
        }
        return make(make(0).count) + preview + (full ?? Data())
    }

    static func exifJPEG(orientation: Int = 1) -> Data {
        var tags = photo(orientation: orientation)
        tags.exif[0x927C] = .notes(tags.canon)
        let exif = Data("Exif\0\0".utf8) + tiff(tags.main.merging([0x8769: .table(tags.exif)]) { $1 }, thumbnail: jpeg(300, fill: 1))
        return join([Data([0xFF, 0xD8, 0xFF, 0xE1]), big(exif.count + 2, 2), exif,
                     Data([0xFF, 0xC0]), big(11, 2), Data([8]), big(5464, 2), big(8192, 2), Data([1, 0, 0, 0]),
                     Data([0xFF, 0xDA]), big(2, 2), Data(repeating: 7, count: 500)])
    }
}

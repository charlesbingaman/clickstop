import Foundation

/// The tags of a TIFF block, the form in which cameras write a photo's notes.
struct TIFFBlock {
    struct Entry {
        let type: Int
        let count: Int
        /// Where the value starts in the block.
        let place: Int
    }

    typealias Tags = [Int: Entry]

    let bytes: ByteBlock
    let firstTable: Int

    private static let sizes = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 13: 4]

    init?(_ data: Data) {
        guard data.count >= 8 else { return nil }
        let start = [UInt8](data.prefix(4))
        guard start == [0x49, 0x49, 0x2A, 0] || start == [0x4D, 0x4D, 0, 0x2A] else { return nil }
        bytes = ByteBlock(data, isLittleEndian: start[0] == 0x49)
        guard let first = bytes.u32(4) else { return nil }
        firstTable = first
    }

    /// The tags of one table, and where the next table starts.
    func table(at place: Int) -> (tags: Tags, next: Int?) {
        guard let count = bytes.u16(place), count <= 1000 else { return ([:], nil) }
        var tags: Tags = [:]
        for index in 0..<count {
            let row = place + 2 + index * 12
            guard let tag = bytes.u16(row), let type = bytes.u16(row + 2), let count = bytes.u32(row + 4),
                  let size = Self.sizes[type], count <= bytes.count else { continue }
            guard let value = size * count <= 4 ? row + 8 : bytes.u32(row + 8), tags[tag] == nil else { continue }
            tags[tag] = Entry(type: type, count: count, place: value)
        }
        let next = bytes.u32(place + 2 + count * 12)
        return (tags, next == 0 ? nil : next)
    }

    func number(_ entry: Entry?, _ index: Int = 0) -> Double? {
        guard let entry, index < entry.count, let size = Self.sizes[entry.type] else { return nil }
        let place = entry.place + index * size
        switch entry.type {
        case 1, 7: return bytes.u8(place).map(Double.init)
        case 3: return bytes.u16(place).map(Double.init)
        case 8: return bytes.s16(place).map(Double.init)
        case 4, 13: return bytes.u32(place).map(Double.init)
        case 9: return bytes.s32(place).map(Double.init)
        case 5:
            guard let top = bytes.u32(place), let bottom = bytes.u32(place + 4), bottom != 0 else { return nil }
            return Double(top) / Double(bottom)
        case 10:
            guard let top = bytes.s32(place), let bottom = bytes.s32(place + 4), bottom != 0 else { return nil }
            return Double(top) / Double(bottom)
        default: return nil
        }
    }

    func integer(_ entry: Entry?) -> Int? { number(entry).map { Int($0) } }

    func text(_ entry: Entry?) -> String? {
        guard let entry, entry.type == 2 else { return nil }
        return bytes.text(entry.place, entry.count).flatMap { $0.isEmpty ? nil : $0 }
    }
}

import Foundation

/// Reads small parts of a file. A photo of 50 MB gives its notes and previews in a few of these,
/// and unlike a mapped file it cannot crash the app when a drive is unplugged.
final class ByteSource {
    private let file: FileHandle?
    private let memory: Data
    let count: Int

    init?(_ url: URL) {
        guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return nil }
        self.file = file
        memory = Data()
        count = Int(size)
    }

    init(_ data: Data) {
        file = nil
        memory = Data(data)
        count = data.count
    }

    deinit { try? file?.close() }

    /// Nil unless every byte is there.
    func read(at offset: Int, count wanted: Int) -> Data? {
        guard offset >= 0, wanted > 0, wanted <= count, offset <= count - wanted else { return nil }
        guard let file else { return Data(memory[offset..<offset + wanted]) }
        guard (try? file.seek(toOffset: UInt64(offset))) != nil,
              let data = try? file.read(upToCount: wanted), data.count == wanted else { return nil }
        return data
    }
}

/// Numbers in a block of bytes that starts at index 0. Reading past the end gives nil.
struct ByteBlock {
    let data: Data
    var isLittleEndian = false

    init(_ data: Data, isLittleEndian: Bool = false) {
        self.data = data.startIndex == 0 ? data : Data(data)
        self.isLittleEndian = isLittleEndian
    }

    var count: Int { data.count }

    func u8(_ at: Int) -> Int? { at >= 0 && at < count ? Int(data[at]) : nil }

    func u16(_ at: Int) -> Int? {
        guard at >= 0, at <= count - 2 else { return nil }
        let (a, b) = (Int(data[at]), Int(data[at + 1]))
        return isLittleEndian ? b << 8 | a : a << 8 | b
    }

    func s16(_ at: Int) -> Int? { u16(at).map { $0 > 0x7FFF ? $0 - 0x10000 : $0 } }

    func u32(_ at: Int) -> Int? {
        guard let first = u16(at), let second = u16(at + 2) else { return nil }
        return isLittleEndian ? second << 16 | first : first << 16 | second
    }

    func s32(_ at: Int) -> Int? { u32(at).map { $0 > 0x7FFF_FFFF ? $0 - 0x1_0000_0000 : $0 } }

    /// Sizes above what a file can have give nil.
    func u64(_ at: Int) -> Int? {
        guard let first = u32(at), let second = u32(at + 4) else { return nil }
        let (high, low) = isLittleEndian ? (second, first) : (first, second)
        return high < 0x8000_0000 ? high << 32 | low : nil
    }

    func text(_ at: Int, _ length: Int) -> String? {
        guard at >= 0, length >= 0, length <= count, at <= count - length else { return nil }
        return String(data: data[at..<at + length].prefix { $0 != 0 }, encoding: .utf8)?.trimmingCharacters(in: .whitespaces)
    }
}

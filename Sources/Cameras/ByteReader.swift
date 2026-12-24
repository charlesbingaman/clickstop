import Foundation

/// Bounds-checked little-endian reads, independent of the Data's start index.
package struct ByteReader {
    private let data: Data
    package init(_ data: Data) { self.data = data }
    package var count: Int { data.count }

    package func bytes(_ offset: Int, _ length: Int) -> Data? {
        guard offset >= 0, length >= 0, offset <= data.count, length <= data.count - offset else { return nil }
        let start = data.startIndex + offset
        return data[start..<(start + length)]
    }

    package func u16(_ offset: Int) -> UInt16? { integer(offset) }
    package func u32(_ offset: Int) -> UInt32? { integer(offset) }
    package func u64(_ offset: Int) -> UInt64? { integer(offset) }

    private func integer<T: FixedWidthInteger>(_ offset: Int) -> T? {
        bytes(offset, MemoryLayout<T>.size)?.reversed().reduce(T.zero) { ($0 << 8) | T($1) }
    }

    /// A big-endian number, as in the boxes of a CR3 file.
    package func bigEndian(_ offset: Int, bytes length: Int) -> Int? {
        bytes(offset, length).flatMap { Int(exactly: $0.reduce(UInt64.zero) { $0 << 8 | UInt64($1) }) }
    }

    /// An ASCII string that ends at a zero byte or at the end of the data.
    package func cString(_ offset: Int) -> String? {
        guard offset < count, let rest = bytes(offset, count - offset) else { return nil }
        return String(decoding: rest.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// A PTP string: a character count, then UTF-16 with a terminator.
    package func ptpString(_ offset: Int) -> String? {
        guard let length = bytes(offset, 1)?.first,
              bytes(offset + 1, Int(length) * 2) != nil else { return nil }
        let units = (0..<Int(length)).compactMap { u16(offset + 1 + $0 * 2) }
        return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
    }
}

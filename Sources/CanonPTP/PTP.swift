import Foundation

/// A completed PTP transaction.
public struct PTPReply: Sendable, Equatable {
    public var code: UInt16
    public var parameters: [UInt32]
    public var data: Data

    public init(code: UInt16, parameters: [UInt32] = [], data: Data = Data()) {
        self.code = code
        self.parameters = parameters
        self.data = data
    }
}

/// Carries PTP transactions to a camera, one at a time.
public protocol PTPTransport: Sendable {
    func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply
}

public enum PTPOperation {
    public static let getObjectInfo: UInt16 = 0x1008
}

public enum PTPResponse {
    public static let ok: UInt16 = 0x2001
    public static let deviceBusy: UInt16 = 0x2019
    /// Canon: the live view stream has no frame to hand over yet.
    public static let canonNotReady: UInt16 = 0xA102
}

public enum CameraError: Error, Equatable, LocalizedError {
    case refused(operation: UInt16, response: UInt16)
    case malformedReply
    case noReply
    case disconnected
    /// The computer's camera support reported a fault, in its own words.
    case linkFailed(String)
    /// The camera would not fire while it was asked to focus first.
    case notFocused
    case shortTransfer(expected: Int, received: Int)

    public var errorDescription: String? {
        switch self {
        case .refused(let operation, PTPResponse.deviceBusy):
            return "The camera is busy (operation \(hex(operation)))."
        case .refused(let operation, let response):
            return "The camera refused operation \(hex(operation)) with response \(hex(response))."
        case .malformedReply: return "The camera sent a reply that could not be read."
        case .noReply: return "The camera stopped answering."
        case .disconnected: return "The camera is disconnected."
        case .linkFailed(let reason): return reason
        case .notFocused:
            return "The camera would not fire. It probably could not focus, as in dim light or with the lens cap on."
        case .shortTransfer(let expected, let received):
            return "The photo is incomplete: \(received) of \(expected) bytes arrived."
        }
    }

    /// Whether the link itself failed. After a refusal or an unreadable reply the camera still
    /// answers, so the next command can work. After these faults, only a new connection helps.
    public static func isLinkLost(_ error: any Error) -> Bool {
        switch error as? CameraError {
        case .noReply, .disconnected, .linkFailed: true
        case .refused, .malformedReply, .notFocused, .shortTransfer, nil: false
        }
    }

    private func hex(_ value: UInt16) -> String { "0x" + String(value, radix: 16, uppercase: true) }
}

/// The 12-byte header plus parameters that PTP puts around commands and responses.
public enum PTPContainer {
    static let commandType: UInt16 = 1
    static let responseType: UInt16 = 3

    public static func command(_ operation: UInt16, transaction: UInt32, _ parameters: [UInt32]) -> Data {
        var data = Data()
        data.append(le: UInt32(12 + parameters.count * 4))
        data.append(le: commandType)
        data.append(le: operation)
        data.append(le: transaction)
        parameters.forEach { data.append(le: $0) }
        return data
    }

    /// Returns nil unless the bytes are exactly one PTP response container.
    public static func response(_ data: Data) -> (code: UInt16, parameters: [UInt32])? {
        let reader = ByteReader(data)
        guard let length = reader.u32(0), Int(length) == data.count, (12...32).contains(data.count),
              data.count % 4 == 0, reader.u16(4) == responseType, let code = reader.u16(6)
        else { return nil }
        return (code, stride(from: 12, to: data.count, by: 4).compactMap(reader.u32))
    }
}

/// Bounds-checked little-endian reads, independent of the Data's start index.
struct ByteReader {
    private let data: Data
    init(_ data: Data) { self.data = data }
    var count: Int { data.count }

    func bytes(_ offset: Int, _ length: Int) -> Data? {
        guard offset >= 0, length >= 0, offset <= data.count, length <= data.count - offset else { return nil }
        let start = data.startIndex + offset
        return data[start..<(start + length)]
    }

    func u16(_ offset: Int) -> UInt16? { integer(offset) }
    func u32(_ offset: Int) -> UInt32? { integer(offset) }
    func u64(_ offset: Int) -> UInt64? { integer(offset) }

    private func integer<T: FixedWidthInteger>(_ offset: Int) -> T? {
        bytes(offset, MemoryLayout<T>.size)?.reversed().reduce(T.zero) { ($0 << 8) | T($1) }
    }

    /// A big-endian number, as in the boxes of a CR3 file.
    func bigEndian(_ offset: Int, bytes length: Int) -> Int? {
        bytes(offset, length).flatMap { Int(exactly: $0.reduce(UInt64.zero) { $0 << 8 | UInt64($1) }) }
    }

    /// An ASCII string that ends at a zero byte or at the end of the data.
    func cString(_ offset: Int) -> String? {
        guard offset < count, let rest = bytes(offset, count - offset) else { return nil }
        return String(decoding: rest.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// A PTP string: a character count, then UTF-16 with a terminator.
    func ptpString(_ offset: Int) -> String? {
        guard let length = bytes(offset, 1)?.first,
              bytes(offset + 1, Int(length) * 2) != nil else { return nil }
        let units = (0..<Int(length)).compactMap { u16(offset + 1 + $0 * 2) }
        return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
    }
}

extension Data {
    public mutating func append<T: FixedWidthInteger>(le value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

@_exported import Cameras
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
    public static let getDeviceInfo: UInt16 = 0x1001
    public static let getObjectInfo: UInt16 = 0x1008
}

public enum PTPResponse {
    public static let ok: UInt16 = 0x2001
    public static let deviceBusy: UInt16 = 0x2019
    /// Canon: the live view stream has no frame to hand over yet.
    public static let canonNotReady: UInt16 = 0xA102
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

/// What a camera says about itself in the standard way.
struct DeviceInfo: Equatable {
    var operations: Set<UInt16> = []
    var model = ""

    init() {}

    init?(_ data: Data) {
        let reader = ByteReader(data)
        guard let note = reader.bytes(8, 1)?.first else { return nil }
        var offset = 9 + Int(note) * 2 + 2
        func numbers() -> [UInt16]? {
            guard let count = reader.u32(offset), reader.bytes(offset + 4, Int(count) * 2) != nil else { return nil }
            defer { offset += 4 + Int(count) * 2 }
            return (0..<Int(count)).compactMap { reader.u16(offset + 4 + $0 * 2) }
        }
        guard let operations = numbers(), numbers() != nil, numbers() != nil, numbers() != nil, numbers() != nil,
              let maker = reader.bytes(offset, 1)?.first else { return nil }
        self.operations = Set(operations)
        model = reader.ptpString(offset + 1 + Int(maker) * 2) ?? ""
    }
}

extension Data {
    public mutating func append<T: FixedWidthInteger>(le value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

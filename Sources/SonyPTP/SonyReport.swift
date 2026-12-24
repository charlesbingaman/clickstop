import Foundation

/// One thing that the camera reports about itself: its value now, and what else it could be.
public struct SonyEntry: Sendable, Equatable {
    /// How the numbers are stored, as PTP counts it: 1 for a signed byte, 2 for a byte, and so on.
    public var type: UInt16
    /// Whether the camera takes a new value as it is.
    public var isDirect: Bool
    public var state: State
    public var value: Int64
    /// In the camera's own order, which is also the order that a dial goes through.
    public var choices: [Int64] = []
    public var range: Range?
    /// Only for the few entries that are words.
    public var text: String?

    public enum State: UInt8, Sendable {
        /// The camera has it, but not now.
        case off = 0
        case on = 1
        /// The camera chooses it, or it is turned on the body.
        case shown = 2
    }

    public struct Range: Sendable, Equatable {
        public let low: Int64, high: Int64, step: Int64

        public init(low: Int64, high: Int64, step: Int64) { (self.low, self.high, self.step) = (low, high, step) }
    }

    public init(type: UInt16, isDirect: Bool = true, state: State = .on, value: Int64, choices: [Int64] = [], range: Range? = nil) {
        (self.type, self.isDirect, self.state, self.value, self.choices, self.range) = (type, isDirect, state, value, choices, range)
    }

    /// A value in the form that the camera takes it in.
    func data(_ value: Int64) -> Data { Self.data(value, type: type) }

    static func data(_ value: Int64, type: UInt16) -> Data {
        var data = Data()
        for byte in 0..<(size(of: type) ?? 0) { data.append(UInt8(truncatingIfNeeded: value >> (8 * min(byte, 7)))) }
        return data
    }

    static func size(of type: UInt16) -> Int? { (1...10).contains(type) ? [1, 1, 2, 2, 4, 4, 8, 8, 16, 16][Int(type) - 1] : nil }
}

/// The reply that holds everything at once.
public struct SonyReport: Sendable, Equatable {
    /// By code, also those that this app does not know.
    public private(set) var entries: [UInt16: SonyEntry] = [:]
    public private(set) var order: [UInt16] = []
    /// False when the reply ended early or held something unknown. What came before that still counts.
    public private(set) var isWhole = false

    public init?(_ data: Data) {
        let reader = ByteReader(data)
        guard let count = reader.u32(0), reader.u32(4) != nil else { return nil }
        var place = Place(reader: reader, offset: 8)
        while order.count < count, place.offset < data.count {
            guard let code = place.number(4), let type = place.number(4), let access = place.number(2), let state = place.number(2),
                  let entry = place.entry(type: UInt16(type), access: UInt8(access), state: UInt8(state)) else { return }
            entries[UInt16(code)] = entry
            order.append(UInt16(code))
        }
        isWhole = order.count == count
    }

    private struct Place {
        let reader: ByteReader
        var offset: Int

        /// The next number, of the given PTP type.
        mutating func number(_ type: UInt16) -> Int64? {
            guard let size = SonyEntry.size(of: type), let bytes = reader.bytes(offset, size) else { return nil }
            offset += size
            var value: UInt64 = 0
            for (index, byte) in bytes.prefix(8).enumerated() { value |= UInt64(byte) << (8 * UInt64(index)) }
            let bits = min(size, 8) * 8
            // The odd types are signed.
            guard type % 2 == 1, bits < 64, value >> UInt64(bits - 1) == 1 else { return Int64(bitPattern: value) }
            return Int64(bitPattern: value | (.max << UInt64(bits)))
        }

        private mutating func text() -> String? {
            guard let length = reader.bytes(offset, 1)?.first, let text = reader.ptpString(offset) else { return nil }
            offset += 1 + Int(length) * 2
            return text
        }

        /// A list as a value is not used by anything here, so only its end is found.
        private mutating func skipList(of type: UInt16) -> Bool {
            guard let count = reader.u32(offset), let size = SonyEntry.size(of: type), reader.bytes(offset + 4, Int(count) * size) != nil else { return false }
            offset += 4 + Int(count) * size
            return true
        }

        private mutating func list(of type: UInt16) -> [Int64]? {
            guard let count = reader.u16(offset) else { return nil }
            offset += 2
            var values: [Int64] = []
            for _ in 0..<count {
                guard let value = number(type) else { return nil }
                values.append(value)
            }
            return values
        }

        mutating func entry(type: UInt16, access: UInt8, state: UInt8) -> SonyEntry? {
            var entry = SonyEntry(type: type, isDirect: access & 1 == 1, state: .init(rawValue: state) ?? .shown, value: 0)
            if type == 0xFFFF {
                guard text() != nil, let now = text() else { return nil }
                entry.text = now
            } else if type & 0x4000 != 0 {
                guard skipList(of: type & 0xFFF), skipList(of: type & 0xFFF) else { return nil }
            } else {
                guard number(type) != nil, let now = number(type) else { return nil }
                entry.value = now
            }
            guard let form = number(2) else { return nil }
            switch form {
            case 1:
                guard let low = number(type), let high = number(type), let step = number(type) else { return nil }
                entry.range = .init(low: low, high: high, step: step)
            case 2:
                guard let values = list(of: type) else { return nil }
                entry.choices = values
                // Cameras from 2024 on list twice: everything that exists, then what can be chosen now. The next entry
                // would begin with its code, which is never this small.
                if let next = reader.u16(offset), next < 0x200 {
                    guard let values = list(of: type) else { return nil }
                    entry.choices = values
                }
            default: break
            }
            return entry
        }
    }
}

/// What the camera says when it is asked what it can do.
struct SonyAbilities: Equatable {
    var version: UInt16 = 0
    var properties: Set<UInt16> = []
    var controls: Set<UInt16> = []

    init() {}

    init?(_ data: Data) {
        let reader = ByteReader(data)
        guard let version = reader.u16(0) else { return nil }
        self.version = version
        var offset = 2
        func codes() -> Set<UInt16> {
            guard let count = reader.u32(offset), count < 4096, reader.bytes(offset + 4, Int(count) * 2) != nil else { return [] }
            defer { offset += 4 + Int(count) * 2 }
            return Set((0..<Int(count)).compactMap { reader.u16(offset + 4 + $0 * 2) })
        }
        properties = codes()
        controls = codes()
    }

    func has(_ control: SonyControl) -> Bool { controls.contains(control.rawValue) || properties.contains(control.rawValue) }
}

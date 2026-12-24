import Cameras
import Foundation

/// What the camera shows on its own displays while it meters: the shutter speed, aperture and ISO it
/// would use now. The properties of the same names keep what was last chosen by hand.
enum CanonDisplay {
    /// Shutter speed, aperture and ISO. Everything else on the display is not asked for.
    static let wanted: UInt32 = 0x000E

    /// How many bytes each entry has, in the order of the mask's bits. It depends on the version of the display.
    private static func sizes(_ version: UInt32) -> [Int]? {
        switch version {
        case 0x07...0x0E: [2, 6, 5, 4]
        case 0x0F, 0x10: [2, 7, 6, 4]
        case 0x11: [2, 7, 6, 6]
        case 0x12: [2, 7, 9, 6]
        case 0x13: [2, 7, 9, 7]
        case 0x14...: [2, 9, 9, 7]
        default: nil
        }
    }

    /// - Parameter body: a length, a mask of what follows, and the entries.
    static func read(_ body: Data, version: UInt32) -> [CanonProperty: Reading] {
        let reader = ByteReader(body)
        guard let sizes = sizes(version), let mask = reader.u16(4) else { return [:] }
        var readings: [CanonProperty: Reading] = [:]
        var offset = 8
        for (bit, size) in sizes.enumerated() where mask & (1 << UInt16(bit)) != 0 {
            guard let entry = reader.bytes(offset, size).map({ [UInt8]($0) }) else { break }
            offset += size
            switch bit {
            case 1: readings[.shutterSpeed] = Reading(code: UInt32(entry[version >= 0x14 ? 7 : 5]), isLit: entry[0] != 0)
            case 2: readings[.aperture] = Reading(code: UInt32(entry[version >= 0x12 ? 7 : 4]), isLit: entry[0] != 0)
            case 3: readings[.iso] = Reading(code: UInt32(entry[3]), isLit: entry[0] != 0)
            default: break
            }
        }
        return readings
    }

    struct Reading: Sendable, Equatable {
        let code: UInt32
        /// The first byte. It is assumed to be 0 while the meter rests, which no camera has confirmed yet.
        let isLit: Bool
    }
}

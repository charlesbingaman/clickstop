import Foundation

/// Canon EOS operation codes. Canon does not publish these. They are documented
/// by the libgphoto2 project (see NOTICE.md).
public enum CanonOperation {
    public static let getPartialObject: UInt16 = 0x101B
    public static let setProperty: UInt16 = 0x9110
    public static let setRemoteMode: UInt16 = 0x9114
    public static let setEventMode: UInt16 = 0x9115
    public static let getEvents: UInt16 = 0x9116
    public static let transferComplete: UInt16 = 0x9117
    public static let hostCapacity: UInt16 = 0x911A
    public static let keepDeviceOn: UInt16 = 0x911D
    public static let requestProperty: UInt16 = 0x9127
    public static let releaseOn: UInt16 = 0x9128
    public static let releaseOff: UInt16 = 0x9129
    public static let getLiveView: UInt16 = 0x9153
    public static let zoom: UInt16 = 0x9158
}

public enum CanonProperty: UInt32, Sendable, CaseIterable {
    case aperture = 0xD101
    case shutterSpeed = 0xD102
    case iso = 0xD103
    case exposureCompensation = 0xD104
    case exposureMode = 0xD105
    /// 3 is manual focus.
    case focusMode = 0xD108
    case whiteBalance = 0xD109
    case availableShots = 0xD11B
    case captureDestination = 0xD11C
    case liveViewOutput = 0xD1B0
    case liveViewMode = 0xD1B1

    /// The controls that appear in the exposure panel.
    public static let exposureControls: [CanonProperty] = [.shutterSpeed, .aperture, .iso, .exposureCompensation, .whiteBalance]

    /// The shooting modes to offer, in the order photographers know them. Bulb, movie and
    /// the automatic scenes are left out because the app cannot run them properly yet.
    /// - Parameter offered: the list the camera sent, if any.
    public static func shootingModes(offered: [UInt32], camera: String) -> [UInt32] {
        let supported: [UInt32] = [3, 2, 1, 0, 0x37, 7, 0x10, 0x11] // M, Av, Tv, P, Fv, C1 to C3
        // These bodies have no mode dial to overrule the computer, so ask even without a list.
        let hasNoDial = camera.contains("EOS R5")
        if offered.isEmpty { return hasNoDial ? Array(supported.prefix(5)) : [] }
        return supported.filter(offered.contains)
    }

    var valueSize: Int {
        switch self {
        case .availableShots, .captureDestination, .liveViewOutput: return 4
        default: return 2
        }
    }
}

/// A photo that exists on the camera and has not been copied yet.
public struct CameraObject: Sendable, Equatable {
    public var handle: UInt32
    public var format: UInt16
    public var size: Int
    public var name: String?
    /// True when the photo is only in the camera's memory, waiting for the computer.
    public var isHeldForHost: Bool

    static let folderFormat: UInt16 = 0x3001

    public init(handle: UInt32, format: UInt16, size: Int, name: String?, isHeldForHost: Bool) {
        self.handle = handle
        self.format = format
        self.size = size
        self.name = name
        self.isHeldForHost = isHeldForHost
    }

    public var fileName: String {
        if let name, !name.isEmpty { return name }
        let ext = [0x3801: "JPG", 0xB103: "CR2", 0xB108: "CR3", 0xB10B: "HIF"][Int(format)] ?? "BIN"
        return "IMG_" + String(handle, radix: 16, uppercase: true) + "." + ext
    }
}

public enum CanonEvent: Sendable, Equatable {
    case propertyChanged(UInt32, Data)
    case choicesChanged(UInt32, [UInt32])
    case objectReady(CameraObject)
    case shuttingDown
    case other(UInt32)

    /// Splits the reply to `getEvents` into events. Unreadable records are
    /// reported as `.other`, and a record that overruns the data ends the list.
    public static func parse(_ data: Data) -> [CanonEvent] {
        let all = ByteReader(data)
        var events: [CanonEvent] = []
        var offset = 0
        while let size = all.u32(offset), let code = all.u32(offset + 4), size >= 8 {
            if size == 8 && code == 0 { break }
            guard let record = all.bytes(offset, Int(size)) else { break }
            events.append(parse(code, ByteReader(record)) ?? .other(code))
            offset += Int(size)
        }
        return events
    }

    private static func parse(_ code: UInt32, _ r: ByteReader) -> CanonEvent? {
        switch code {
        case 0xC189:
            guard let id = r.u32(8), let value = r.bytes(12, r.count - 12) else { return nil }
            return .propertyChanged(id, Data(value))
        case 0xC18A:
            guard let id = r.u32(8), r.u32(12) == 3, let count = r.u32(16),
                  Int(count) <= (r.count - 20) / 4 else { return nil }
            return .choicesChanged(id, (0..<Int(count)).compactMap { r.u32(20 + $0 * 4) })
        case 0xC181: // saved to the card, 32-bit size
            return object(r, format: 0x10, size: r.u32(0x1C).map(Int.init), name: r.cString(0x28), held: false)
        case 0xC1A7: // saved to the card, newer bodies
            return object(r, format: 0x10, size: r.u32(0x1C).map(Int.init), name: r.cString(0x2C), held: false)
        case 0xC1B6: // saved to the card, long file name
            return object(r, format: 0x10, size: r.u64(0x1C).flatMap(Int.init(exactly:)),
                          name: r.ptpString(0x30), held: false)
        case 0xC186, 0xC1A9: // held in memory for the computer
            return object(r, format: 0x0C, size: r.u32(0x14).map(Int.init), name: r.cString(0x1C), held: true)
        case 0xC1B8:
            return object(r, format: 0x0C, size: r.u32(0x14).map(Int.init), name: nil, held: true)
        case 0xC18D:
            return .shuttingDown
        default:
            return nil
        }
    }

    private static func object(_ r: ByteReader, format: Int, size: Int?, name: String?, held: Bool) -> CanonEvent? {
        guard let handle = r.u32(8), let format = r.u16(format), let size,
              format != CameraObject.folderFormat else { return nil }
        return .objectReady(CameraObject(handle: handle, format: format, size: size, name: name, isHeldForHost: held))
    }
}

public enum LiveView {
    /// Returns the JPEG inside a live view reply, which is a list of
    /// length-and-type prefixed segments.
    public static func jpeg(in data: Data) -> Data? {
        let reader = ByteReader(data)
        var offset = 0
        while let length = reader.u32(offset), let type = reader.u32(offset + 4), length >= 8 {
            guard let body = reader.bytes(offset + 8, Int(length) - 8) else { return nil }
            if [1, 9, 11].contains(type) { return Data(body) }
            offset += Int(length)
        }
        return nil
    }
}

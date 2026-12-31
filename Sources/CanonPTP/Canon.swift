@_exported import PTP
import Foundation

extension PTPResponse {
    /// The live view stream has no frame to hand over yet.
    public static let canonNotReady: UInt16 = 0xA102
}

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
    /// Takes one photo at once, on bodies from before 2009 that have no `releaseOn`. Answers with a number, 0 if it did.
    public static let release: UInt16 = 0x910F
    /// The button: 1 halfway, 2 the rest of the way, and 3 both together for an EOS M.
    public static let releaseOn: UInt16 = 0x9128
    public static let releaseOff: UInt16 = 0x9129
    public static let startBulb: UInt16 = 0x9125
    public static let endBulb: UInt16 = 0x9126
    /// 1 lets the computer choose the shooting mode in place of the mode dial, which does nothing meanwhile. 0 gives it back.
    public static let overruleDial: UInt16 = 0x9088
    /// Asks for reports of what the camera shows on its displays.
    public static let reportDisplay: UInt16 = 0x913D
    public static let movieModeOn: UInt16 = 0x9133
    public static let movieModeOff: UInt16 = 0x9134
    /// 1 asks for the roll and pitch of the camera with each live view picture, 0 ends it.
    public static let reportLevel: UInt16 = 0x913E
    public static let getLiveView: UInt16 = 0x9153
    public static let focus: UInt16 = 0x9154
    public static let moveFocus: UInt16 = 0x9155
    public static let zoom: UInt16 = 0x9158
    public static let zoomPosition: UInt16 = 0x9159
    public static let depthPreview: UInt16 = 0x9156
    public static let focusPoint: UInt16 = 0x915B
    public static let endFocus: UInt16 = 0x9160
}

public enum CanonProperty: UInt32, Sendable, CaseIterable {
    case aperture = 0xD101
    case shutterSpeed = 0xD102
    case iso = 0xD103
    case exposureCompensation = 0xD104
    case exposureMode = 0xD105
    /// What the mode dial stands on, on newer bodies. With `overruleDial` it can be set.
    case modeDial = 0xD138
    case drive = 0xD106
    case metering = 0xD107
    /// 3 is manual focus.
    case focusMode = 0xD108
    case whiteBalance = 0xD109
    case kelvin = 0xD10A
    case pictureStyle = 0xD110
    case battery = 0xD111
    case availableShots = 0xD11B
    case captureDestination = 0xD11C
    case quality = 0xD120
    case focusArea = 0xD1BA
    case liveViewOutput = 0xD1B0
    case liveViewMode = 0xD1B1
    /// 1 while the lens is closed to the chosen aperture.
    case depthPreview = 0xD1B2
    /// 4 while a movie goes to the card, 0 otherwise.
    case recording = 0xD1B8
    /// How reports of the camera's displays are laid out.
    case displayVersion = 0xD199
    case colorSpace = 0xD10F
    case aspectRatio = 0xD194
    case noiseReduction = 0xD178
    case autoLighting = 0xD1C1
    case shutterType = 0xD21A
    case silentShutter = 0xD129
    case continuousFocus = 0xD1C9
    case reviewTime = 0xD1A9
    case autoPowerOff = 0xD114

    /// The shooting modes to offer, in the order photographers know them. Bulb, movie and
    /// the automatic scenes are left out because the app cannot run them properly yet.
    /// - Parameter offered: the list the camera sent, if any.
    public static func shootingModes(offered: [UInt32], camera: String) -> [UInt32] {
        let supported: [UInt32] = [3, 2, 1, 0, 0x37, 7, 0x10, 0x11] // M, Av, Tv, P, Fv, C1 to C3
        // These bodies have no mode dial to overrule the computer, so ask even without a list.
        let hasNoDial = camera.contains("EOS R5") || ["EOS R", "EOS R1", "EOS R3"].contains(CameraModel.canon(camera)?.name)
        if offered.isEmpty { return hasNoDial ? Array(supported.prefix(5)) : [] }
        return supported.filter(offered.contains)
    }

    var valueSize: Int {
        switch self {
        case .availableShots, .captureDestination, .liveViewOutput, .kelvin, .focusArea, .displayVersion,
             .aspectRatio, .autoLighting, .shutterType, .silentShutter, .continuousFocus, .autoPowerOff: return 4
        default: return 2
        }
    }
}

public enum CanonEvent: Sendable, Equatable {
    case propertyChanged(UInt32, Data)
    case choicesChanged(UInt32, [UInt32])
    case objectReady(CameraObject)
    /// The camera's displays show something else. How to read it depends on the camera.
    case displayChanged(Data)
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
        case 0xC18A where r.u32(8) == CanonProperty.quality.rawValue:
            guard r.u32(12) == 3, let count = r.u32(16), count < 200 else { return nil }
            var offset = 20
            let choices = (0..<Int(count)).compactMap { _ in ImageQuality(r, at: &offset)?.code }
            return choices.count == Int(count) ? .choicesChanged(CanonProperty.quality.rawValue, choices) : nil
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
        case 0xC1A5:
            return r.bytes(8, r.count - 8).map { .displayChanged(Data($0)) }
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
    /// Reads a live view reply, which is a list of length-and-type prefixed segments.
    /// - Parameter sensor: the size the camera counts focus places in.
    public static func frame(in data: Data, sensor: CGSize? = nil) -> LiveFrame? {
        let reader = ByteReader(data)
        var offset = 0
        var jpeg: Data?, focus: [FocusFrame] = [], level: CameraLevel?
        while let length = reader.u32(offset), let type = reader.u32(offset + 4), length >= 8 {
            guard let body = reader.bytes(offset + 8, Int(length) - 8) else { break }
            switch type {
            case 1, 9, 11: jpeg = jpeg ?? Data(body)
            case 8: if let sensor { focus = frames(ByteReader(body), sensor) }
            case levelPart: level = Self.level(Data(body))
            default: break
            }
            offset += Int(length)
        }
        return jpeg.map { LiveFrame(jpeg: $0, focus: focus, level: level) }
    }

    static let levelPart: UInt32 = 0x10

    /// Whether it is measuring, how the camera thinks it is held, then its roll and pitch in hundredths of a degree from 0 to 360.
    /// The second number differs between descriptions of Canon's protocol, so only the angles are used.
    static func level(_ body: Data) -> CameraLevel? {
        let reader = ByteReader(body)
        guard reader.u32(0) == 2, let roll = reader.u32(8), let pitch = reader.u32(12), max(roll, pitch) <= 36_000 else { return nil }
        func degrees(_ value: UInt32) -> Double { Double(value) / 100 - (value > 18_000 ? 360 : 0) }
        return CameraLevel(roll: degrees(roll), pitch: degrees(pitch))
    }

    /// Everything in a live view reply apart from the picture. Most of it is not understood yet.
    static func parts(of data: Data) -> [(type: UInt32, body: Data)] {
        let reader = ByteReader(data)
        var offset = 0, parts: [(type: UInt32, body: Data)] = []
        while let length = reader.u32(offset), let type = reader.u32(offset + 4), length >= 8,
              let body = reader.bytes(offset + 8, Int(length) - 8) {
            if ![1, 9, 11].contains(type) { parts.append((type, Data(body))) }
            offset += Int(length)
        }
        return parts
    }

    /// A count, then for each frame its state, its kind, and its left, top, width and height.
    private static func frames(_ reader: ByteReader, _ sensor: CGSize) -> [FocusFrame] {
        let count = min(Int(reader.u32(0) ?? 0), (reader.count - 4) / 24)
        guard count > 0 else { return [] }
        return (0..<count).compactMap { index in
            let numbers = (0..<6).compactMap { reader.u32(4 + index * 24 + $0 * 4) }
            guard numbers.count == 6, numbers[4] > 0, numbers[5] > 0 else { return nil }
            let area = CGRect(x: Double(numbers[2]) / sensor.width, y: Double(numbers[3]) / sensor.height,
                              width: Double(numbers[4]) / sensor.width, height: Double(numbers[5]) / sensor.height)
            guard area.maxX <= 1.01, area.maxY <= 1.01 else { return nil }
            let state: FocusFrame.State = switch numbers[0] {
            case let bits where bits & 0x01 != 0: .focused
            case let bits where bits & 0x04 != 0: .tracking
            case let bits where bits & 0x10 != 0: .chosen
            case let bits where bits & 0x20 != 0: .subject
            default: .idle
            }
            return FocusFrame(area: area, state: state)
        }
    }
}

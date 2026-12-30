import Foundation
import Words

/// How far the live view is turned on screen, clockwise, for a camera that is held upright or hangs over a table.
/// Places are fractions of the picture. Everything on screen counts in the turned picture, the camera in its own.
public enum LiveTurn: Int, Codable, CaseIterable, Sendable {
    case none = 0, right = 90, half = 180, left = 270

    public var name: String {
        switch self {
        case .none: loc("As the Camera Sends It")
        case .right: loc("Rotated Right")
        case .half: loc("Upside Down")
        case .left: loc("Rotated Left")
        }
    }

    /// Whether width and height change places.
    public var isSideways: Bool { self == .right || self == .left }

    public func turned(by degrees: Int) -> LiveTurn { LiveTurn(rawValue: ((rawValue + degrees) % 360 + 360) % 360) ?? .none }

    private var opposite: LiveTurn { turned(by: 360 - 2 * rawValue) }

    /// From the camera's picture to the one on screen.
    public func shown(_ place: CGPoint) -> CGPoint {
        switch self {
        case .none: place
        case .right: CGPoint(x: 1 - place.y, y: place.x)
        case .half: CGPoint(x: 1 - place.x, y: 1 - place.y)
        case .left: CGPoint(x: place.y, y: 1 - place.x)
        }
    }

    /// From the picture on screen to the camera's.
    public func sent(_ place: CGPoint) -> CGPoint { opposite.shown(place) }

    public func shown(_ area: CGRect) -> CGRect {
        let a = shown(CGPoint(x: area.minX, y: area.minY)), b = shown(CGPoint(x: area.maxX, y: area.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    public func sent(_ area: CGRect) -> CGRect { opposite.shown(area) }

    /// The same JPEG with a note that says how to turn it, which every browser follows.
    public func noted(in jpeg: Data) -> Data {
        let orientations: [LiveTurn: UInt8] = [.right: 6, .half: 3, .left: 8]
        guard let orientation = orientations[self], jpeg.count > 4 else { return jpeg }
        let bytes = [UInt8](jpeg.prefix(6))
        guard bytes[0] == 0xFF, bytes[1] == 0xD8 else { return jpeg }
        var place = 2
        // The JFIF segment wants to be first.
        if bytes.count == 6, bytes[2] == 0xFF, bytes[3] == 0xE0 {
            let end = 4 + Int(bytes[4]) << 8 + Int(bytes[5])
            if end <= jpeg.count { place = end }
        }
        let note: [UInt8] = [0xFF, 0xE1, 0, 34, 0x45, 0x78, 0x69, 0x66, 0, 0, // "Exif"
                             0x4D, 0x4D, 0, 42, 0, 0, 0, 8, // a big-endian list of
                             0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0, // one value
                             0, 0, 0, 0]
        return jpeg.prefix(place) + Data(note) + jpeg.dropFirst(place)
    }
}

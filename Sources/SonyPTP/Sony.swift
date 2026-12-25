@_exported import PTP
import Foundation

/// Sony's own commands, for a camera whose USB connection is set to PC Remote. The codes are known from the libgphoto2
/// project (see NOTICE.md). docs/cameras/sony.md says which ones were tried on a real camera.
public enum SonyOperation {
    /// Three steps that let the computer take over.
    public static let connect: UInt16 = 0x9201
    /// Which protocol the camera speaks, and the codes of everything it has.
    public static let getAbilities: UInt16 = 0x9202
    /// Gives a setting a value.
    public static let setProperty: UInt16 = 0x9205
    /// Presses a button of the camera, or turns one of its dials.
    public static let control: UInt16 = 0x9207
    /// Everything the camera has to say about its settings, in one reply.
    public static let getProperties: UInt16 = 0x9209
}

/// Two handles that stand for what is newest.
public enum SonyObject {
    /// The oldest photo that waits in the camera's memory. Reading it takes it out of there. To ask for it while no photo
    /// waits can crash the camera, so `SonyProperty.photosWaiting` must be looked at first, each time.
    public static let photo: UInt32 = 0xFFFF_C001
    public static let liveView: UInt32 = 0xFFFF_C002
}

/// Which of two ways of talking a camera has. Newer ones know both and are asked for the new one.
public enum SonyProtocol: UInt16, Sendable {
    /// Cameras up to 2019. Shutter speed, aperture, ISO and compensation can only be turned in steps, as with a dial.
    case steps = 0x00C8
    /// From 2020 on. Every setting takes its value directly.
    case values = 0x012C
}

/// What a camera reports, and in part lets the computer set.
public enum SonyProperty: UInt16, Sendable, CaseIterable {
    case compression = 0x5004
    case whiteBalance = 0x5005
    case aperture = 0x5007
    case focusMode = 0x500A
    case metering = 0x500B
    case mode = 0x500E
    case exposureCompensation = 0x5010
    case drive = 0x5013
    case dynamicRange = 0xD201
    case imageSize = 0xD203
    case shutterSpeed = 0xD20D
    case kelvin = 0xD20F
    case aspectRatio = 0xD211
    /// 1 not focused, 2 focused, 3 could not focus, 5 to 7 the same while it follows something.
    case focusState = 0xD213
    /// The focal length in millionths of a millimeter.
    case focalLength = 0xD214
    /// The highest bit says that photos can be fetched, the others how many. Without the bit they are still being made.
    case photosWaiting = 0xD215
    /// In percent, -1 if the camera does not know.
    case battery = 0xD218
    /// 1 while a movie is being recorded.
    case recording = 0xD21D
    case iso = 0xD21E
    case liveViewState = 0xD221
    /// Whether photos go to the computer, the card or both. Older bodies do not have it.
    case destination = 0xD222
    case exposureCompensationDirect = 0xD224
    case isoDirect = 0xD226
    /// On some older bodies. The new protocol has something else under this number.
    case shutterSpeedDirect = 0xD229
    case focusArea = 0xD22C
    case creativeStyle = 0xD240
    case shotsLeft = 0xD249
    case jpegQuality = 0xD252
    case fileFormat = 0xD253
    /// 1 lets the computer decide over the camera's own dials.
    case priority = 0xD25A
    /// 1 for photos as they are, 2 for small copies.
    case computerSize = 0xD268
    case silentShutter = 0xD0DB
    case shutterType = 0xD0DF
}

/// What `SonyOperation.control` can press. The camera takes more than is listed here. Three codes of the same kind erase
/// a whole memory card, so only these can be sent, and they stay out of this list on purpose.
public enum SonyControl: UInt16, Sendable, CaseIterable {
    /// The shutter button halfway, which focuses.
    case halfPress = 0xD2C1
    case fullPress = 0xD2C2
    case oneShot = 0xD2C7
    case recordMovie = 0xD2C8
    /// Moves the lens by -7 to 7, away from the camera with positive numbers.
    case moveFocus = 0xD2D1
    /// Zooms a power zoom lens, 1 closer and -1 wider, until it is told 0.
    case zoomLens = 0xD2DD
    /// The place in the picture to focus on, counted in 640 by 480 parts.
    case focusPoint = 0xD2DC
    /// Dials for the older protocol. Each takes how many steps to turn.
    case turnAperture = 0x5007
    case turnCompensation = 0x5010
    case turnShutterSpeed = 0xD20D
    case turnISO = 0xD21E

    static let down: UInt16 = 2, up: UInt16 = 1
}

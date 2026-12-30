#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// What a camera can do beyond its settings. The screens offer only what is listed.
public enum CameraAbility: Sendable, Hashable, CaseIterable {
    /// Magnifies the live view.
    case zoom
    /// Focuses at a place in the picture.
    case focusPoint
    /// Moves the lens in small steps.
    case focusSteps
    /// Keeps the shutter open for as long as the computer says.
    case bulb
    /// Records movies onto its card.
    case movie
    /// Gives its shutter count when asked.
    case shutterCount
    /// Says what it has chosen itself, such as the shutter speed in aperture priority.
    case meter
    /// Closes the lens to the chosen aperture during live view.
    case depthPreview
}

/// Everything known about a connected camera.
public struct CameraStatus: Sendable, Equatable {
    public var values: [CameraSetting: SettingValue] = [:]
    /// What can be chosen now. A setting that the camera controls itself has none.
    public var choices: [CameraSetting: [SettingValue]] = [:]
    /// What the camera would use for a photo now, by its meter.
    public var metered: [CameraSetting: Metered] = [:]
    public var abilities: Set<CameraAbility> = []
    public var photosLeft: Int?
    /// In percent, as roughly as the camera gives it.
    public var battery: Int?
    public var shutterCount: ShutterCount?
    public var isRecording = false
    /// False for a camera that hands its photos to the computer only, so that they exist nowhere else.
    public var keepsPhotosOnCard = true
    /// Whether the computer can move the lens on manual focus too. On others the lens follows only the ring then.
    public var movesLensOnManual = false

    public init() {}

    public struct Metered: Sendable, Equatable {
        public let value: SettingValue
        /// False when the meter rests, so that the value can be an old one.
        public let isLive: Bool
        /// Everything the camera can choose from, from the most light to the least. Empty if it does not say.
        public let scale: [SettingValue]

        public init(value: SettingValue, isLive: Bool, scale: [SettingValue] = []) {
            self.value = value
            self.isLive = isLive
            self.scale = scale
        }
    }

    /// Whether one press takes one photo at once: no burst, no timer, no bracket. A camera that does not say so gets the benefit of the doubt.
    public var isSingle: Bool { values[.drive].map { ["Single", "Single Silent"].contains($0.name) } ?? true }
    public var isContinuous: Bool { values[.drive]?.name.localizedCaseInsensitiveContains("continuous") == true }
}

/// What the camera says about its own wear.
public enum ShutterCount: Sendable, Equatable {
    case exact(UInt32)
    /// Two numbers, each rounded up to the next thousand: how often the mechanical shutter
    /// moved, and every photo including electronic ones.
    case upTo(mechanical: UInt32, total: UInt32)
}

/// A photo that exists on the camera and has not been copied yet.
public struct CameraObject: Sendable, Equatable {
    public var handle: UInt32
    public var format: UInt16
    public var size: Int
    public var name: String?
    /// True when the photo is only in the camera's memory, waiting for the computer.
    public var isHeldForHost: Bool

    public init(handle: UInt32, format: UInt16, size: Int, name: String?, isHeldForHost: Bool) {
        self.handle = handle
        self.format = format
        self.size = size
        self.name = name
        self.isHeldForHost = isHeldForHost
    }

    /// A second announcement of the same file has the same handle, or on another card the same name and size.
    package func isSameFile(as other: CameraObject) -> Bool {
        handle == other.handle ? size == other.size : name != nil && name != "" && name == other.name && size == other.size
    }

    package static let folderFormat: UInt16 = 0x3001

    /// Movies are far larger than photos and would hold them up.
    public var isMovie: Bool { ["MP4", "MOV", "CRM", "MXF"].contains((fileName as NSString).pathExtension.uppercased()) }

    public var fileName: String {
        if let name, !name.isEmpty { return name }
        let ext = [0x3801: "JPG", 0xB103: "CR2", 0xB108: "CR3", 0xB10B: "HIF", 0xB101: "ARW", 0xB110: "HIF"][Int(format)] ?? "BIN"
        return "IMG_" + String(handle, radix: 16, uppercase: true) + "." + ext
    }
}

/// Where the camera is focusing, as fractions of the whole picture from its top left.
public struct FocusFrame: Sendable, Equatable {
    public enum State: Sendable { case idle, chosen, subject, focused, tracking }

    public let area: CGRect
    public let state: State

    public init(area: CGRect, state: State) {
        self.area = area
        self.state = state
    }
}

/// How the camera is held, in degrees from -180 to 180.
public struct CameraLevel: Sendable, Equatable {
    /// How far it is turned around its lens, counterclockwise for someone behind it. Zero with the hot shoe on top.
    public let roll: Double
    /// How far the lens points above or below the horizon.
    public let pitch: Double

    public init(roll: Double, pitch: Double) {
        self.roll = roll
        self.pitch = pitch
    }
}

public struct LiveFrame: Sendable, Equatable {
    public let jpeg: Data
    public let focus: [FocusFrame]
    /// Nil if the camera did not say.
    public let level: CameraLevel?

    public init(jpeg: Data, focus: [FocusFrame] = [], level: CameraLevel? = nil) {
        self.jpeg = jpeg
        self.focus = focus
        self.level = level
    }
}

public enum FocusResult: Sendable { case focused, notFocused, unknown }

/// How far the lens moves at once. The real distance depends on the lens.
public enum FocusStep: String, Codable, CaseIterable, Sendable {
    case small = "Small", medium = "Medium", large = "Large"
}

public enum FocusDirection: String, Codable, Sendable {
    case near, far

    public var opposite: FocusDirection { self == .near ? .far : .near }
}

/// A camera under remote control. Each maker's camera answers to this in its own way, and
/// the screens and the shooting series know nothing else.
public protocol RemoteCamera: AnyObject, PhotoSource {
    func open() async throws
    /// Puts back what was changed and gives control back to the camera.
    func close() async
    func keepAwake() async throws

    /// Reads everything the camera has to report.
    func pollEvents() async throws
    var status: CameraStatus { get async }
    var isShuttingDown: Bool { get async }
    /// The photos that have appeared since the last call.
    func takePendingObjects() async -> [CameraObject]

    func set(_ setting: CameraSetting, to value: SettingValue) async throws
    /// Wakes the meter, so that the camera says what it would choose now. Never takes a photo or moves the focus.
    func measureLight() async

    func startLiveView() async throws
    func stopLiveView() async
    /// Nil when the camera has no new picture yet.
    func liveFrame() async throws -> LiveFrame?
    /// - Parameter center: as fractions of the picture. Nil stays where it is.
    func zoom(_ factor: Int, center: CGPoint?) async throws
    /// Closes the lens to the chosen aperture, or opens it again.
    func previewDepth(_ isOn: Bool) async throws

    func takePhoto(autofocus: Bool) async throws
    /// Presses the shutter and keeps it down, for a burst. `letGo` must follow.
    func holdShutter(autofocus: Bool) async throws
    func letGo() async
    /// Opens the shutter until `endBulb`.
    func startBulb() async throws
    func endBulb() async throws

    /// Records onto the card until `stopMovie`.
    func startMovie() async throws
    func stopMovie() async throws

    /// Moves the focus point there and focuses.
    func focus(at place: CGPoint) async throws -> FocusResult
    func moveFocus(_ step: FocusStep, _ direction: FocusDirection) async throws

    func requestShutterCount() async throws
    func shotsTaken(inPhoto data: Data) -> UInt32?

    /// - Parameter turn: is waited for before each part, so that something more urgent can go first.
    func download(_ object: CameraObject, turn: @Sendable () async throws -> Void, receive: @Sendable (Data) throws -> Void) async throws
    /// Whether a photo seen over an earlier connection is still the same one.
    func stillHas(_ object: CameraObject) async throws -> Bool
    /// Whether the photo was brought over already, so that it can be stored even when the camera is gone.
    func isHere(_ object: CameraObject) async -> Bool
    /// Tells the camera that a photo held in its memory is safely stored, or that nobody will ask for one that is on the card.
    func confirmStored(_ object: CameraObject) async throws
    /// Makes sure that new photos go to the camera's card, for an app that does not copy them. `close` puts it back.
    func keepOnCard() async throws
    /// Whether the files on the card can be listed and read. Some cameras hide them while a computer controls them.
    var showsCard: Bool { get }

    /// How connecting and the last photo went, for the timing report.
    var notes: [String] { get async }
}

extension RemoteCamera {
    public func measureLight() async {}
    public func keepOnCard() async throws {}
    public func isHere(_ object: CameraObject) async -> Bool { false }
    public var showsCard: Bool { true }

    public func download(_ object: CameraObject, receive: @Sendable (Data) throws -> Void) async throws {
        try await download(object, turn: {}, receive: receive)
    }

    /// Changes a setting and waits until the camera has taken it, for up to a second.
    public func setAndWait(_ setting: CameraSetting, to value: SettingValue) async throws {
        if await status.values[setting] == value { return }
        try await set(setting, to: value)
        for _ in 0..<40 {
            try await pollEvents()
            if await status.values[setting] == value { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw CameraError.notTaken(setting, value)
    }
}

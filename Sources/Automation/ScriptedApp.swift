import Foundation

/// What a shortcut or a script can do with Clickstop. The app answers to it, and this module knows nothing else about the app,
/// so that Apple's tool can read the actions without building all of it.
@MainActor
public protocol ScriptedApp: AnyObject {
    var camera: CameraNote { get }
    /// Waits for a camera that is just being connected.
    func connected() async throws
    /// - Parameters:
    ///   - focusing: nil does what is chosen in the app.
    ///   - waits: until the photo is saved. Without it nothing is given back.
    func takePhoto(focusing: Bool?, waits: Bool) async throws -> [PhotoNote]
    func focus() async throws
    /// - Parameters:
    ///   - photos: nil takes the series that is set up in the app, and 0 goes on until it is stopped.
    ///   - seconds: from one photo to the next.
    func startSeries(photos: Int?, every seconds: Double?) async throws
    func stopSeries()
    /// - Parameter isOn: nil starts a movie or ends the one that is being recorded.
    func record(_ isOn: Bool?) async throws

    /// Empty if the camera does not say.
    func value(of setting: SettingName) -> String
    /// What the camera offers now.
    func values(of setting: SettingName) -> [String]
    /// - Returns: the value that the camera has taken.
    func change(_ setting: SettingName, to text: String) async throws -> String
    /// - Parameter setting: nil takes the one that suits the shooting mode.
    /// - Returns: what was changed, as "Aperture f/4.0".
    func brighten(by stops: Double, with setting: SettingName?) async throws -> String
    var setups: [SetupNote] { get }
    func use(setup id: String) async throws

    var shoot: ShootNote? { get }
    func startShoot(_ name: String, set: String) throws -> ShootNote
    /// - Parameter name: nil counts on from the set before.
    func startSet(_ name: String?) throws -> ShootNote

    /// The photos of the shoot, newest first.
    var photos: [PhotoNote] { get }
    func photos(with ids: [String]) -> [PhotoNote]
    func mark(_ ids: [String], _ change: MarkChange) throws -> [PhotoNote]
    func sendToLightroom(_ ids: [String]) throws

    /// Everything that can also be done with a key or from the menu bar.
    var commands: [CommandNote] { get }
    func run(command id: String) throws
}

/// The app that shortcuts and scripts talk to.
@MainActor
public enum Scripted {
    public static weak var app: (any ScriptedApp)?

    /// A script can start Clickstop with its first command, which then waits until the app is there.
    static func ready() async throws -> any ScriptedApp {
        for _ in 0..<200 {
            if let app { return app }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ScriptProblem("Clickstop did not start.")
    }
}

/// Why something could not be done, in words for whoever runs the script.
public struct ScriptProblem: LocalizedError, Equatable {
    public let text: String
    public init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}

public struct CameraNote: Equatable, Sendable {
    /// Nil without a camera.
    public var name: String?
    /// In percent, as roughly as the camera gives it.
    public var battery: Int?
    public var photosLeft: Int?
    public var isRecording = false
    public var isInSeries = false

    public init(name: String? = nil, battery: Int? = nil, photosLeft: Int? = nil, isRecording: Bool = false, isInSeries: Bool = false) {
        (self.name, self.battery, self.photosLeft, self.isRecording, self.isInSeries) = (name, battery, photosLeft, isRecording, isInSeries)
    }
}

public struct ShootNote: Equatable, Sendable {
    public var name: String
    /// Empty outside a set.
    public var set: String
    /// Where the next photo goes.
    public var folder: URL

    public init(name: String, set: String, folder: URL) { (self.name, self.set, self.folder) = (name, set, folder) }
}

public struct PhotoNote: Equatable, Sendable {
    /// Its place without an ending, which a RAW and its JPEG share.
    public var id: String
    public var files: [URL]
    /// The one that other apps can read best: the JPEG of a pair.
    public var file: URL?
    public var shoot: String
    public var set: String
    public var taken: Date
    public var stars: Int
    public var flag: FlagName
    public var label: LabelName

    public init(id: String, files: [URL], file: URL?, shoot: String, set: String, taken: Date, stars: Int = 0, flag: FlagName = .none, label: LabelName = .none) {
        (self.id, self.files, self.file, self.shoot, self.set) = (id, files, file, shoot, set)
        (self.taken, self.stars, self.flag, self.label) = (taken, stars, flag, label)
    }

    public var name: String { (id as NSString).lastPathComponent }
}

public struct SetupNote: Equatable, Sendable {
    public var id: String
    public var name: String
    /// The camera settings in words.
    public var summary: String

    public init(id: String, name: String, summary: String) { (self.id, self.name, self.summary) = (id, name, summary) }
}

public struct CommandNote: Equatable, Sendable {
    public var id: String
    public var title: String
    /// Where it belongs, as "Live View".
    public var section: String
    /// Its key, if it has one.
    public var key: String

    public init(id: String, title: String, section: String, key: String) { (self.id, self.title, self.section, self.key) = (id, title, section, key) }
}

/// The names are kept in people's shortcuts, so they must not change.
public enum FlagName: String, CaseIterable, Sendable { case pick, reject, none }
/// The names are kept in people's shortcuts, so they must not change.
public enum LabelName: String, CaseIterable, Sendable { case red, yellow, green, blue, purple, none }

/// What is to be different about a photo's marks. Nil stays.
public struct MarkChange: Equatable, Sendable {
    public var flag: FlagName?
    public var stars: Int?
    public var label: LabelName?

    public init(flag: FlagName? = nil, stars: Int? = nil, label: LabelName? = nil) { (self.flag, self.stars, self.label) = (flag, stars, label) }

    public var isEmpty: Bool { self == MarkChange() }
}

/// The names are kept in people's shortcuts, so they must not change.
public enum PhotoKind: String, CaseIterable, Sendable { case all, picked, rejected, notRejected, unmarked }

/// Which photos of the shoot are wanted.
public struct PhotoWish: Equatable, Sendable {
    public var kind = PhotoKind.all
    public var stars = 0
    /// Nil for all sets.
    public var set: String?
    /// 0 for all of them.
    public var most = 0

    public init(kind: PhotoKind = .all, stars: Int = 0, set: String? = nil, most: Int = 0) { (self.kind, self.stars, self.set, self.most) = (kind, stars, set, most) }

    /// - Parameter photos: newest first, and so they stay.
    public func find(in photos: [PhotoNote]) -> [PhotoNote] {
        let found = photos.lazy.filter { photo in
            guard photo.stars >= stars, set == nil || photo.set == set else { return false }
            return switch kind {
            case .all: true
            case .picked: photo.flag == .pick
            case .rejected: photo.flag == .reject
            case .notRejected: photo.flag != .reject
            case .unmarked: photo.flag == .none && photo.stars == 0 && photo.label == .none
            }
        }
        return Array(most > 0 ? found.prefix(most) : found.prefix(.max))
    }
}

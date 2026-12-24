#if canImport(AppIntents)
import AppIntents
import Foundation

// What shortcuts pass from one action to the next. The names of the types and their properties are kept in people's shortcuts, so
// they must not change.

/// A photo that is saved on this Mac.
public struct PhotoEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Photo"
    public static let defaultQuery = PhotoQuery()

    public let id: String
    @Property(title: "Name") public var name: String
    @Property(title: "File") public var file: IntentFile?
    @Property(title: "All Files") public var files: [IntentFile]
    @Property(title: "File Path") public var path: String
    @Property(title: "Shoot") public var shoot: String
    @Property(title: "Set") public var set: String
    @Property(title: "Date Taken") public var taken: Date
    @Property(title: "Stars") public var stars: Int
    @Property(title: "Flag") public var flag: FlagName
    @Property(title: "Color Label") public var label: LabelName

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\([shoot, set].filter { !$0.isEmpty }.joined(separator: ", "))", image: .init(systemName: "photo"))
    }

    init(_ photo: PhotoNote) {
        id = photo.id
        name = photo.name
        file = photo.file.map { IntentFile(fileURL: $0) }
        files = photo.files.map { IntentFile(fileURL: $0) }
        path = photo.file?.path ?? ""
        shoot = photo.shoot
        set = photo.set
        taken = photo.taken
        stars = photo.stars
        flag = photo.flag
        label = photo.label
    }
}

public struct PhotoQuery: EntityQuery {
    public init() {}

    @MainActor
    public func entities(for ids: [String]) async throws -> [PhotoEntity] { try await Scripted.ready().photos(with: ids).map(PhotoEntity.init) }

    @MainActor
    public func suggestedEntities() async throws -> [PhotoEntity] { try await Scripted.ready().photos.prefix(30).map(PhotoEntity.init) }
}

public struct SetupEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Setup"
    public static let defaultQuery = SetupQuery()

    public let id: String
    @Property(title: "Name") public var name: String
    let summary: String

    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(summary)", image: .init(systemName: "bookmark")) }

    init(_ setup: SetupNote) {
        id = setup.id
        summary = setup.summary
        name = setup.name
    }
}

public struct SetupQuery: EntityStringQuery {
    public init() {}

    @MainActor private func all() async throws -> [SetupEntity] { try await Scripted.ready().setups.map(SetupEntity.init) }
    public func entities(for ids: [String]) async throws -> [SetupEntity] { try await all().filter { ids.contains($0.id) } }
    public func entities(matching text: String) async throws -> [SetupEntity] { try await all().filter { $0.name.localizedStandardContains(text) } }
    public func suggestedEntities() async throws -> [SetupEntity] { try await all() }
}

/// Something that a key or the menu bar does.
public struct CommandEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Command"
    public static let defaultQuery = CommandQuery()

    public let id: String
    @Property(title: "Name") public var name: String
    let section: String

    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(section)") }

    init(_ command: CommandNote) {
        id = command.id
        section = command.section
        name = command.title
    }
}

public struct CommandQuery: EntityStringQuery {
    public init() {}

    @MainActor private func all() async throws -> [CommandEntity] { try await Scripted.ready().commands.map(CommandEntity.init) }
    public func entities(for ids: [String]) async throws -> [CommandEntity] { try await all().filter { ids.contains($0.id) } }
    public func entities(matching text: String) async throws -> [CommandEntity] {
        try await all().filter { $0.name.localizedStandardContains(text) || $0.section.localizedStandardContains(text) }
    }
    public func suggestedEntities() async throws -> [CommandEntity] { try await all() }
}

/// How the camera is now.
public struct CameraEntity: TransientAppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"

    @Property(title: "Name") public var name: String
    @Property(title: "Is Connected") public var isConnected: Bool
    @Property(title: "Battery") public var battery: Int?
    @Property(title: "Photos Left on the Card") public var photosLeft: Int?
    @Property(title: "Is Recording") public var isRecording: Bool
    @Property(title: "Is Taking a Series") public var isInSeries: Bool
    @Property(title: "Shooting Mode") public var mode: String
    @Property(title: "Shutter Speed") public var shutterSpeed: String
    @Property(title: "Aperture") public var aperture: String
    @Property(title: "ISO") public var iso: String
    @Property(title: "Exposure Compensation") public var exposureCompensation: String
    @Property(title: "White Balance") public var whiteBalance: String

    public init() {}

    @MainActor
    init(_ app: any ScriptedApp) {
        self.init()
        let camera = app.camera
        name = camera.name ?? ""
        isConnected = camera.name != nil
        battery = camera.battery
        photosLeft = camera.photosLeft
        isRecording = camera.isRecording
        isInSeries = camera.isInSeries
        mode = app.value(of: .mode)
        shutterSpeed = app.value(of: .shutterSpeed)
        aperture = app.value(of: .aperture)
        iso = app.value(of: .iso)
        exposureCompensation = app.value(of: .exposureCompensation)
        whiteBalance = app.value(of: .whiteBalance)
    }

    public var displayRepresentation: DisplayRepresentation {
        let values = [mode, shutterSpeed, aperture, iso.isEmpty ? "" : "ISO \(iso)"].filter { !$0.isEmpty }.joined(separator: ", ")
        return DisplayRepresentation(title: "\(isConnected ? name : "No camera")", subtitle: "\(values)", image: .init(systemName: "camera"))
    }
}

/// The shoot that new photos go to.
public struct ShootEntity: TransientAppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shoot"

    @Property(title: "Name") public var name: String
    @Property(title: "Set") public var set: String
    @Property(title: "Folder") public var folder: IntentFile?
    @Property(title: "Folder Path") public var path: String
    @Property(title: "Number of Photos") public var photoCount: Int
    @Property(title: "Number of Picks") public var pickCount: Int

    public init() {}

    init(_ shoot: ShootNote, _ photos: [PhotoNote]) {
        self.init()
        name = shoot.name
        set = shoot.set
        folder = IntentFile(fileURL: shoot.folder)
        path = shoot.folder.path
        photoCount = photos.count
        pickCount = photos.count { $0.flag == .pick }
    }

    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(set)", image: .init(systemName: "folder")) }
}

// MARK: Choices

extension SettingName: AppEnum {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera Setting"
    public static let caseDisplayRepresentations: [SettingName: DisplayRepresentation] = [
        .shutterSpeed: "Shutter Speed", .aperture: "Aperture", .iso: "ISO", .exposureCompensation: "Exposure Compensation", .mode: "Shooting Mode",
        .whiteBalance: "White Balance", .kelvin: "Color Temperature", .quality: "File Format", .metering: "Metering", .drive: "Drive",
        .pictureStyle: "Picture Style", .focusMode: "Focus Mode", .focusArea: "Focus Area", .colorSpace: "Color Space", .aspectRatio: "Aspect Ratio",
        .noiseReduction: "High ISO Noise Reduction", .autoLighting: "Auto Lighting Optimizer", .shutterType: "Shutter Type",
        .silentShutter: "Silent Shutter", .continuousFocus: "Continuous Focus",
    ]
}

extension FlagName: AppEnum {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Flag"
    public static let caseDisplayRepresentations: [FlagName: DisplayRepresentation] = [.pick: "Pick", .reject: "Reject", .none: "No Flag"]
}

extension LabelName: AppEnum {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Color Label"
    public static let caseDisplayRepresentations: [LabelName: DisplayRepresentation] = [
        .red: "Red", .yellow: "Yellow", .green: "Green", .blue: "Blue", .purple: "Purple", .none: "No Label",
    ]
}

extension PhotoWish.Kind: AppEnum {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Photos"
    public static let caseDisplayRepresentations: [PhotoWish.Kind: DisplayRepresentation] = [
        .all: "all photos", .picked: "picks", .notRejected: "photos that are not rejected", .rejected: "rejected photos", .unmarked: "photos without marks",
    ]
}

public enum FocusChoice: String, AppEnum {
    case asInApp, yes, no

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Focus First"
    public static let caseDisplayRepresentations: [FocusChoice: DisplayRepresentation] = [.asInApp: "As Set in Clickstop", .yes: "Yes", .no: "No"]

    var isWanted: Bool? { self == .asInApp ? nil : self == .yes }
}

public enum MovieChoice: String, AppEnum {
    case start, stop, toggle

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Movie"
    public static let caseDisplayRepresentations: [MovieChoice: DisplayRepresentation] = [.start: "Start", .stop: "Stop", .toggle: "Start or stop"]
}

public enum LightChoice: String, AppEnum {
    case brighter, darker

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Direction"
    public static let caseDisplayRepresentations: [LightChoice: DisplayRepresentation] = [.brighter: "Brighter", .darker: "Darker"]
}
#endif

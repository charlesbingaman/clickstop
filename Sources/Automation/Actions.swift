#if canImport(AppIntents)
import AppIntents
import Foundation

// The actions in the Shortcuts app and in Spotlight. The names of the types and of their parameters are kept in people's shortcuts, so
// they must not change. After any change here run scripts/make-actions.sh, which writes down for macOS what there is.

extension ScriptProblem: CustomLocalizedStringResourceConvertible {
    public var localizedStringResource: LocalizedStringResource { "\(text)" }
}

// MARK: Taking photos

public struct TakePhoto: AppIntent {
    public static let title: LocalizedStringResource = "Take Photo"
    public static let description = IntentDescription("Takes a photo with the connected camera and passes it on as soon as it is saved on this Mac.",
                                                      categoryName: "Shooting", searchKeywords: ["shoot", "capture", "trigger", "shutter", "tether"])

    @Parameter(title: "Focus First", default: .asInApp) public var focus: FocusChoice
    @Parameter(title: "Wait Until Saved", description: "Without it the shortcut goes on at once, and there is no photo to pass on.", default: true) public var waits: Bool

    public static var parameterSummary: some ParameterSummary {
        Summary("Take a photo") {
            \.$focus
            \.$waits
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<[PhotoEntity]> {
        let app = try await Scripted.ready()
        try await app.connected()
        return .result(value: try await app.takePhoto(focusing: focus.isWanted, waits: waits).map(PhotoEntity.init))
    }
}

public struct FocusCamera: AppIntent {
    public static let title: LocalizedStringResource = "Focus"
    public static let description = IntentDescription("Focuses the camera at the place that was focused last, or in the middle.", categoryName: "Shooting", searchKeywords: ["autofocus", "AF"])

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        let app = try await Scripted.ready()
        try await app.connected()
        try await app.focus()
        return .result()
    }
}

public struct StartSeries: AppIntent {
    public static let title: LocalizedStringResource = "Start Series"
    public static let description = IntentDescription(
        "Starts the series that is set up in Clickstop, such as a bracket or a focus stack. With a number of photos, it takes them one after the other instead.",
        categoryName: "Shooting", searchKeywords: ["interval", "time-lapse", "bracket", "focus stack", "burst"])

    @Parameter(title: "Number of Photos", description: "0 goes on until the series is stopped. Leave it empty for the series that is set up in Clickstop.",
               inclusiveRange: (0, 9999)) public var photos: Int?
    @Parameter(title: "Seconds Between Photos", default: 5, inclusiveRange: (0.5, 86400)) public var seconds: Double

    public static var parameterSummary: some ParameterSummary {
        Summary("Start a series") {
            \.$photos
            \.$seconds
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        let app = try await Scripted.ready()
        try await app.connected()
        try await app.startSeries(photos: photos, every: photos == nil ? nil : seconds)
        return .result()
    }
}

public struct StopSeries: AppIntent {
    public static let title: LocalizedStringResource = "Stop Series"
    public static let description = IntentDescription("Ends the running series after the photo that is being taken.", categoryName: "Shooting", searchKeywords: ["interval", "time-lapse"])

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try await Scripted.ready().stopSeries()
        return .result()
    }
}

public struct RecordMovie: AppIntent {
    public static let title: LocalizedStringResource = "Record Movie"
    public static let description = IntentDescription("Starts or stops a movie on the camera's memory card.", categoryName: "Shooting", searchKeywords: ["video", "film"])

    @Parameter(title: "Action", default: .toggle) public var action: MovieChoice

    public static var parameterSummary: some ParameterSummary { Summary("\(\.$action) a movie") }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        let app = try await Scripted.ready()
        try await app.connected()
        try await app.record(action == .toggle ? nil : action == .start)
        return .result()
    }
}

// MARK: Camera settings

public struct GetCamera: AppIntent {
    public static let title: LocalizedStringResource = "Get Camera"
    public static let description = IntentDescription("Says which camera is connected, how it is set, how full its battery is and how many photos fit on its card.",
                                                      categoryName: "Camera Settings", searchKeywords: ["battery", "status", "card", "connected"])

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<CameraEntity> { .result(value: CameraEntity(try await Scripted.ready())) }
}

public struct GetCameraSetting: AppIntent {
    public static let title: LocalizedStringResource = "Get Camera Setting"
    public static let description = IntentDescription("Reads one setting of the camera, such as its aperture.", categoryName: "Camera Settings", searchKeywords: ["aperture", "shutter", "ISO"])

    @Parameter(title: "Setting", default: .aperture) public var setting: SettingName

    public static var parameterSummary: some ParameterSummary { Summary("Get the \(\.$setting)") }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let app = try await Scripted.ready()
        try await app.connected()
        return .result(value: app.value(of: setting))
    }
}

public struct SetCameraSetting: AppIntent {
    public static let title: LocalizedStringResource = "Set Camera Setting"
    public static let description = IntentDescription("Changes one setting of the camera and waits until it has taken it. Auto hands the exposure back to the camera on Fv.",
                                                      categoryName: "Camera Settings", searchKeywords: ["aperture", "shutter speed", "ISO", "white balance", "kelvin", "RAW", "JPEG"])

    @Parameter(title: "Setting", default: .aperture) public var setting: SettingName
    @Parameter(title: "Value", description: "As you would type it, such as 5.6, 1/250 or Daylight.", optionsProvider: ValueOptions()) public var value: String

    public static var parameterSummary: some ParameterSummary { Summary("Set the \(\.$setting) to \(\.$value)") }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let app = try await Scripted.ready()
        try await app.connected()
        return .result(value: try await app.change(setting, to: value))
    }

    /// What the camera offers now for the chosen setting, or what most cameras do.
    public struct ValueOptions: DynamicOptionsProvider {
        @IntentParameterDependency<SetCameraSetting>(\.$setting) var action

        public init() {}

        @MainActor
        public func results() async throws -> [String] {
            let setting = action?.setting ?? .aperture
            let offered = Scripted.app?.values(of: setting) ?? []
            return offered.isEmpty ? setting.usual : offered
        }
    }
}

public struct AdjustExposure: AppIntent {
    public static let title: LocalizedStringResource = "Adjust Exposure"
    public static let description = IntentDescription("Makes the next photo brighter or darker by a number of stops.", categoryName: "Camera Settings", searchKeywords: ["brighter", "darker", "EV", "stops"])

    @Parameter(title: "Direction", default: .brighter) public var direction: LightChoice
    @Parameter(title: "Stops", default: 1, inclusiveRange: (0, 10)) public var stops: Double
    @Parameter(title: "With", description: "Leave it empty to use what suits the shooting mode.") public var setting: SettingName?

    public static var parameterSummary: some ParameterSummary { Summary("Make the photo \(\.$direction) by \(\.$stops) stops") { \.$setting } }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let app = try await Scripted.ready()
        try await app.connected()
        return .result(value: try await app.brighten(by: direction == .brighter ? stops : -stops, with: setting))
    }
}

public struct UseSetup: AppIntent {
    public static let title: LocalizedStringResource = "Use Setup"
    public static let description = IntentDescription("Brings back a setup that was saved in Clickstop, with its camera settings, grid lines and layout.",
                                                      categoryName: "Camera Settings", searchKeywords: ["preset", "bookmark"])

    @Parameter(title: "Setup") public var setup: SetupEntity

    public static var parameterSummary: some ParameterSummary { Summary("Use the setup \(\.$setup)") }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try await Scripted.ready().use(setup: setup.id)
        return .result()
    }
}

// MARK: Shoots and photos

public struct StartShoot: AppIntent {
    public static let title: LocalizedStringResource = "Start Shoot"
    public static let description = IntentDescription("Starts a new shoot with a folder of its own, or goes on with today's shoot of that name.", categoryName: "Shoots and Photos",
                                                      searchKeywords: ["new shoot", "session", "folder", "project"])

    @Parameter(title: "Name") public var name: String
    @Parameter(title: "Set") public var set: String?

    public static var parameterSummary: some ParameterSummary { Summary("Start the shoot \(\.$name)") { \.$set } }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<ShootEntity> {
        let app = try await Scripted.ready(), shoot = try app.startShoot(name, set: set ?? "")
        return .result(value: ShootEntity(shoot, app.photos))
    }
}

public struct StartSet: AppIntent {
    public static let title: LocalizedStringResource = "Start Set"
    public static let description = IntentDescription("The next photos go to this set. Without a name, it counts on from the set before.", categoryName: "Shoots and Photos",
                                                      searchKeywords: ["next set", "look", "product", "barcode", "folder"])

    @Parameter(title: "Name") public var name: String?

    public static var parameterSummary: some ParameterSummary { Summary("Start the next set") { \.$name } }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<ShootEntity> {
        let app = try await Scripted.ready(), shoot = try app.startSet(name)
        return .result(value: ShootEntity(shoot, app.photos))
    }
}

public struct GetShoot: AppIntent {
    public static let title: LocalizedStringResource = "Get Current Shoot"
    public static let description = IntentDescription("Gives the name, set and folder of the shoot, and how many photos and picks it has.", categoryName: "Shoots and Photos", searchKeywords: ["folder", "session"])

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<ShootEntity> {
        let app = try await Scripted.ready()
        guard let shoot = app.shoot else { throw ScriptProblem("No shoot is open in Clickstop.") }
        return .result(value: ShootEntity(shoot, app.photos))
    }
}

public struct GetPhotos: AppIntent {
    public static let title: LocalizedStringResource = "Get Photos of Shoot"
    public static let description = IntentDescription("Finds photos of the current shoot, newest first.", categoryName: "Shoots and Photos", searchKeywords: ["picks", "selects", "newest", "latest", "stars"])

    @Parameter(title: "Which", default: .all) public var kind: PhotoWish.Kind
    @Parameter(title: "Stars at Least", default: 0, inclusiveRange: (0, 5)) public var stars: Int
    @Parameter(title: "Only This Set", default: false) public var isOnlySet: Bool
    @Parameter(title: "At Most", description: "0 gives all of them.", default: 0, inclusiveRange: (0, 9999)) public var most: Int

    public static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$kind) of the shoot") {
            \.$stars
            \.$isOnlySet
            \.$most
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<[PhotoEntity]> {
        let app = try await Scripted.ready()
        let wish = PhotoWish(kind: kind, stars: stars, set: isOnlySet ? app.shoot?.set ?? "" : nil, most: most)
        return .result(value: wish.find(in: app.photos).map(PhotoEntity.init))
    }
}

public struct MarkPhotos: AppIntent {
    public static let title: LocalizedStringResource = "Mark Photos"
    public static let description = IntentDescription("Gives photos a flag, stars or a color label. Undo in Clickstop takes it back.", categoryName: "Shoots and Photos",
                                                      searchKeywords: ["pick", "reject", "rate", "rating", "stars", "label", "color"])

    @Parameter(title: "Photos") public var photos: [PhotoEntity]
    @Parameter(title: "Flag", description: "Leave it empty to keep the flag.") public var flag: FlagName?
    @Parameter(title: "Stars", description: "Leave it empty to keep the stars.", inclusiveRange: (0, 5)) public var stars: Int?
    @Parameter(title: "Color Label", description: "Leave it empty to keep the label.") public var label: LabelName?

    public static var parameterSummary: some ParameterSummary {
        Summary("Mark \(\.$photos)") {
            \.$flag
            \.$stars
            \.$label
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ReturnsValue<[PhotoEntity]> {
        let change = MarkChange(flag: flag, stars: stars, label: label)
        guard !change.isEmpty else { throw ScriptProblem("Choose a flag, stars or a color label.") }
        return .result(value: try await Scripted.ready().mark(photos.map(\.id), change).map(PhotoEntity.init))
    }
}

public struct SendPhotosToLightroom: AppIntent {
    public static let title: LocalizedStringResource = "Send Photos to Lightroom Classic"
    public static let description = IntentDescription("Adds photos to the open Lightroom Classic catalog where they are, with their marks.", categoryName: "Shoots and Photos", searchKeywords: ["adobe", "catalog"])

    @Parameter(title: "Photos") public var photos: [PhotoEntity]

    public static var parameterSummary: some ParameterSummary { Summary("Send \(\.$photos) to Lightroom Classic") }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try await Scripted.ready().sendToLightroom(photos.map(\.id))
        return .result()
    }
}

// MARK: Everything else

public struct RunCommand: AppIntent {
    public static let title: LocalizedStringResource = "Run Command"
    public static let description = IntentDescription("Does what a key or the menu bar does in Clickstop, such as False Color, Night Mode or the second display for the client.",
                                                      categoryName: "App", searchKeywords: ["key", "shortcut", "menu", "toggle"])
    public static let openAppWhenRun = true

    @Parameter(title: "Command") public var command: CommandEntity

    public static var parameterSummary: some ParameterSummary { Summary("Run the command \(\.$command)") }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try await Scripted.ready().run(command: command.id)
        return .result()
    }
}

/// Ready to use in Shortcuts, Spotlight and Siri without setting anything up.
public struct ReadyShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TakePhoto(), phrases: ["Take a photo with \(.applicationName)", "Shoot with \(.applicationName)"], shortTitle: "Take Photo", systemImageName: "camera")
        AppShortcut(intent: StartSet(), phrases: ["Start the next set in \(.applicationName)", "Next set in \(.applicationName)"], shortTitle: "Next Set", systemImageName: "folder.badge.plus")
        AppShortcut(intent: StartSeries(), phrases: ["Start the series in \(.applicationName)"], shortTitle: "Start Series", systemImageName: "square.stack")
        AppShortcut(intent: StopSeries(), phrases: ["Stop the series in \(.applicationName)"], shortTitle: "Stop Series", systemImageName: "stop")
        AppShortcut(intent: GetCamera(), phrases: ["Get the camera in \(.applicationName)"], shortTitle: "Get Camera", systemImageName: "battery.75percent")
        AppShortcut(intent: GetShoot(), phrases: ["Get the shoot in \(.applicationName)"], shortTitle: "Current Shoot", systemImageName: "folder")
    }
}
#endif

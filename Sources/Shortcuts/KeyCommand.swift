import Words

/// Where a key is pressed. The same key may do something else in another place.
public enum KeyPlace: String, CaseIterable, Sendable {
    /// The live view.
    case live
    /// A photo that is large beside the live view's controls.
    case photo
    /// All photos of the library.
    case grid
    /// One photo after the other: in the library, or on a card before the import.
    case culling, card
    case importing

    public static let everywhere = Set(allCases)
    /// Wherever a photo is large.
    static let large: Set<KeyPlace> = [.photo, .culling, .card]
    static let shooting: Set<KeyPlace> = [.live, .photo]
    static let judging: Set<KeyPlace> = [.culling, .card]
}

/// The groups on the Shortcuts page, in Help and in the README.
public enum KeySection: String, CaseIterable, Sendable {
    case shooting = "Taking Photos"
    case live = "Live View"
    case camera = "Camera Settings"
    case photos = "Looking at Photos"
    case marks = "Flags, Stars and Colors"
    case library = "Shoots and Library"
    case importing = "Importing"
    case onSet = "On Set"
    case setups = "Setups"
    case app = "Windows and Display"

    public var title: String { loc(key: rawValue) }

    public var symbol: String {
        switch self {
        case .shooting: "camera"
        case .live: "camera.viewfinder"
        case .camera: "dial.medium"
        case .photos: "photo"
        case .marks: "star"
        case .library: "folder"
        case .importing: "square.and.arrow.down"
        case .onSet: "binoculars"
        case .setups: "bookmark"
        case .app: "macwindow"
        }
    }
}

/// Everything that a key can do. The names are kept in people's settings, so they must not change.
public enum KeyCommand: String, CaseIterable, Sendable {
    // Taking photos
    case takePhoto, takeWithoutFocus, series, focusBeforeShot, recordMovie, recordLiveView, nextCamera, allCameras
    // Live view
    case switchView, newestPhoto, liveView, assistants, zoom, focusControls, focusNearer, focusFarther, focusMuchNearer, focusMuchFarther
    case histogram, nextScope, highlights, shadows, falseColor, mono, peaking, focusAreas, overlays, nextGrid, pictureOverlay, mirror, ownLines, depth
    case rotateLeft, rotateRight, autoRotate
    // Camera settings
    case shutterSpeed, aperture, iso, compensation, kelvin, valueUp, valueDown, typeValue, resetValue, resetExposure
    case quality, whiteBalance, drive, metering, focusMode, focusArea, pictureStyle, aspectRatio, shutterType
    case neutral, cameraSettings, customizeControls, allControls
    case mode1, mode2, mode3, mode4, mode5, mode6, mode7, mode8, mode9
    // Looking at photos
    case openLarge, nextPhoto, previousPhoto, nextGroup, previousGroup, firstPhoto, lastPhoto, nextUnrated, compare, combine, keepOnly
    case draw, showDrawings, adjust, crop, showOriginal, darker, brighter, cooler, warmer, closeUps, photoInfo, backToLibrary, layOver, sendToLightroom, sendDescription, clientPreview, editMarkingButtons
    // Flags, stars and colors
    case pick, reject, clearMarks, noStars, star1, star2, star3, star4, star5, red, yellow, green, blue, purple
    // Shoots and library
    case newShoot, newSet, changeSet, barcodes, shoot, library, findPhotos, saveSearch, export, copyToFolder, showInFinder, addFolder, largerPhotos, smallerPhotos
    // Importing
    case importPhotos, importFolder, startImport, stopImport, nameShoot, judgeCard, joinDay, cullImported
    // On set
    case onSet, watchSet, useReference, flipReference, findFlaws, voice
    // Setups
    case saveSetup, setup1, setup2, setup3, setup4, setup5, setup6, setup7, setup8, setup9
    // Windows and display
    case commandBox, inspector, sidebar, clientDisplay, shareWithClient, phoneRemote, wireless, nightMode, help, activityLog
    case manual, tour, practiceKeys

    public static let modes: [KeyCommand] = [.mode1, .mode2, .mode3, .mode4, .mode5, .mode6, .mode7, .mode8, .mode9]
    public static let setups: [KeyCommand] = [.setup1, .setup2, .setup3, .setup4, .setup5, .setup6, .setup7, .setup8, .setup9]
    public static let stars: [KeyCommand] = [.noStars, .star1, .star2, .star3, .star4, .star5]
}

/// A shortcut, and where it works if that is not everywhere the command does.
public struct KeyBinding: Hashable, Sendable {
    public let shortcut: Shortcut
    public let places: Set<KeyPlace>
}

extension KeyCommand {
    struct Facts: Sendable {
        let title: String
        /// The first is where it belongs. In the others it is listed again.
        let sections: [KeySection]
        let places: Set<KeyPlace>
        let standard: [KeyBinding]
        /// Whether it has one item in the menu bar, which then listens for shortcuts with Command. What does one thing to the live
        /// view and another to a photo has two items, and is left to the screens.
        let isInMenu: Bool
    }

    /// Says what it does, as a row in Settings.
    public var title: String { loc(key: facts.title) }
    public var sections: [KeySection] { facts.sections }
    /// Where it can be used at all.
    public var places: Set<KeyPlace> { facts.places }
    public var isInMenu: Bool { facts.isInMenu }
    /// As the app comes.
    public var standard: [KeyBinding] { facts.standard }

    /// Whether it happens again and again while its key is held down.
    public var repeats: Bool {
        switch self {
        case .nextPhoto, .previousPhoto, .nextGroup, .previousGroup, .nextUnrated, .valueUp, .valueDown, .largerPhotos, .smallerPhotos,
             .focusNearer, .focusFarther, .focusMuchNearer, .focusMuchFarther, .darker, .brighter, .cooler, .warmer: true
        default: false
        }
    }

    var facts: Facts { Self.all[self]! }

    static let all: [KeyCommand: Facts] = {
        var all: [KeyCommand: Facts] = [:]
        for (command, facts) in shootingRows + liveRows + cameraRows + photoRows + markRows + libraryRows + importRows + onSetRows + setupRows + appRows { all[command] = facts }
        return all
    }()

    private typealias Row = (KeyCommand, Facts)

    /// - Parameter only: shortcuts that work in fewer places than the command.
    private static func row(_ command: KeyCommand, _ title: String, _ sections: KeySection..., at places: Set<KeyPlace>, _ keys: [Shortcut] = [],
                            only: [(Shortcut, Set<KeyPlace>)] = [], menu: Bool = false) -> Row {
        (command, Facts(title: title, sections: sections, places: places,
                        standard: keys.map { KeyBinding(shortcut: $0, places: places) } + only.map { KeyBinding(shortcut: $0.0, places: $0.1) }, isInMenu: menu))
    }

    private static let shootingRows: [Row] = [
        row(.takePhoto, "Take a photo, or start and stop a series", .shooting, at: KeyPlace.shooting, ["Space"], menu: true),
        row(.takeWithoutFocus, "Take a photo without focusing", .shooting, at: KeyPlace.shooting, ["⇧Space"], menu: true),
        row(.series, "Series: bracket, stack, interval, Bulb", .shooting, at: KeyPlace.shooting, ["Q"], menu: true),
        row(.focusBeforeShot, "Focus before each shot", .shooting, at: [.live], ["U"], menu: true),
        row(.recordMovie, "Record a movie", .shooting, at: KeyPlace.shooting, menu: true),
        row(.recordLiveView, "Record the live view", .shooting, at: KeyPlace.shooting, menu: true),
        row(.nextCamera, "Show the next camera", .shooting, at: KeyPlace.everywhere, ["⌥⌘C"], menu: true),
        row(.allCameras, "Take photos with all cameras", .shooting, at: KeyPlace.everywhere, menu: true),
    ]

    private static let liveRows: [Row] = [
        row(.switchView, "Open the newest photo, and go back to the live view", .live, .photos, at: KeyPlace.shooting, ["Tab"]),
        row(.newestPhoto, "Open the newest photo", .live, .photos, at: KeyPlace.shooting, ["⌘Down"], menu: true),
        row(.liveView, "Back to the live view", .live, .photos, at: [.photo], ["⌘Up"], menu: true),
        row(.zoom, "Zoom in, and back", .live, .photos, at: KeyPlace.large.union([.live]), ["Z"], only: [("Space", KeyPlace.judging)]),
        row(.rotateLeft, "Rotate left", .live, .photos, at: KeyPlace.everywhere.subtracting([.importing]), ["R L", "⌘L"], menu: true),
        row(.rotateRight, "Rotate right", .live, .photos, at: KeyPlace.everywhere.subtracting([.importing]), ["R R", "⌘R"], menu: true),
        row(.autoRotate, "Rotate the live view with the camera", .live, at: [.live], ["R A"], menu: true),
        row(.assistants, "All assistants", .live, .photos, at: KeyPlace.large.union([.live]), ["T"]),
        row(.histogram, "Histogram, and the color under the pointer", .live, .photos, at: KeyPlace.large.union([.live]), ["H"]),
        row(.nextScope, "Next histogram view: waveform, parade, vectorscope, zones", .live, .photos, at: KeyPlace.large.union([.live]), ["⇧H"], menu: true),
        row(.highlights, "Blown highlights", .live, .photos, at: KeyPlace.large.union([.live]), ["E"]),
        row(.shadows, "Blocked shadows", .live, .photos, at: KeyPlace.large.union([.live]), ["J"]),
        row(.falseColor, "False color", .live, at: [.live], ["F"], menu: true),
        row(.mono, "Mono, in black and white", .live, at: [.live], ["M"], menu: true),
        row(.peaking, "Focus peaking", .live, at: [.live], ["P"], menu: true),
        row(.focusAreas, "Focus points", .live, .photos, at: KeyPlace.large.union([.live]), ["Y"]),
        row(.focusControls, "Focus controls", .live, at: [.live], ["K"], menu: true),
        row(.focusNearer, "Focus nearer", .live, at: [.live], [","], menu: true),
        row(.focusFarther, "Focus farther", .live, at: [.live], ["."], menu: true),
        row(.focusMuchNearer, "Focus nearer in large steps", .live, at: [.live], ["⇧,"]),
        row(.focusMuchFarther, "Focus farther in large steps", .live, at: [.live], ["⇧."]),
        row(.overlays, "Grid lines", .live, .photos, at: KeyPlace.large.union([.live]), ["G"]),
        row(.nextGrid, "Next grid design", .live, .photos, at: KeyPlace.large.union([.live]), ["⇧G"], menu: true),
        row(.pictureOverlay, "Picture over the live view", .live, at: [.live], ["O"], menu: true),
        row(.mirror, "Mirror", .live, at: [.live], ["V"], menu: true),
        row(.ownLines, "Your own lines", .live, at: [.live], ["L"], menu: true),
        row(.depth, "Depth of field preview", .live, at: [.live], ["/"], menu: true),
    ]

    private static let cameraRows: [Row] = [
        row(.shutterSpeed, "Choose the shutter speed", .camera, at: KeyPlace.shooting, ["S"]),
        row(.aperture, "Choose the aperture", .camera, at: KeyPlace.shooting, ["A"]),
        row(.iso, "Choose the ISO", .camera, at: KeyPlace.shooting, only: [("I", [.live])]),
        row(.compensation, "Choose the exposure compensation", .camera, at: KeyPlace.shooting, only: [("C", [.live])]),
        row(.kelvin, "Choose the color temperature", .camera, at: KeyPlace.shooting),
        row(.valueUp, "Raise the chosen value", .camera, at: [.live], ["Right", "Up"]),
        row(.valueDown, "Lower the chosen value", .camera, at: [.live], ["Left", "Down"]),
        row(.typeValue, "Type the chosen value", .camera, at: KeyPlace.shooting, ["Return"]),
        row(.resetValue, "Set the chosen value to Auto", .camera, at: [.live], ["Delete"]),
        row(.resetExposure, "Set all values to Auto", .camera, at: [.live], ["⌥Delete"], menu: true),
        row(.whiteBalance, "White balance", .camera, at: KeyPlace.shooting, ["W"]),
        row(.neutral, "White balance from something gray in the live view", .camera, at: [.live], menu: true),
        row(.drive, "Drive", .camera, at: KeyPlace.shooting, only: [("D", [.live])]),
        row(.quality, "RAW, JPEG and size", .camera, at: KeyPlace.shooting),
        row(.metering, "Metering", .camera, at: KeyPlace.shooting),
        row(.focusMode, "Focus mode", .camera, at: KeyPlace.shooting),
        row(.focusArea, "Focus area", .camera, at: KeyPlace.shooting),
        row(.pictureStyle, "Picture style", .camera, at: KeyPlace.shooting),
        row(.aspectRatio, "Aspect ratio", .camera, at: KeyPlace.shooting),
        row(.shutterType, "Shutter type", .camera, at: KeyPlace.shooting),
        row(.cameraSettings, "All camera settings", .camera, at: KeyPlace.shooting, only: [("X", [.live])], menu: true),
        row(.customizeControls, "Choose the dials and buttons", .camera, at: [.live], ["⇧X"], menu: true),
        row(.allControls, "All controls, or only what every photo needs", .camera, at: KeyPlace.shooting, ["⌥⌘A"], menu: true),
    ] + modes.enumerated().map { index, mode in row(mode, loc("Shooting mode \(index + 1)"), .camera, at: [.live], [Shortcut(KeyStroke("\(index + 1)"))]) }

    private static let photoRows: [Row] = [
        row(.nextPhoto, "Next photo", .photos, at: KeyPlace.large, ["Right"], menu: true),
        row(.previousPhoto, "Previous photo", .photos, at: KeyPlace.large, ["Left"], menu: true),
        row(.nextGroup, "Next group", .photos, at: KeyPlace.large, ["Down"], menu: true),
        row(.previousGroup, "Previous group", .photos, at: KeyPlace.large, ["Up"], menu: true),
        row(.firstPhoto, "First photo", .photos, at: KeyPlace.large, ["Home"]),
        row(.lastPhoto, "Last photo", .photos, at: KeyPlace.large, ["End"]),
        row(.nextUnrated, "Next unrated photo", .photos, at: KeyPlace.large, ["N"], menu: true),
        row(.openLarge, "Cull, or open the photo large", .photos, at: [.grid], ["Return", "Space"], menu: true),
        row(.backToLibrary, "Back to all photos", .photos, at: [.culling], menu: true),
        row(.compare, "Compare side by side", .photos, at: KeyPlace.large, ["C"], menu: true),
        row(.combine, "Preview a focus stack or HDR bracket as one photo", .photos, at: [.photo, .grid, .culling], ["⇧M"], menu: true),
        row(.keepOnly, "Keep this one, reject the rest of its group", .photos, .marks, at: KeyPlace.large, ["K"], menu: true),
        row(.closeUps, "Close-ups of faces", .photos, at: KeyPlace.large, ["F"], menu: true),
        row(.photoInfo, "Info: what the camera is set to, or wrote into the photo", .photos, .live, at: KeyPlace.large.union([.live, .grid]),
            only: [("I", KeyPlace.large.union([.grid])), ("⇧I", [.live])]),
        row(.draw, "Draw on the photo", .photos, at: KeyPlace.large, ["D"], menu: true),
        row(.showDrawings, "Show or hide drawings", .photos, at: KeyPlace.large, ["⇧D"], menu: true),
        row(.adjust, "Adjust exposure, white balance and crop", .photos, at: [.photo, .culling], ["V"], menu: true),
        row(.crop, "Crop the photo", .photos, at: [.photo, .culling], ["⇧C"], menu: true),
        row(.showOriginal, "Exposure and colors as the camera made them, and back", .photos, at: [.photo, .culling], ["O"], menu: true),
        row(.darker, "Make the photo darker", .photos, at: [.photo, .culling], ["["]),
        row(.brighter, "Make the photo brighter", .photos, at: [.photo, .culling], ["]"]),
        row(.cooler, "Make the photo cooler", .photos, at: [.photo, .culling], ["⇧["]),
        row(.warmer, "Make the photo warmer", .photos, at: [.photo, .culling], ["⇧]"]),
        row(.layOver, "Lay the photo over the live view", .photos, at: [.photo], menu: true),
        row(.sendToLightroom, "Send to Lightroom Classic", .photos, at: [.photo, .grid, .culling], menu: true),
        row(.sendDescription, "Send the description to Lightroom Classic", .photos, at: [.photo, .grid, .culling], menu: true),
        row(.clientPreview, "Make a client preview", .photos, at: [.photo, .grid, .culling], ["⌥⌘P"], menu: true),
        row(.editMarkingButtons, "Edit the marking buttons", .photos, at: [.live, .photo, .grid, .culling], menu: true),
    ]

    private static let markRows: [Row] = {
        let places = KeyPlace.large.union([.grid])
        let stars = KeyCommand.stars.enumerated().map { count, star in
            row(star, count == 0 ? "No stars" : count == 1 ? "1 star" : loc("\(count) stars"), .marks, at: places, [Shortcut(KeyStroke("\(count)"))])
        }
        return [
            row(.pick, "Pick", .marks, at: places, ["P"]),
            row(.reject, "Reject", .marks, at: places, ["X"]),
            row(.clearMarks, "Clear all marks", .marks, at: places, ["U"]),
        ] + stars + [
            row(.red, "Red label", .marks, at: places, ["6"]),
            row(.yellow, "Yellow label", .marks, at: places, ["7"]),
            row(.green, "Green label", .marks, at: places, ["8"]),
            row(.blue, "Blue label", .marks, at: places, ["9"]),
            row(.purple, "Purple label", .marks, at: places),
        ]
    }()

    private static let libraryRows: [Row] = [
        row(.newShoot, "New shoot", .library, at: KeyPlace.everywhere, ["⌘N"], menu: true),
        row(.newSet, "New set", .library, at: KeyPlace.everywhere, ["⇧⌘N"], menu: true),
        row(.changeSet, "Change the set", .library, at: KeyPlace.shooting, only: [("N", [.live])]),
        row(.barcodes, "Name sets from barcodes", .library, at: KeyPlace.everywhere, menu: true),
        row(.shoot, "Go to Shoot", .library, at: KeyPlace.everywhere, ["⌘1"], menu: true),
        row(.library, "Go to Library", .library, at: KeyPlace.everywhere, ["⌘2"], menu: true),
        row(.findPhotos, "Find photos", .library, at: KeyPlace.everywhere, ["⌘F"], menu: true),
        row(.saveSearch, "Save the search", .library, at: [.grid], menu: true),
        row(.largerPhotos, "Larger photos", .library, at: [.grid], ["⌘+"], menu: true),
        row(.smallerPhotos, "Smaller photos", .library, at: [.grid], ["⌘-"], menu: true),
        row(.export, "Export: AirDrop, Mail, a folder or Lightroom Classic", .library, .photos, at: [.photo, .grid, .culling], ["⌘E"], menu: true),
        row(.copyToFolder, "Copy photos to a folder", .library, at: [.grid, .culling], ["⇧⌘E"], menu: true),
        row(.showInFinder, "Show in the Finder", .library, at: KeyPlace.everywhere, ["⇧⌘R"], menu: true),
        row(.addFolder, "Add a folder to the library", .library, at: KeyPlace.everywhere, ["⌘O"], menu: true),
    ]

    private static let importRows: [Row] = [
        row(.importPhotos, "Import photos", .importing, at: KeyPlace.everywhere, ["⇧⌘I"], menu: true),
        row(.importFolder, "Import from a folder", .importing, at: KeyPlace.everywhere, menu: true),
        row(.nameShoot, "Name the shoot", .importing, at: [.importing], ["N"]),
        row(.judgeCard, "Cull the photos of a shoot, and back", .importing, at: [.importing, .card], ["V"]),
        row(.joinDay, "Join or separate the day", .importing, at: [.importing], ["D"]),
        row(.cullImported, "Cull the imported photos, also while more are copied", .importing, at: [.importing], ["C"], menu: true),
        row(.startImport, "Import, also while typing a name", .importing, at: [.importing], ["⌘Return"], menu: true),
        row(.stopImport, "Stop importing", .importing, at: KeyPlace.everywhere, ["⌘."], menu: true),
    ]

    private static let onSetRows: [Row] = [
        row(.onSet, "On Set: what is watched, and the microphone", .onSet, at: KeyPlace.everywhere, ["⇧⌘O"], menu: true),
        row(.watchSet, "Watch the set", .onSet, at: KeyPlace.everywhere, menu: true),
        row(.useReference, "Use the photo as reference", .onSet, at: KeyPlace.shooting, menu: true),
        row(.flipReference, "Photo and reference, back and forth", .onSet, at: KeyPlace.shooting, ["\\"], menu: true),
        row(.findFlaws, "Look for dust and hair now", .onSet, at: KeyPlace.shooting, ["⌥⌘L"], menu: true),
        row(.voice, "Voice control", .onSet, at: KeyPlace.everywhere, ["⇧⌘V"], menu: true),
    ]

    private static let setupRows: [Row] = [row(.saveSetup, "Save the current setup", .setups, at: KeyPlace.everywhere, menu: true)]
        + setups.enumerated().map { index, setup in row(setup, loc("Setup \(index + 1)"), .setups, at: KeyPlace.everywhere, [Shortcut(KeyStroke("\(index + 1)", .option))], menu: true) }

    private static let appRows: [Row] = [
        row(.commandBox, "Type what you want: every command in one box", .app, at: KeyPlace.everywhere, ["⌘K"], menu: true),
        row(.inspector, "Inspector", .app, at: KeyPlace.everywhere, ["⌥⌘I"], menu: true),
        row(.sidebar, "Sidebar", .app, at: KeyPlace.everywhere, ["⌃⌘S"], menu: true),
        row(.clientDisplay, "Second display for the client", .app, at: KeyPlace.everywhere, ["⇧⌘D"], menu: true),
        row(.shareWithClient, "Share with the client", .app, at: KeyPlace.everywhere, menu: true),
        row(.phoneRemote, "Control from Phone or Tablet", .app, at: KeyPlace.everywhere, menu: true),
        row(.wireless, "Connect a camera over Wi-Fi", .app, at: KeyPlace.everywhere, menu: true),
        row(.nightMode, "Night Mode", .app, at: KeyPlace.everywhere, ["⌥⌘N"], menu: true),
        row(.help, "List of keyboard shortcuts", .app, at: KeyPlace.everywhere, ["?"], menu: true),
        row(.activityLog, "Activity log", .app, at: KeyPlace.everywhere, menu: true),
        row(.manual, "Clickstop Help", .app, at: KeyPlace.everywhere, ["⇧⌘/"], menu: true),
        row(.tour, "Guided tour", .app, at: KeyPlace.everywhere, menu: true),
        row(.practiceKeys, "Practice the shortcuts", .app, at: KeyPlace.everywhere, menu: true),
    ]
}

/// Keys that always do the same, because they belong to the arrangement on screen or to every Mac app.
public struct FixedKeys: Sendable, Hashable {
    public let title: String
    public let section: KeySection
    public let keys: [String]
    /// Where no command may use them.
    public let places: Set<KeyPlace>

    public static let all: [FixedKeys] = [
        FixedKeys(title: "Stop a series, or close what is open", section: .shooting, keys: ["Esc"], places: KeyPlace.everywhere),
        FixedKeys(title: "In an open grid of values", section: .camera, keys: ["Left", "Right", "Up", "Down"], places: []),
        FixedKeys(title: "Move one of your lines, or rotate it with Shift", section: .live, keys: ["Left", "Right", "Up", "Down"], places: []),
        FixedKeys(title: "Remove one of your lines", section: .live, keys: ["Delete"], places: []),
        FixedKeys(title: "Choose a photo in the library, or several with Shift", section: .photos, keys: ["Left", "Right", "Up", "Down", "Home", "End"], places: [.grid]),
        FixedKeys(title: "Go round the photos side by side", section: .photos, keys: ["Tab"], places: KeyPlace.judging),
        FixedKeys(title: "Undo", section: .marks, keys: ["⌘Z"], places: []),
        FixedKeys(title: "Choose a shoot", section: .importing, keys: ["Up", "Down"], places: [.importing]),
        FixedKeys(title: "Select a shoot, or leave out the selected photos", section: .importing, keys: ["Space"], places: [.importing]),
        FixedKeys(title: "Next or previous photo, or change the break between shoots", section: .importing, keys: ["Left", "Right"], places: [.importing]),
        FixedKeys(title: "Import", section: .importing, keys: ["Return"], places: [.importing]),
        FixedKeys(title: "Next or previous place, while looking for dust", section: .onSet, keys: ["Left", "Right"], places: []),
        FixedKeys(title: "It belongs there", section: .onSet, keys: ["Delete"], places: []),
        FixedKeys(title: "Settings", section: .app, keys: ["⌘,"], places: []),
    ]

    /// What every Mac app does with them.
    static let system: Set<String> = ["⌘Q", "⌥⌘Q", "⇧⌘Q", "⌘W", "⌥⌘W", "⌘H", "⌥⌘H", "⌘M", "⌥⌘M", "⌘,", "⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A", "⌘Space", "⌥⌘Space", "⌃⌘Space",
                                      "⌘Tab", "⇧⌘Tab", "⌃Tab", "⌃⇧Tab", "⌘`", "⇧⌘`", "⇧⌘3", "⇧⌘4", "⇧⌘5", "⌥⌘Esc", "⌃⌘F", "⌃⌘Q"]
}

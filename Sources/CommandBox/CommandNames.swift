import Shortcuts
import Words

/// What a command is called in the command box, and what else people call it. The titles on the Shortcuts page say more, but
/// they are sentences, and nobody types those.
public struct CommandName: Sendable {
    /// In English, as it can always be typed, too.
    let english: String
    public var title: String { loc(key: english) }
    public let symbol: String
    /// Other words for it, as other apps and photographers say them.
    let words: String
    /// How it is said when it is on or off: "Turn on Focus Peaking". False for what is only done once.
    public let isSwitch: Bool

    private init(_ title: String, _ symbol: String, _ words: String, isSwitch: Bool = false) { (self.english, self.symbol, self.isSwitch) = (title, symbol, isSwitch)
        self.words = WordTable.shared.isEnglish ? words : "\(title) \(words)"
    }

    public static func of(_ command: KeyCommand) -> CommandName? { all[command] }

    /// They work on the dial that was chosen last, need a second key, or are in the box in a better way: modes and setups have names there.
    public static let leftOut: Set<KeyCommand> = Set([.valueUp, .valueDown, .typeValue, .resetValue, .switchView, .commandBox] + KeyCommand.modes + KeyCommand.setups)

    static let all: [KeyCommand: CommandName] = [
        // Taking photos
        .takePhoto: .init("Take Photo", "camera", "shoot shutter release capture picture snap fire click trigger"),
        .takeWithoutFocus: .init("Take Photo Without Focusing", "camera", "shoot capture no autofocus af skip focus"),
        .series: .init("Series", "square.stack.3d.down.right", "bracket bracketing hdr focus stack stacking timelapse time-lapse interval intervalometer bulb long exposure self timer delay schedule burst"),
        .focusBeforeShot: .init("Focus Before Each Shot", "camera.metering.center.weighted", "autofocus af automatic focusing", isSwitch: true),
        .recordMovie: .init("Record Movie", "record.circle", "video film clip start stop recording"),
        .recordLiveView: .init("Record Live View", "inset.filled.rectangle.badge.record", "screen recording video behind the scenes"),
        .nextCamera: .init("Show Next Camera", "arrow.triangle.2.circlepath.camera", "switch change other second camera body"),
        .allCameras: .init("Take Photos with All Cameras", "camera.on.rectangle", "multi several cameras together at once trigger fire", isSwitch: true),
        // Live view
        .newestPhoto: .init("Open Newest Photo", "photo", "latest last recent review show picture preview"),
        .liveView: .init("Back to Live View", "camera.viewfinder", "close photo viewfinder preview return"),
        .zoom: .init("Zoom", "plus.magnifyingglass", "magnify enlarge closer 100 percent 1:1 loupe actual size pixels"),
        .rotateLeft: .init("Rotate Left", "rotate.left", "turn counterclockwise anticlockwise orientation"),
        .rotateRight: .init("Rotate Right", "rotate.right", "turn clockwise orientation"),
        .autoRotate: .init("Rotate with the Camera", "rectangle.portrait.rotate", "auto automatic rotation turn vertical portrait orientation", isSwitch: true),
        .assistants: .init("All Assistants", "square.grid.2x2", "tools helpers exposure focus aids overlays"),
        .histogram: .init("Histogram", "chart.bar.fill", "exposure levels graph tones rgb scope", isSwitch: true),
        .nextScope: .init("Next Histogram View", "waveform.path.ecg", "waveform parade vectorscope zones scopes"),
        .highlights: .init("Blown Highlights", "sun.max.trianglebadge.exclamationmark", "zebra zebras clipping clipped overexposed overexposure warning blinkies blown out burnt", isSwitch: true),
        .shadows: .init("Blocked Shadows", "moon", "clipping clipped underexposed underexposure crushed blacks warning", isSwitch: true),
        .falseColor: .init("False Color", "camera.filters", "colour exposure map ire heatmap", isSwitch: true),
        .mono: .init("Mono", "circle.lefthalf.filled", "black and white bw b&w monochrome grayscale greyscale", isSwitch: true),
        .peaking: .init("Focus Peaking", "scope", "sharp edges sharpness what is in focus outline manual focus aid", isSwitch: true),
        .focusAreas: .init("Focus Points", "viewfinder", "af points areas autofocus boxes where it focused", isSwitch: true),
        .overlays: .init("Grid Lines", "grid", "overlay overlays guides thirds composition rule crop marks", isSwitch: true),
        .nextGrid: .init("Next Grid Design", "grid", "overlay golden ratio spiral thirds diagonal"),
        .pictureOverlay: .init("Picture over the Live View", "photo.on.rectangle", "overlay layout image onion skin ghost reference comp transparent last photo", isSwitch: true),
        .mirror: .init("Mirror", "arrow.left.and.right.righttriangle.left.righttriangle.right", "flip selfie horizontal", isSwitch: true),
        .ownLines: .init("Edit Your Own Lines", "line.diagonal", "custom guides draw guide lines rulers"),
        .focusControls: .init("Focus Controls", "camera.metering.spot", "manual focus move lens focus motor pull rack range", isSwitch: true),
        .focusNearer: .init("Focus Nearer", "minus.magnifyingglass", "closer front move lens step"),
        .focusFarther: .init("Focus Farther", "plus.magnifyingglass", "further back away infinity move lens step"),
        .focusMuchNearer: .init("Focus Much Nearer", "minus.magnifyingglass", "closer front large step"),
        .focusMuchFarther: .init("Focus Much Farther", "plus.magnifyingglass", "further back away infinity large step"),
        .depth: .init("Depth of Field Preview", "camera.aperture", "dof stop down lens background blur", isSwitch: true),
        // Camera settings
        .shutterSpeed: .init("Shutter Speed", "timer", "exposure time tv"),
        .aperture: .init("Aperture", "camera.aperture", "f-stop f stop number iris av diaphragm"),
        .iso: .init("ISO", "dial.medium", "sensitivity gain noise"),
        .compensation: .init("Exposure Compensation", "plusminus", "ev brighter darker brightness"),
        .kelvin: .init("Color Temperature", "thermometer.medium", "kelvin colour warm cool white balance"),
        .resetExposure: .init("Set Exposure to Auto", "a.circle", "automatic reset exposure all values"),
        .quality: .init("File Format", "doc.badge.gearshape", "image quality raw craw jpeg jpg heif file format type size compression"),
        .whiteBalance: .init("White Balance", "thermometer.sun", "wb color colour temperature awb daylight tungsten"),
        .drive: .init("Drive", "square.stack", "burst continuous high speed single frame fps timer"),
        .metering: .init("Metering", "camera.metering.matrix", "light meter evaluative spot partial center weighted"),
        .focusMode: .init("Focus Mode", "camera.metering.center.weighted", "af mf one shot servo autofocus manual tracking"),
        .focusArea: .init("Focus Area", "viewfinder", "af area point zone face eye tracking spot"),
        .pictureStyle: .init("Picture Style", "paintpalette", "profile look neutral portrait faithful"),
        .aspectRatio: .init("Aspect Ratio", "aspectratio", "crop format square 16:9 4:3 1:1"),
        .shutterType: .init("Shutter Type", "camera.shutter.button", "electronic mechanical silent first curtain"),
        .neutral: .init("White Balance from Live View", "eyedropper", "gray grey card picker pipette neutral custom white balance click"),
        .cameraSettings: .init("All Camera Settings", "camera.badge.ellipsis", "menu options every setting image"),
        .customizeControls: .init("Choose Dials and Buttons", "switch.2", "customize customise arrange controls panel"),
        .allControls: .init("All Controls", "slider.horizontal.3", "every dial button tool simple fewer less more advanced screen", isSwitch: true),
        // Looking at photos
        .openLarge: .init("Cull", "rectangle.inset.filled", "open large choose select full review judge"),
        .nextPhoto: .init("Next Photo", "arrow.right", "forward following picture"),
        .previousPhoto: .init("Previous Photo", "arrow.left", "back before last picture"),
        .nextGroup: .init("Next Group", "arrow.down", "burst series stack"),
        .previousGroup: .init("Previous Group", "arrow.up", "burst series stack"),
        .firstPhoto: .init("First Photo", "arrow.left.to.line", "start beginning"),
        .lastPhoto: .init("Last Photo", "arrow.right.to.line", "end"),
        .nextUnrated: .init("Next Unrated Photo", "arrow.right.circle", "unjudged unmarked not rated"),
        .compare: .init("Compare Side by Side", "rectangle.split.2x1", "two photos difference versus"),
        .combine: .init("Preview Stack or HDR", "square.3.layers.3d", "focus stack bracket combine merge blend join gaps exposure fusion"),
        .keepOnly: .init("Keep This, Reject Others", "checkmark.rectangle.stack", "best of group only"),
        .draw: .init("Draw on Photo", "pencil.tip.crop.circle", "annotate sketch note pen mark up markup retouch notes"),
        .showDrawings: .init("Drawings", "scribble", "annotations sketches show hide", isSwitch: true),
        .adjust: .init("Adjust Photo", "slider.horizontal.below.sun.max", "edit develop exposure brightness white balance temperature tint color crop sliders lightroom", isSwitch: true),
        .crop: .init("Crop Photo", "crop", "trim cut aspect ratio frame"),
        .showOriginal: .init("Show Original Photo", "circle.lefthalf.filled", "before after compare unedited adjustments"),
        .darker: .init("Darken Photo", "sun.min", "darker exposure down stop"),
        .brighter: .init("Brighten Photo", "sun.max", "brighter lighter exposure up stop"),
        .cooler: .init("Cool Photo", "thermometer.low", "cooler colder bluer temperature white balance"),
        .warmer: .init("Warm Photo", "thermometer.high", "warmer yellower temperature white balance"),
        .closeUps: .init("Close-Ups of Faces", "person.crop.square", "eyes faces portrait check closed eyes", isSwitch: true),
        .photoInfo: .init("Info", "info.circle", "metadata exif details data camera settings of photo", isSwitch: true),
        .backToLibrary: .init("Back to All Photos", "square.grid.2x2", "grid library close stop culling"),
        .layOver: .init("Lay Photo over Live View", "square.on.square.dashed", "overlay compare ghost onion skin match"),
        .sendToLightroom: .init("Send to Lightroom Classic", "photo.stack", "adobe export lr import edit"),
        .sendDescription: .init("Send Description to Lightroom Classic", "text.below.photo", "caption keywords adobe lr"),
        .clientPreview: .init("Make Client Preview", "person.crop.rectangle", "background cleanup cutout remove background retouch share"),
        .editMarkingButtons: .init("Edit Marking Buttons", "slider.horizontal.below.rectangle", "customize rate label overlay buttons"),
        // Flags, stars and colors
        .pick: .init("Pick", "flag.fill", "flag keep keeper select favorite favourite approve"),
        .reject: .init("Reject", "xmark.circle", "discard bad throw out no delete trash"),
        .clearMarks: .init("Clear All Marks", "eraser", "unflag unrate remove flag stars label reset"),
        .noStars: .init("No Stars", "star.slash", "zero 0 remove rating unrate"),
        .star1: .init("1 Star", "star", "one rate rating"),
        .star2: .init("2 Stars", "star", "two rate rating"),
        .star3: .init("3 Stars", "star.leadinghalf.filled", "three rate rating"),
        .star4: .init("4 Stars", "star.fill", "four rate rating"),
        .star5: .init("5 Stars", "star.fill", "five rate rating best"),
        .red: .init("Red Label", "circle.fill", "color colour mark tag"),
        .yellow: .init("Yellow Label", "circle.fill", "color colour mark tag"),
        .green: .init("Green Label", "circle.fill", "color colour mark tag"),
        .blue: .init("Blue Label", "circle.fill", "color colour mark tag"),
        .purple: .init("Purple Label", "circle.fill", "color colour mark tag"),
        // Shoots and library
        .newShoot: .init("New Shoot", "folder.badge.plus", "create start session project job folder"),
        .newSet: .init("New Set", "plus.rectangle.on.folder", "create next look product dish outfit subfolder"),
        .changeSet: .init("Change Set", "folder", "look product dish outfit switch"),
        .barcodes: .init("Name Sets from Barcodes", "barcode.viewfinder", "qr code scan scanner sku", isSwitch: true),
        .shoot: .init("Go to Shoot", "camera", "shooting screen tether capture live"),
        .library: .init("Go to Library", "photo.on.rectangle.angled", "all photos browse catalog catalogue gallery"),
        .findPhotos: .init("Find Photos", "magnifyingglass", "search filter look for"),
        .saveSearch: .init("Save Search", "folder.badge.gearshape", "smart album collection filter"),
        .largerPhotos: .init("Larger Photos", "plus.magnifyingglass", "bigger thumbnails grid size"),
        .smallerPhotos: .init("Smaller Photos", "minus.magnifyingglass", "thumbnails grid size more"),
        .export: .init("Export", "square.and.arrow.up", "share airdrop mail send save deliver jpeg jpg hand over"),
        .copyToFolder: .init("Copy Photos to Folder", "folder.badge.plus", "export save deliver picks hand over"),
        .showInFinder: .init("Show in Finder", "finder", "reveal file folder location where are my photos"),
        .addFolder: .init("Add Folder to Library", "folder.badge.plus", "open existing photos drive"),
        // Importing
        .importPhotos: .init("Import Photos", "square.and.arrow.down", "memory card sd copy ingest download camera cfexpress"),
        .importFolder: .init("Import from Folder", "folder", "copy ingest drive"),
        .nameShoot: .init("Name the Shoot", "character.cursor.ibeam", "rename title import"),
        .judgeCard: .init("Cull Before Importing", "rectangle.inset.filled", "choose photos card"),
        .joinDay: .init("Join or Separate the Day", "calendar", "merge split shoots import"),
        .cullImported: .init("Cull Imported Photos", "rectangle.inset.filled", "choose select review import"),
        .startImport: .init("Start Importing", "square.and.arrow.down", "begin copy"),
        .stopImport: .init("Stop Importing", "stop.circle", "cancel end copy"),
        // On set
        .onSet: .init("On Set", "binoculars", "watch assistants microphone dust panel"),
        .watchSet: .init("Watch the Set", "eye", "set watchdog continuity moved changed light props", isSwitch: true),
        .useReference: .init("Use Photo as Reference", "photo.badge.checkmark", "approved hero compare continuity"),
        .flipReference: .init("Flip Between Photo and Reference", "arrow.left.arrow.right", "compare toggle before after"),
        .findFlaws: .init("Look for Dust and Hair", "sparkle.magnifyingglass", "flaws flaw finder spots lint scratches fingerprints clean retouch"),
        .voice: .init("Voice Control", "waveform", "microphone speech speak talk listen hands-free", isSwitch: true),
        // Setups
        .saveSetup: .init("Save Setup", "bookmark", "preset remember current settings store"),
        // Windows and display
        .inspector: .init("Inspector", "sidebar.right", "side panel right", isSwitch: true),
        .sidebar: .init("Sidebar", "sidebar.left", "side panel left", isSwitch: true),
        .clientDisplay: .init("Client Display", "rectangle.on.rectangle", "second external monitor screen tv projector", isSwitch: true),
        .shareWithClient: .init("Share with the Client", "person.2", "web page link ipad tablet browser review"),
        .phoneRemote: .init("Control from Phone or Tablet", "av.remote", "iphone ipad android remote control wireless app"),
        .wireless: .init("Connect over Wi-Fi", "wifi", "wifi wireless wlan network cable free pair connect camera"),
        .nightMode: .init("Night Mode", "moon", "red screen dark astro astrophotography", isSwitch: true),
        .help: .init("Keyboard Shortcuts", "keyboard", "keys hotkeys list cheat sheet"),
        .activityLog: .init("Activity Log", "list.bullet.rectangle", "history errors problems report"),
        .manual: .init("Clickstop Help", "questionmark.circle", "manual instructions support guide"),
        .tour: .init("Guided Tour", "signpost.right", "tutorial learn introduction walkthrough lesson"),
        .practiceKeys: .init("Practice Shortcuts", "keyboard.badge.eye", "learn train drill keys quiz"),
    ]
}

extension KeyCommand {
    /// What stands in the way when it cannot be done now.
    /// - Parameter place: what is on screen.
    public func obstacle(in place: KeyPlace, isConnected: Bool) -> String {
        let camera: Set<KeySection> = [.shooting, .camera]
        if !isConnected, camera.contains(sections[0]) || sections[0] == .live && self != .newestPhoto { return loc("Needs a camera") }
        if places.contains(place) {
            switch sections[0] {
            case .photos, .marks: return loc("Needs a photo")
            case .camera: return loc("Not in this shooting mode")
            case .setups, .shooting: return loc("Not possible right now")
            default: return loc("Not right now")
            }
        }
        if places.contains(.live) { return loc("Only while shooting") }
        if places == [.importing] || places == [.importing, .card] { return loc("Only during an import") }
        if places.contains(.photo) { return loc("Open a photo first") }
        return places.contains(.grid) ? loc("Only in the library") : loc("Only while culling")
    }
}

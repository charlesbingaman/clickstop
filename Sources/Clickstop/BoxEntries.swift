import AppKit
import Assist
import Cameras
import CommandBox
import Library
import LiveTools
import Looks
import Shoots
import SwiftUI
import Words

/// What can be typed and is no command: how each thing in the box's catalog is done here, and whether it is on.
@MainActor
struct BoxEntries {
    struct Entry {
        enum Deed {
            case once(() -> Void)
            case turn((Bool) -> Void)
            /// In percent.
            case amount((Double) -> Void)
            /// The line itself says what was asked.
            case tell
        }

        let entry: BoxStock.Entry
        let deed: Deed
    }

    private let actions: AppActions
    private let openSettings: () -> Void
    private var all: [Entry] = []

    private var model: ShootingModel { actions.model }
    private var settings: ScreenSettings { actions.settings }
    private var library: LibraryModel { actions.model.library }

    /// Everything there is now, with its state.
    static func collect(_ actions: AppActions, openSettings: @escaping () -> Void) -> [Entry] {
        var entries = BoxEntries(actions: actions, openSettings: openSettings)
        entries.tellWhatIsAsked()
        entries.addShootsAndLibrary()
        entries.addPhotos()
        entries.addPicture()
        entries.addLook()
        entries.addHelpers()
        entries.addApp()
        guard actions.model.purchases.isBasic else { return entries.all }
        let isPhoto = actions.isLarge
        return entries.all.map { needsPremium($0.entry, isPhoto: isPhoto) ? Entry(entry: $0.entry.with(obstacle: Premium.needed), deed: $0.deed) : $0 }
    }

    /// Whether the free version leaves it out.
    private static func needsPremium(_ entry: BoxStock.Entry, isPhoto: Bool) -> Bool {
        switch entry.detail {
        case "On Set", loc("Voice Control"), loc("Client"), loc("Files"), loc("Overlay"), loc("Setup"), loc("Shoots"), loc("Sets of This Shoot"): return true
        case "Grid Lines", loc("Crop Lines"), loc("Histogram View"): return !isPhoto
        default: break
        }
        if ["highlight limit", "shadow limit"].contains(entry.id) { return !isPhoto }
        return ["stack start", "stack end", "look new", "paste", "next name", "drive"].contains(entry.id) || entry.id.hasPrefix("peaking ")
    }

    private init(actions: AppActions, openSettings: @escaping () -> Void) { (self.actions, self.openSettings) = (actions, openSettings) }

    // MARK: Adding

    private mutating func add(_ entry: BoxStock.Entry, _ run: @escaping () -> Void) { all.append(Entry(entry: entry, deed: .once(run))) }

    private mutating func add(_ id: String, unless obstacle: String? = nil, _ run: @escaping () -> Void) {
        guard let item = BoxCatalog.items[id] else { return assertionFailure("\(id) is not in the catalog") }
        add(item.entry(obstacle: obstacle), run)
    }

    private mutating func turn(_ id: String, _ isOn: Bool, unless obstacle: String? = nil, _ set: @escaping (Bool) -> Void) {
        guard let item = BoxCatalog.items[id] else { return assertionFailure("\(id) is not in the catalog") }
        all.append(Entry(entry: item.entry(isOn: isOn, obstacle: obstacle), deed: .turn(set)))
    }

    /// Something on screen that is on or off.
    private mutating func turn(_ id: String, _ path: WritableKeyPath<ScreenChoices, Bool>) {
        let settings = settings
        turn(id, settings.choices[keyPath: path]) { settings.choices[keyPath: path] = $0 }
    }

    private mutating func amount(_ id: String, _ set: @escaping (Double) -> Void) {
        guard let item = BoxCatalog.items[id] else { return assertionFailure("\(id) is not in the catalog") }
        all.append(Entry(entry: item.entry(), deed: .amount(set)))
    }

    private mutating func tell(_ id: String, _ now: String?, unless obstacle: String) {
        guard let item = BoxCatalog.items[id] else { return assertionFailure("\(id) is not in the catalog") }
        all.append(Entry(entry: item.entry(now: now, obstacle: now == nil ? obstacle : nil), deed: .tell))
    }

    // MARK: Questions

    private mutating func tellWhatIsAsked() {
        let model = model, noCamera = loc("Needs a camera"), isConnected = model.isConnected
        tell("battery", isConnected ? model.camera.battery.map { "\($0)%" } : nil, unless: isConnected ? loc("The camera does not say") : noCamera)
        tell("card", isConnected ? model.camera.photosLeft.map { $0.formatted() } : nil, unless: isConnected ? loc("The camera does not say") : noCamera)
        let rooms = model.space.rooms.map { loc("\($0.free.formatted(.byteCount(style: .file))) on \($0.name)") }
        tell("drive", rooms.isEmpty ? nil : rooms.joined(separator: ", "), unless: loc("Known once there is a shoot"))
        tell("next name", isConnected ? model.nextName : nil, unless: noCamera)
        let values = [CameraSetting.mode, .shutterSpeed, .aperture, .iso, .exposureCompensation, .whiteBalance].compactMap { setting in
            (model.inUse(setting) ?? model.value(of: setting)).map { setting == .iso ? loc("ISO \($0.title)") : setting == .exposureCompensation ? loc("\($0.name) EV") : $0.title }
        }
        tell("exposure", isConnected && !values.isEmpty ? values.joined(separator: ", ") : nil, unless: noCamera)
        tell("connection", isConnected ? [model.cameraName, model.link?.name].compactMap { $0 }.joined(separator: ", ") : loc("No camera"), unless: noCamera)
        add("count", unless: !isConnected ? noCamera : model.canRequestShutterCount ? nil : loc("This camera does not say"), model.readShutterCount)
    }

    // MARK: Shoots and library

    private mutating func addShootsAndLibrary() {
        let model = model, library = library, actions = actions, shoots = model.shoots, obstacle = model.series.isRunning ? loc("A series is running") : nil
        for shoot in shoots.recent where shoot.folder != shoots.current?.folder {
            add(BoxCatalog.shoot(shoot.folder.path, shoot.title, obstacle: obstacle)) { model.startShoot(shoot) }
        }
        for set in shoots.sets() where set != shoots.current?.set { add(BoxCatalog.set(set, obstacle: obstacle)) { shoots.start(set: set) } }
        add("counter", unless: shoots.nextCount == shoots.naming.counterStart ? loc("It is at its start") : nil, shoots.restartCounter)

        /// The grid of photos, where these can be seen.
        func grid(_ then: @escaping () -> Void) -> () -> Void {
            {
                library.isOpen = true
                library.stopCulling()
                then()
            }
        }
        for search in library.saved { add(BoxCatalog.search("\(search.id)", search.name), grid { library.source = .saved(search.id) }) }
        for order in LibraryModel.Order.allCases { add("sort \(order.rawValue)", grid { library.order = order }) }
        add("clear filters", grid { (library.source, library.filter) = (.all, PhotoFilter()) })
        add("select all", grid { library.selectAll() })
        add("copy", unless: actions.copyPhotos == nil ? loc("Select or open a photo first") : nil) { actions.copyPhotos?() }
        add("paste", unless: !actions.isGrid ? loc("Open a shoot in the library first") : actions.pastePhotos == nil ? loc("There are no files on the clipboard") : nil) { actions.pastePhotos?() }
        add("select none", unless: library.selection.isEmpty ? loc("Nothing is selected") : nil) { library.select([]) }
    }

    // MARK: Photos

    private mutating func addPhotos() {
        let actions = actions, model = model, library = library
        let obstacle = actions.action(for: .export) == nil ? actions.isGrid ? loc("Select photos first") : loc("Open a photo first") : nil
        /// The sheet opens with this chosen, and shows what will go where.
        func export(_ id: String, _ key: String, _ value: String) {
            add("export \(id)", unless: obstacle) {
                Storage.defaults.set(value, forKey: key)
                actions.run(.export)
            }
        }
        for target in ExportTarget.allCases where target != .lightroom { export(target.rawValue, "exportTarget", target.rawValue) }
        for (id, kind) in [("small", ExportKind.small), ("full", .full), ("original", .original)] { export(id, "exportKind", kind.rawValue) }

        let desk = actions.shown, noPhoto = desk.current == nil || model.importer.isOpen ? loc("Open a photo first") : nil, group = desk.current.map { desk.group(of: $0.id) } ?? []
        add("look group", unless: noPhoto ?? (group.count < 2 ? loc("This photo has no group") : nil)) { desk.giveLook(to: group) }
        add("look all", unless: noPhoto ?? (desk.items.count < 2 ? loc("There are no others") : nil)) { desk.giveLook(to: desk.items) }
        turn("look new", desk.lookForNew != nil, unless: desk.lookForNew != nil ? nil : noPhoto ?? (!desk.takesNewPhotos ? loc("New photos arrive on the shooting screen") : desk.adjustment.isEmpty ? loc("Adjust this photo first") : nil)) { desk.useForNewPhotos($0) }
        add("look gray", unless: noPhoto) { if !desk.isPickingGray { desk.togglePickingGray() } }
        turn("moves on", \.cull.movesOn)
        turn("suggestions", \.cull.showsSuggestions)
        turn("marking bar", \.cull.showsBar)
        turn("taste", library.taste.isOn) { library.taste.isOn = $0 }
        turn("captions", library.describer.choices.isOn) { library.describer.choices.isOn = $0 }
        turn("send captions", library.describer.choices.sends) { library.describer.choices.sends = $0 }
        let settings = settings
        for (id, info) in [("info none", CullChoices.Info.none), ("info name", .name), ("info exposure", .exposure)] { add(id) { settings.choices.cull.info = info } }
        turn("movies", model.copiesMovies) { model.copiesMovies = $0 }
        turn("jpeg only", model.copiesOnlyJPEG) { model.copiesOnlyJPEG = $0 }
        let importer = model.importer
        add("backup", importer.chooseSecondRoot)
        add("no backup", unless: importer.secondRoot == nil ? loc("There is no second copy") : nil, importer.stopSecondCopies)
    }

    // MARK: What is over the picture

    private mutating func addPicture() {
        let model = model, settings = settings, isPhoto = actions.isLarge, focus = model.focus
        func onGrid(_ choices: inout ScreenChoices) { if isPhoto { choices.cull.showsGuides = true } else { choices.showsGuides = true } }
        func onHistogram(_ choices: inout ScreenChoices) { if isPhoto { choices.cull.showsTones = true } else { choices.showsHistogram = true } }

        add("clean") {
            settings.change(loc("Hide Everything over the Picture")) {
                if isPhoto {
                    ($0.cull.showsFocusPoints, $0.cull.showsHighlights, $0.cull.showsShadows, $0.cull.showsGuides, $0.cull.info) = (false, false, false, false, .none)
                } else {
                    ($0.showsHistogram, $0.showsGuides, $0.showsFocus, $0.showsExposure, $0.showsLastPhoto) = (false, false, false, false, false)
                    ($0.tools.falseColor, $0.tools.highlights, $0.tools.shadows, $0.tools.mono, $0.tools.peaking) = (false, false, false, false, false)
                }
            }
        }
        turn("new photos", \.showsNewPhotos)
        for color in ImageTools.PeakingColor.allCases { add("peaking \(color.rawValue)") { (settings.choices.tools.peakingColor, settings.choices.tools.peaking) = (color, true) } }
        for strength in ImageTools.PeakingStrength.allCases { add("peaking \(strength.rawValue)") { (settings.choices.tools.peakingStrength, settings.choices.tools.peaking) = (strength, true) } }
        amount("highlight limit") { percent in
            if isPhoto { (settings.choices.cull.limits.highlights, settings.choices.cull.showsHighlights) = (percent, true) } else { (settings.choices.tools.highlightLimit, settings.choices.tools.highlights) = (percent, true) }
        }
        amount("shadow limit") { percent in
            if isPhoto { (settings.choices.cull.limits.shadows, settings.choices.cull.showsShadows) = (percent, true) } else { (settings.choices.tools.shadowLimit, settings.choices.tools.shadows) = (percent, true) }
        }

        // Focus
        let cannotMove = focus.canMove ? nil : model.isConnected ? loc("This camera\u{2019}s lens cannot be moved from here") : loc("Needs a camera")
        turn("magnify", focus.magnifies) { isOn in
            focus.objectWillChange.send()
            focus.magnifies = isOn
        }
        for step in FocusStep.allCases { add("focus step \(step.rawValue)", unless: cannotMove) { focus.step = step } }
        add("stack start", unless: cannotMove) {
            focus.isOpen = true
            focus.markNear()
        }
        add("stack end", unless: cannotMove ?? (focus.nearMark == nil ? loc("Set the stack start first") : focus.nearMark == focus.position ? loc("Move the focus to the far end first") : nil), focus.markFar)

        // Histogram
        for kind in ScopeKind.allCases where kind != .histogram {
            add(BoxCatalog.scope(kind.rawValue, kind.symbol)) {
                settings.choices.scopes.kind = kind
                onHistogram(&settings.choices)
            }
        }
        for corner in ScreenChoices.Corner.allCases { add("corner \(corner.rawValue)") { (settings.choices.histogramCorner, settings.choices.showsHistogram) = (corner, true) } }
        for channels in ScopeChoices.Channels.allCases {
            add("channels \(channels.rawValue)") {
                (settings.choices.scopes.kind, settings.choices.scopes.channels) = (.histogram, channels)
                onHistogram(&settings.choices)
            }
        }
        turn("raise", \.scopes.liftsSmall)
        turn("skin", \.scopes.showsSkinLine)
        add("point", unless: !isPhoto && !model.hasFrame ? loc("Needs a picture") : settings.choices.scopes.canAddPoint ? nil : loc("There are as many as there can be")) {
            onHistogram(&settings.choices)
            settings.isPlacingPoint = true
        }
        add("no points", unless: settings.choices.scopes.points.isEmpty ? loc("There are none") : nil) { settings.choices.scopes.removePoints() }

        // Lines and crop
        for kind in Overlay.Kind.allCases where !isPhoto || kind != .lines || !settings.choices.lines.isEmpty { add(BoxCatalog.grid(kind.rawValue)) { settings.showGrid(kind, isPhoto: isPhoto) } }
        for ratio in FrameRatio.usual {
            add("crop \(ratio.name)") {
                settings.chooseCrop(ratio)
                onGrid(&settings.choices)
            }
        }
        add("no crop", unless: settings.choices.overlaySet.crop.ratio == nil ? loc("There are none") : nil) { settings.chooseCrop(nil) }
        turn("crop border", settings.choices.overlaySet.crop.hasBorder) { isOn in settings.change(loc("Change Crop")) { $0.overlaySet.crop.hasBorder = isOn } }

        // A picture over the live view
        add("overlay last") { settings.change(loc("Change Picture")) { ($0.picture.source, $0.showsLastPhoto) = (.lastPhoto, true) } }
        add("overlay file") { do { try settings.choosePicture() } catch { model.report(loc("The picture could not be used. \(error.localizedDescription)")) } }
        amount("overlay opacity") { percent in settings.change(loc("Change Picture")) { ($0.picture.opacity, $0.showsLastPhoto) = (percent / 100, true) } }
        for blend in PictureOverlay.Blend.allCases { add("blend \(blend.rawValue)") { settings.change(loc("Change Picture")) { ($0.picture.blend, $0.showsLastPhoto) = (blend, true) } } }
    }

    // MARK: How the app looks

    private mutating func addLook() {
        let settings = settings, looks = settings.looks, night = settings.night, place: Look.Place = library.isOpen ? .library : actions.isLarge ? .photo : .shooting
        for look in Look.Appearance.allCases { add(BoxCatalog.appearance(look.rawValue)) { looks.look.appearance = look } }
        for tint in Look.Tint.all { add("tint \(tint.name)") { looks.look.tint = tint } }
        for surround in Look.Surround.all { add("surround \(surround.name)") { looks.look[surroundOf: place] = surround } }
        for glass in Look.Glass.allCases { add("glass \(glass.rawValue)") { looks.look.glass = glass } }
        amount("night brightness") { percent in
            night.look.brightness = percent / 100
            night.isOn = true
        }
        turn("night all", night.look.coversAllDisplays, unless: NSScreen.screens.count > 1 ? nil : loc("There is only one display")) { night.look.coversAllDisplays = $0 }
        for layout in PanelLayout.allCases { add(BoxCatalog.layout(layout.rawValue, layout.title)) { settings.choices.layout = layout } }
        turn("photos aside", \.movesPhotosAside)
        add("panel sizes") { settings.choices.sizes = PanelSizes() }
    }

    // MARK: On set

    private mutating func addHelpers() {
        let onSet = model.onSet, voice = model.voice, client = model.client
        turn("dust always", onSet.choices.findsFlaws) { onSet.choices.findsFlaws = $0 }
        turn("groups", onSet.choices.followsGroups) { onSet.choices.followsGroups = $0 }
        for signal in OnSet.Choices.Signal.allCases { add("signal \(signal.rawValue)") { onSet.choices.signal = signal } }
        for care in SetCheck.Care.allCases { add("care \(care.rawValue)") { onSet.choices.care = care } }
        turn("voice name", voice.choices.needsName) { voice.choices.needsName = $0 }
        for answer in VoiceControl.Choices.Answer.allCases { add("answer \(answer.rawValue)") { voice.choices.answer = answer } }

        func set<Value>(_ path: ReferenceWritableKeyPath<ClientReview, Value>, _ value: Value) {
            client.objectWillChange.send()
            client[keyPath: path] = value
        }
        add("client live") { set(\.source, .live) }
        add("client photos") { set(\.source, .photo) }
        turn("client names", client.showsNames) { set(\.showsNames, $0) }
        turn("client crop", client.showsCrop) { set(\.showsCrop, $0) }
        turn("client grid", client.showsOverlays) { set(\.showsOverlays, $0) }
    }

    // MARK: The app

    private mutating func addApp() {
        let model = model, settings = settings, openSettings = openSettings
        for setup in settings.setups { add(BoxCatalog.setup("\(setup.id)", setup.name)) { settings.use(setup, on: model) } }
        for (name, entry) in BoxCatalog.panes {
            add(entry) {
                Storage.defaults.set(name, forKey: "settingsPane")
                openSettings()
            }
        }
        add("settings", openSettings)
        add("quit") { NSApp.terminate(nil) }
        add("purchase", unless: model.purchases.isLimited ? nil : loc("This copy of Clickstop has no trial and no limits")) { [openWindow = actions.openWindow] in openWindow(id: Purchases.window) }
        add("full screen") { NSApp.mainWindow?.toggleFullScreen(nil) }
        add("toolbar") { NSApp.mainWindow?.runToolbarCustomizationPalette(nil) }
        add("demo", unless: model.isConnected ? loc("A camera is connected") : nil) { model.startDemo() }
        add("setup lightroom", model.lightroom.setUp)
        add("open lightroom", model.lightroom.open)
        for camera in model.wireless.cameras {
            let id = camera.id, wireless = model.wireless, name = "\(camera.name)"
            switch camera.stage {
            case .connected:
                add(.init("leave \(id)", loc("Disconnect \(name)"), "wifi.slash", detail: loc("Wi-Fi"), words: "wireless end", says: ["disconnect", "disconnect camera", "disconnect wifi", "end wifi connection"])) { wireless.disconnect(id) }
            case .ready:
                add(.init("join \(id)", loc("Connect \(name)"), "wifi", detail: loc("Wi-Fi"), words: "wireless pair", says: ["connect \(name)"])) { wireless.connect(id) }
            default: break
            }
        }
    }
}

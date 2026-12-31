import Cameras
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Everything the app can do, in the menu bar. The same items are always there, and dim when
/// they do not apply.
struct AppMenus: Commands {
    private static let privacy = URL(string: "https://github.com/charlesbingaman/clickstop/blob/main/docs/privacy\(WordTable.shared.isEnglish ? "" : ".\(WordTable.shared.language.prefix(2))").md")!

    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ObservedObject private var shoots: ShootBook
    @ObservedObject private var importer: ImportModel
    @ObservedObject private var marks: MarkBook
    @ObservedObject private var series: SeriesControl
    @ObservedObject private var focus: FocusControl
    @ObservedObject private var desk: PhotoDesk
    @ObservedObject private var library: LibraryModel
    @ObservedObject private var place: ShownPlace
    @ObservedObject private var culled: PhotoDesk
    @ObservedObject private var choice: LibraryChoice
    @ObservedObject private var client: ClientReview
    @ObservedObject private var purchases: Purchases
    private let onSet: OnSet
    private let voice: VoiceControl
    @ObservedObject private var night: NightMode
    @ObservedObject private var recorder: LiveRecorder

    @AppStorage("showsPhotoInfo", store: Storage.defaults) private var showsInfo = false
    @AppStorage(Pen.shows, store: Storage.defaults) private var showsDrawings = true
    @AppStorage(SidebarPlace.library.shows, store: Storage.defaults) private var showsShoots = true
    @AppStorage(SidebarPlace.marks.shows, store: Storage.defaults) private var showsMarkSets = true
    @Environment(\.openWindow) private var openWindow

    init(model: ShootingModel, settings: ScreenSettings) {
        self.model = model
        self.settings = settings
        shoots = model.shoots
        importer = model.importer
        marks = model.marks
        series = model.series
        focus = model.focus
        desk = model.desk
        library = model.library
        place = model.library.shown
        culled = model.library.desk
        choice = model.library.choice
        (client, purchases) = (model.client, model.purchases)
        (onSet, voice) = (model.onSet, model.voice)
        night = settings.night
        recorder = model.recorder
    }

    private var actions: AppActions { AppActions(model: model, settings: settings, openWindow: openWindow) }

    /// An item for a command, with its shortcut, and dim when it cannot be done now.
    private func item(_ command: KeyCommand, _ title: String, _ symbol: String? = nil, isOn: Bool? = nil) -> some View {
        CommandItem(command: command, title: title, symbol: symbol, isOn: isOn, isLocked: actions.isLocked(command), keys: settings.keys, action: actions.action(for: command))
    }

    /// Something without a command, which the free version does not have.
    @ViewBuilder private func premium<Content: View>(_ title: String, _ symbol: String? = nil, isFree: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        if purchases.isBasic, !isFree { LockedItem(title: title, symbol: symbol, offer: purchases.offer) } else { content() }
    }

    private func tool(_ tool: ShootingTool) -> some View {
        ToolItem(tool: tool, isLocked: actions.isLocked(tool.command), keys: settings.keys, offer: purchases.offer)
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) { PurchaseItem(purchases: model.purchases) }
        CommandGroup(replacing: .newItem) {
            item(.newShoot, loc("New Shoot…"), "folder.badge.plus")
            item(.newSet, loc("New Set…"), "plus.rectangle.on.folder")
            CodeReaderItem(codes: model.codes, isLocked: actions.isLocked(.barcodes), keys: settings.keys, action: actions.action(for: .barcodes))
            Divider()
            item(.importPhotos, loc("Import Photos…"), "square.and.arrow.down")
            item(.importFolder, loc("Import from Folder…"))
            item(.addFolder, loc("Add Folder to Library…"), "folder.badge.plus")
            item(.export, loc("Export…"), "square.and.arrow.up")
            item(.copyToFolder, loc("Copy Photos to Folder…"))
            item(.saveSearch, loc("Save Search…"))
            Divider()
            item(.startImport, loc("Start Importing"))
            item(.stopImport, loc("Stop Importing"))
            item(.cullImported, loc("Cull Imported Photos"))
        }
        CommandGroup(after: .newItem) { item(.showInFinder, loc("Show in Finder"), "finder") }
        CommandGroup(after: .textEditing) {
            item(.findPhotos, loc("Find Photos…"), "magnifyingglass")
            item(.commandBox, loc("Type What You Want…"), "text.cursor")
        }
        CommandGroup(replacing: .sidebar) {
            let sidebar = actions.sidebar
            item(.sidebar, (sidebar == .marks ? showsMarkSets : showsShoots) || sidebar == nil ? loc("Hide Sidebar") : loc("Show Sidebar"), "sidebar.left")
        }
        ToolbarCommands()
        CommandGroup(before: .toolbar) { view }
        CommandMenu("Camera") { camera }
        CommandMenu("Photo") { photo }
        CommandGroup(replacing: .help) {
            item(.manual, loc("Clickstop Help"), "questionmark.circle")
            item(.tour, loc("Guided Tour"), "signpost.right")
            TourItems(tour: settings.help.tour)
            Divider()
            item(.help, loc("Keyboard Shortcuts"), "keyboard")
            item(.practiceKeys, loc("Practice Shortcuts"), "keyboard.badge.eye")
            Divider()
            item(.activityLog, loc("Activity Log"), "list.bullet.rectangle")
            Divider()
            // Apple asks for a link in the app. It opens in the browser, so that Clickstop itself still calls no server.
            Link(destination: Self.privacy) { Label("Privacy Policy", systemImage: "hand.raised") }
        }
    }

    // MARK: View

    @ViewBuilder private var view: some View {
        let isPhoto = actions.isLarge
        item(.shoot, loc("Shoot"), "camera")
        item(.library, loc("Library"), "photo.on.rectangle.angled")
        Divider()
        Picker("Sort Library", systemImage: "arrow.up.arrow.down", selection: $library.order) {
            ForEach(LibraryModel.Order.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
        }
        .disabled(!actions.isGrid)
        item(.largerPhotos, loc("Larger Photos"), "plus.magnifyingglass")
        item(.smallerPhotos, loc("Smaller Photos"), "minus.magnifyingglass")
        item(.closeUps, loc("Close-Ups"), isOn: settings.choices.cull.showsCloseUps)
        Divider()
        Picker("Layout", systemImage: "rectangle.split.2x1", selection: $settings.choices.layout) {
            ForEach(PanelLayout.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Button("Reset Panel Sizes") { settings.choices.sizes = PanelSizes() }
        item(.allControls, loc("All Controls"), isOn: settings.choices.showsAllControls)
        item(.customizeControls, loc("Customize Dials and Buttons…"), "switch.2")
        Divider()
        ForEach(settings.exposureTools + settings.framingTools.filter { $0.command != .focusBeforeShot }) { tool($0) }
        item(.rotateLeft, loc("Rotate Left"), "rotate.left")
        item(.rotateRight, loc("Rotate Right"), "rotate.right")
        item(.autoRotate, loc("Rotate with the Camera"), isOn: model.followsCamera)
        premium(loc("Histogram View"), "chart.bar.fill", isFree: isPhoto) { Menu("Histogram View", systemImage: "chart.bar.fill") { ScopeItems(settings: settings, isAll: true) } }
        item(.nextScope, loc("Next Histogram View"))
        premium(loc("Grid Design"), "grid", isFree: isPhoto) { Menu("Grid Design", systemImage: "grid") { GridItems(settings: settings, isPhoto: isPhoto) } }
        item(.nextGrid, loc("Next Grid Design"))
        premium(loc("Grid Line Set"), "grid", isFree: isPhoto) {
            Picker("Grid Line Set", systemImage: "grid", selection: $settings.choices.overlayIndex) {
                ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(index) }
            }
        }
        premium(loc("Add Grid Lines"), isFree: isPhoto) { Menu("Add Grid Lines") { ForEach(Overlay.Kind.allCases, id: \.self) { kind in Button(loc(key: kind.rawValue)) { settings.addOverlay(kind) } } } }
        item(.ownLines, settings.isEditingLines ? loc("Finish Editing Lines") : loc("Edit Your Own Lines"))
        premium(loc("Crop Lines"), isFree: isPhoto) { CropPicker(settings: settings) }
        item(.clientDisplay, client.isDisplaying ? loc("Hide Client Display") : loc("Show Client Display"), "rectangle.on.rectangle")
        item(.shareWithClient, loc("Share with the Client…"), "person.2")
        Menu("Appearance", systemImage: "circle.lefthalf.filled") { LookItems(looks: settings.looks) }
        Menu("Around the Picture", systemImage: "photo.artframe") { SurroundItems(looks: settings.looks, place: library.isOpen || desk.current != nil ? .photo : .shooting, hasTitle: false) }
        item(.nightMode, loc("Night Mode"), "moon", isOn: night.isOn)
        if importer.isOpen {
            item(.inspector, importer.showsInspector ? loc("Hide Import Inspector") : loc("Show Import Inspector"), "sidebar.right")
        } else if library.isOpen {
            item(.inspector, showsInfo ? loc("Hide Info") : loc("Show Info"), ToolSymbol.info)
        } else {
            item(.inspector, settings.showsInspector ? loc("Hide Grid Line Inspector") : loc("Show Grid Line Inspector"), "sidebar.right")
        }
        Divider()
    }

    // MARK: Camera

    @ViewBuilder private var camera: some View {
        item(.takePhoto, series.isRunning ? loc("Stop Series") : series.plan.isJustOnePhoto ? loc("Take Photo") : loc("Start Series"), "camera")
        item(.takeWithoutFocus, loc("Take Photo Without Focusing"))
        ForEach(settings.framingTools.filter { $0.command == .focusBeforeShot }) { tool($0) }
        item(.series, loc("Series…"))
        item(.recordMovie, model.camera.isRecording ? loc("Stop Recording") : loc("Record Movie"), model.camera.isRecording ? "stop.circle" : "record.circle")
        premium(loc("Copy Movies to This Mac")) { Toggle("Copy Movies to This Mac", isOn: $model.copiesMovies) }
        item(.recordLiveView, recorder.since == nil ? loc("Record Live View") : loc("Stop Recording Live View"), "inset.filled.rectangle.badge.record")
        item(.wireless, loc("Connect over Wi-Fi…"), "wifi")
        item(.phoneRemote, loc("Control from Phone or Tablet…"), "av.remote")
        Divider()
        tool(model.zoomTool).disabled(!model.isConnected)
        item(.depth, loc("Depth of Field Preview"), isOn: model.showsDepth)
        item(.focusControls, focus.isOpen ? loc("Hide Focus Controls") : loc("Show Focus Controls"))
        item(.focusNearer, loc("Focus Nearer"))
        item(.focusFarther, loc("Focus Farther"))
        item(.neutral, loc("White Balance from Live View"), "eyedropper")
        Divider()
        premium(loc("On Set"), "binoculars") { OnSetItems(onSet: onSet, voice: voice, keys: settings.keys, actions: actions) }
        Divider()
        choice(of: .mode)
        ForEach(CameraSetting.forDials, id: \.self, content: choice)
        item(.resetExposure, loc("Set Exposure to Auto"))
        Divider()
        ForEach(CameraSetting.forTiles, id: \.self, content: choice)
        item(.cameraSettings, loc("All Camera Settings…"))
        Divider()
        premium(loc("Setups"), "bookmark") { Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings, hasKeys: true) } }
        Divider()
        item(.nextCamera, loc("Show Next Camera"), "arrow.triangle.2.circlepath.camera")
        item(.allCameras, loc("Take Photos with All Cameras"), isOn: model.firesAll)
        Button("Read Shutter Count", action: model.readShutterCount).disabled(!model.canRequestShutterCount)
        Button("Copy Timing Report", action: model.copyReport)
        Button("Use Demo Camera") { model.startDemo() }.disabled(model.isConnected)
    }

    private func choice(of setting: CameraSetting) -> some View {
        let values = model.camera.choices[setting] ?? []
        return Picker(setting.title, selection: model.choice(of: setting)) {
            ForEach(values, id: \.self) { Text($0.title).tag(SettingValue?.some($0)) }
        }
        .disabled(values.isEmpty)
    }

    // MARK: Photo

    @ViewBuilder private var photo: some View {
        let actions = actions, shown = actions.shown, isGrid = actions.isGrid
        let marks = (shown.current?.id ?? (isGrid ? library.activeItem?.id : nil)).map { self.marks[$0] } ?? PhotoMarks()
        if library.isOpen { item(.openLarge, loc("Cull"), "rectangle.inset.filled") } else { item(.newestPhoto, loc("Open Newest Photo"), "photo") }
        item(.nextPhoto, loc("Next Photo"), "arrow.right")
        item(.previousPhoto, loc("Previous Photo"), "arrow.left")
        item(.nextGroup, loc("Next Group"))
        item(.previousGroup, loc("Previous Group"))
        item(.nextUnrated, loc("Next Unrated Photo"))
        if library.isOpen {
            item(.backToLibrary, loc("Back to Library"), "square.grid.2x2")
        } else {
            item(.layOver, loc("Lay Over Live View"))
            item(.liveView, loc("Back to Live View"), "camera.viewfinder")
        }
        Divider()
        Button("Zoom", systemImage: "plus.magnifyingglass") { shown.toggleZoom() }.disabled(!actions.isLarge)
        item(.compare, shown.isComparing ? loc("Stop Comparing") : loc("Compare"), "rectangle.split.2x1")
        item(.combine, shown.combined == nil ? loc("Preview as Stack or HDR") : loc("Stop Previewing"), ToolSymbol.combined)
        item(.keepOnly, loc("Keep This, Reject Others"), "checkmark.rectangle.stack")
        Divider()
        item(.draw, shown.isDrawing ? loc("Stop Drawing") : loc("Draw on Photo"), "pencil.tip.crop.circle")
        item(.showDrawings, loc("Show Drawings"), isOn: showsDrawings)
        Divider()
        item(.adjust, loc("Adjust Exposure and Color"), isOn: settings.choices.cull.showsAdjusting)
        item(.crop, loc("Crop"), ToolSymbol.crop)
        item(.showOriginal, loc("Show Original"), isOn: shown.showsOriginal)
        Divider()
        ForEach(settings.choices.markSets(in: library.isOpen ? .culling : .shooting), id: \.index) { index, set in
            Toggle(isOn: Binding(get: { shown.markSet == index }, set: { _ in shown.toggleMarking(index) })) {
                Label(loc("Mark with \(set.name)"), systemImage: set.symbol)
            }
            .disabled(shown.items.isEmpty)
        }
        item(.editMarkingButtons, loc("Edit Marking Buttons…"), "slider.horizontal.below.rectangle")
        Divider()
        MarkPickers(marks: marks) { name, change in
            if isGrid { library.mark(name, change) } else { shown.mark(name, change) }
        }
        .disabled(!actions.hasPhoto)
        Divider()
        item(.sendToLightroom, loc("Send to Lightroom Classic"), "photo.stack")
        item(.sendDescription, loc("Send Description to Lightroom Classic"))
        item(.clientPreview, loc("Make Client Preview…"), "person.and.background.dotted")
        OpenWithMenu(records: isGrid ? library.selectedItems.map(\.record) : [shown.current?.record].compactMap { $0 })
        Divider()
        Menu("Assistants for Photos") { PhotoAssistants(settings: settings, desk: importer.cull.isOpen ? importer.cull.desk : shown) }
        Menu("Culling Options") { CullOptions(settings: settings) }
    }
}

/// An item in the menu bar for a command: with its shortcut, and dim when it cannot be done now.
private struct CommandItem: View {
    let command: KeyCommand
    let title: String
    var symbol: String?
    /// Nil for a command that is not switched on and off.
    var isOn: Bool?
    /// Whether it opens the window that sells Premium.
    var isLocked = false
    let keys: KeyMap
    let action: (() -> Void)?

    var body: some View {
        Group {
            if let isOn, !isLocked {
                Toggle(isOn: Binding(get: { isOn }, set: { _ in action?() })) { label }
            } else {
                Button { action?() } label: { label }
            }
        }
        .badge(isLocked ? Text("Premium") : nil)
        .menuKey(command, keys)
        .disabled(action == nil)
    }

    @ViewBuilder private var label: some View { if let symbol { Label(title, systemImage: symbol) } else { Text(title) } }
}

/// The same for what has no command, or a menu full of it.
private struct LockedItem: View {
    let title: String
    let symbol: String?
    let offer: () -> Void

    var body: some View {
        Button(action: offer) { if let symbol { Label(title, systemImage: symbol) } else { Text(title) } }.badge(Text("Premium"))
    }
}

private struct CodeReaderItem: View {
    @ObservedObject var codes: CodeReader
    let isLocked: Bool
    let keys: KeyMap
    let action: (() -> Void)?

    var body: some View {
        CommandItem(command: .barcodes, title: loc("Name Sets from Barcodes"), symbol: "barcode.viewfinder", isOn: codes.isOn, isLocked: isLocked, keys: keys, action: action)
    }
}

/// The card of the tour never takes the keyboard, so its buttons are here too.
private struct TourItems: View {
    @ObservedObject var tour: TourGuide

    var body: some View {
        Button("Next Step of the Tour", action: tour.next).disabled(!tour.isRunning)
        Button("End the Tour", action: tour.end).disabled(!tour.isRunning)
    }
}

private struct OnSetItems: View {
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl
    let keys: KeyMap
    let actions: AppActions

    var body: some View {
        Menu("On Set", systemImage: "binoculars") {
            item(.onSet, loc("Show On Set"))
            Divider()
            item(.watchSet, loc("Watch the Set"), isOn: onSet.choices.watchesSet)
            item(.useReference, loc("Use Photo as Reference"))
            item(.flipReference, loc("Flip Between Photo and Reference"))
            Divider()
            Toggle("Look for Dust and Hair in New Photos", isOn: $onSet.choices.findsFlaws)
            item(.findFlaws, loc("Look for Flaws Now"))
            Divider()
            Toggle("Follow Everyone in Group Shots", isOn: $onSet.choices.followsGroups)
            Divider()
            item(.voice, loc("Voice Control"), isOn: voice.isOn)
            MicrophonePicker(voice: voice, microphones: voice.microphones)
            AnswerPicker(voice: voice, title: loc("Voice Control Answers With"))
        }
    }

    private func item(_ command: KeyCommand, _ title: String, isOn: Bool? = nil) -> some View {
        CommandItem(command: command, title: title, isOn: isOn, keys: keys, action: actions.action(for: command))
    }
}

private struct ToolItem: View {
    let tool: ShootingTool
    let isLocked: Bool
    let keys: KeyMap
    let offer: () -> Void

    var body: some View {
        Group {
            if isLocked {
                LockedItem(title: tool.name, symbol: tool.symbol, offer: offer)
            } else {
                Toggle(isOn: Binding(get: { tool.isOn }, set: { _ in tool.toggle() })) { Label(tool.name, systemImage: tool.symbol) }
            }
        }
        .menuKey(tool.command, keys)
    }
}


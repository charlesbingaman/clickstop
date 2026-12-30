import Cameras
import LiveTools
import Shoots
import Shortcuts
import SwiftUI

/// Everything the app can do, in the menu bar. The same items are always there, and dim when
/// they do not apply.
struct AppMenus: Commands {
    private static let privacy = URL(string: "https://github.com/charlesbingaman/clickstop/blob/main/docs/privacy.md")!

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
            item(.newShoot, "New Shoot…", "folder.badge.plus")
            item(.newSet, "New Set…", "plus.rectangle.on.folder")
            CodeReaderItem(codes: model.codes, isLocked: actions.isLocked(.barcodes), keys: settings.keys, action: actions.action(for: .barcodes))
            Divider()
            item(.importPhotos, "Import Photos…", "square.and.arrow.down")
            item(.importFolder, "Import from Folder…")
            item(.addFolder, "Add Folder to Library…", "folder.badge.plus")
            item(.export, "Export…", "square.and.arrow.up")
            item(.copyToFolder, "Copy Photos to Folder…")
            item(.saveSearch, "Save Search…")
            Divider()
            item(.startImport, "Start Importing")
            item(.stopImport, "Stop Importing")
            item(.cullImported, "Cull Imported Photos")
        }
        CommandGroup(after: .newItem) { item(.showInFinder, "Show in Finder", "finder") }
        CommandGroup(after: .textEditing) {
            item(.findPhotos, "Find Photos…", "magnifyingglass")
            item(.commandBox, "Type What You Want…", "text.cursor")
        }
        CommandGroup(replacing: .sidebar) {
            let sidebar = actions.sidebar
            item(.sidebar, (sidebar == .marks ? showsMarkSets : showsShoots) || sidebar == nil ? "Hide Sidebar" : "Show Sidebar", "sidebar.left")
        }
        ToolbarCommands()
        CommandGroup(before: .toolbar) { view }
        CommandMenu("Camera") { camera }
        CommandMenu("Photo") { photo }
        CommandGroup(replacing: .help) {
            item(.manual, "Clickstop Help", "questionmark.circle")
            item(.tour, "Guided Tour", "signpost.right")
            TourItems(tour: settings.help.tour)
            Divider()
            item(.help, "Keyboard Shortcuts", "keyboard")
            item(.practiceKeys, "Practice Shortcuts", "keyboard.badge.eye")
            Divider()
            item(.activityLog, "Activity Log", "list.bullet.rectangle")
            Divider()
            // Apple asks for a link in the app. It opens in the browser, so that Clickstop itself still calls no server.
            Link(destination: Self.privacy) { Label("Privacy Policy", systemImage: "hand.raised") }
        }
    }

    // MARK: View

    @ViewBuilder private var view: some View {
        let isPhoto = actions.isLarge
        item(.shoot, "Shoot", "camera")
        item(.library, "Library", "photo.on.rectangle.angled")
        Divider()
        Picker("Sort Library", systemImage: "arrow.up.arrow.down", selection: $library.order) {
            ForEach(LibraryModel.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .disabled(!actions.isGrid)
        item(.largerPhotos, "Larger Photos", "plus.magnifyingglass")
        item(.smallerPhotos, "Smaller Photos", "minus.magnifyingglass")
        item(.closeUps, "Close-Ups", isOn: settings.choices.cull.showsCloseUps)
        Divider()
        Picker("Layout", systemImage: "rectangle.split.2x1", selection: $settings.choices.layout) {
            ForEach(PanelLayout.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Button("Reset Panel Sizes") { settings.choices.sizes = PanelSizes() }
        item(.allControls, "All Controls", isOn: settings.choices.showsAllControls)
        item(.customizeControls, "Customize Dials and Buttons…", "switch.2")
        Divider()
        ForEach(settings.exposureTools + settings.framingTools.filter { $0.command != .focusBeforeShot }) { tool($0) }
        item(.rotateLeft, "Rotate Left", "rotate.left")
        item(.rotateRight, "Rotate Right", "rotate.right")
        item(.autoRotate, "Rotate with the Camera", isOn: model.followsCamera)
        premium("Histogram View", "chart.bar.fill", isFree: isPhoto) { Menu("Histogram View", systemImage: "chart.bar.fill") { ScopeItems(settings: settings, isAll: true) } }
        item(.nextScope, "Next Histogram View")
        premium("Grid Design", "grid", isFree: isPhoto) { Menu("Grid Design", systemImage: "grid") { GridItems(settings: settings, isPhoto: isPhoto) } }
        item(.nextGrid, "Next Grid Design")
        premium("Grid Line Set", "grid", isFree: isPhoto) {
            Picker("Grid Line Set", systemImage: "grid", selection: $settings.choices.overlayIndex) {
                ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(index) }
            }
        }
        premium("Add Grid Lines", isFree: isPhoto) { Menu("Add Grid Lines") { ForEach(Overlay.Kind.allCases, id: \.self) { kind in Button(kind.rawValue) { settings.addOverlay(kind) } } } }
        item(.ownLines, settings.isEditingLines ? "Finish Editing Lines" : "Edit Your Own Lines")
        premium("Crop Lines", isFree: isPhoto) { CropPicker(settings: settings) }
        item(.clientDisplay, client.isDisplaying ? "Hide Client Display" : "Show Client Display", "rectangle.on.rectangle")
        item(.shareWithClient, "Share with the Client…", "person.2")
        Menu("Appearance", systemImage: "circle.lefthalf.filled") { LookItems(looks: settings.looks) }
        Menu("Around the Picture", systemImage: "photo.artframe") { SurroundItems(looks: settings.looks, place: library.isOpen || desk.current != nil ? .photo : .shooting, hasTitle: false) }
        item(.nightMode, "Night Mode", "moon", isOn: night.isOn)
        if importer.isOpen {
            item(.inspector, importer.showsInspector ? "Hide Import Inspector" : "Show Import Inspector", "sidebar.right")
        } else if library.isOpen {
            item(.inspector, showsInfo ? "Hide Info" : "Show Info", ToolSymbol.info)
        } else {
            item(.inspector, settings.showsInspector ? "Hide Grid Line Inspector" : "Show Grid Line Inspector", "sidebar.right")
        }
        Divider()
    }

    // MARK: Camera

    @ViewBuilder private var camera: some View {
        item(.takePhoto, series.isRunning ? "Stop Series" : series.plan.isJustOnePhoto ? "Take Photo" : "Start Series", "camera")
        item(.takeWithoutFocus, "Take Photo Without Focusing")
        ForEach(settings.framingTools.filter { $0.command == .focusBeforeShot }) { tool($0) }
        item(.series, "Series…")
        item(.recordMovie, model.camera.isRecording ? "Stop Recording" : "Record Movie", model.camera.isRecording ? "stop.circle" : "record.circle")
        premium("Copy Movies to This Mac") { Toggle("Copy Movies to This Mac", isOn: $model.copiesMovies) }
        item(.recordLiveView, recorder.since == nil ? "Record Live View" : "Stop Recording Live View", "inset.filled.rectangle.badge.record")
        item(.wireless, "Connect over Wi-Fi…", "wifi")
        item(.phoneRemote, "Control from Phone or Tablet…", "av.remote")
        Divider()
        tool(model.zoomTool).disabled(!model.isConnected)
        item(.depth, "Depth of Field Preview", isOn: model.showsDepth)
        item(.focusControls, focus.isOpen ? "Hide Focus Controls" : "Show Focus Controls")
        item(.focusNearer, "Focus Nearer")
        item(.focusFarther, "Focus Farther")
        item(.neutral, "White Balance from Live View", "eyedropper")
        Divider()
        premium("On Set", "binoculars") { OnSetItems(onSet: onSet, voice: voice, keys: settings.keys, actions: actions) }
        Divider()
        choice(of: .mode)
        ForEach(CameraSetting.forDials, id: \.self, content: choice)
        item(.resetExposure, "Set Exposure to Auto")
        Divider()
        ForEach(CameraSetting.forTiles, id: \.self, content: choice)
        item(.cameraSettings, "All Camera Settings…")
        Divider()
        premium("Setups", "bookmark") { Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings, hasKeys: true) } }
        Divider()
        item(.nextCamera, "Show Next Camera", "arrow.triangle.2.circlepath.camera")
        item(.allCameras, "Take Photos with All Cameras", isOn: model.firesAll)
        Button("Read Shutter Count", action: model.readShutterCount).disabled(!model.canRequestShutterCount)
        Button("Copy Timing Report", action: model.copyReport)
        Button("Use Demo Camera") { model.startDemo() }.disabled(model.isConnected)
    }

    private func choice(of setting: CameraSetting) -> some View {
        let values = model.camera.choices[setting] ?? []
        return Picker(setting.title, selection: model.choice(of: setting)) {
            ForEach(values, id: \.self) { Text($0.name).tag(SettingValue?.some($0)) }
        }
        .disabled(values.isEmpty)
    }

    // MARK: Photo

    @ViewBuilder private var photo: some View {
        let actions = actions, shown = actions.shown, isGrid = actions.isGrid
        let marks = (shown.current?.id ?? (isGrid ? library.activeItem?.id : nil)).map { self.marks[$0] } ?? PhotoMarks()
        if library.isOpen { item(.openLarge, "Cull", "rectangle.inset.filled") } else { item(.newestPhoto, "Open Newest Photo", "photo") }
        item(.nextPhoto, "Next Photo", "arrow.right")
        item(.previousPhoto, "Previous Photo", "arrow.left")
        item(.nextGroup, "Next Group")
        item(.previousGroup, "Previous Group")
        item(.nextUnrated, "Next Unrated Photo")
        if library.isOpen {
            item(.backToLibrary, "Back to Library", "square.grid.2x2")
        } else {
            item(.layOver, "Lay Over Live View")
            item(.liveView, "Back to Live View", "camera.viewfinder")
        }
        Divider()
        Button("Zoom", systemImage: "plus.magnifyingglass") { shown.toggleZoom() }.disabled(!actions.isLarge)
        item(.compare, shown.isComparing ? "Stop Comparing" : "Compare", "rectangle.split.2x1")
        item(.keepOnly, "Keep This, Reject Others", "checkmark.rectangle.stack")
        Divider()
        item(.draw, shown.isDrawing ? "Stop Drawing" : "Draw on Photo", "pencil.tip.crop.circle")
        item(.showDrawings, "Show Drawings", isOn: showsDrawings)
        Divider()
        item(.adjust, "Adjust Exposure and Color", isOn: settings.choices.cull.showsAdjusting)
        item(.crop, "Crop", ToolSymbol.crop)
        item(.showOriginal, "Show Original", isOn: shown.showsOriginal)
        Divider()
        ForEach(settings.choices.markSets(in: library.isOpen ? .culling : .shooting), id: \.index) { index, set in
            Toggle(isOn: Binding(get: { shown.markSet == index }, set: { _ in shown.toggleMarking(index) })) {
                Label("Mark with \(set.name)", systemImage: set.symbol)
            }
            .disabled(shown.items.isEmpty)
        }
        item(.editMarkingButtons, "Edit Marking Buttons…", "slider.horizontal.below.rectangle")
        Divider()
        MarkPickers(marks: marks) { name, change in
            if isGrid { library.mark(name, change) } else { shown.mark(name, change) }
        }
        .disabled(!actions.hasPhoto)
        Divider()
        item(.sendToLightroom, "Send to Lightroom Classic", "photo.stack")
        item(.sendDescription, "Send Description to Lightroom Classic")
        item(.clientPreview, "Make Client Preview…", "person.and.background.dotted")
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
        CommandItem(command: .barcodes, title: "Name Sets from Barcodes", symbol: "barcode.viewfinder", isOn: codes.isOn, isLocked: isLocked, keys: keys, action: action)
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
            item(.onSet, "Show On Set")
            Divider()
            item(.watchSet, "Watch the Set", isOn: onSet.choices.watchesSet)
            item(.useReference, "Use Photo as Reference")
            item(.flipReference, "Flip Between Photo and Reference")
            Divider()
            Toggle("Look for Dust and Hair in New Photos", isOn: $onSet.choices.findsFlaws)
            item(.findFlaws, "Look for Flaws Now")
            Divider()
            Toggle("Follow Everyone in Group Shots", isOn: $onSet.choices.followsGroups)
            Divider()
            item(.voice, "Voice Control", isOn: voice.isOn)
            MicrophonePicker(voice: voice, microphones: voice.microphones)
            AnswerPicker(voice: voice, title: "Voice Control Answers With")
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


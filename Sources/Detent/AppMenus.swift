import Cameras
import LiveTools
import Shoots
import SwiftUI

/// Everything the app can do, in the menu bar. The same items are always there, and dim when
/// they do not apply.
struct AppMenus: Commands {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ObservedObject private var shoots: ShootBook
    @ObservedObject private var importer: ImportModel
    @ObservedObject private var marks: MarkBook
    @ObservedObject private var series: SeriesControl
    @ObservedObject private var focus: FocusControl
    @ObservedObject private var desk: PhotoDesk
    @ObservedObject private var library: LibraryModel
    @ObservedObject private var culled: PhotoDesk
    @ObservedObject private var choice: LibraryChoice
    @ObservedObject private var client: ClientReview
    private let onSet: OnSet
    private let voice: VoiceControl
    @ObservedObject private var night: NightMode
    @ObservedObject private var recorder: LiveRecorder

    @AppStorage("showsPhotoInfo", store: Storage.defaults) private var showsInfo = false
    @AppStorage(Pen.shows, store: Storage.defaults) private var showsDrawings = true
    @AppStorage("gridSize", store: Storage.defaults) private var gridSize = 190.0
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
        culled = model.library.desk
        choice = model.library.choice
        client = model.client
        (onSet, voice) = (model.onSet, model.voice)
        night = settings.night
        recorder = model.recorder
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Shoot…", systemImage: "folder.badge.plus") { shoots.isChoosing = true }
                .keyboardShortcut("n")
            Button("New Set…", systemImage: "plus.rectangle.on.folder") { model.isChoosingSet = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(shoots.current == nil)
            CodeReaderItem(codes: model.codes).disabled(shoots.current == nil)
            Divider()
            Button("Import Photos…", systemImage: "square.and.arrow.down") { importer.isOpen = true }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(importer.isOpen || shoots.isChoosing)
            Button("Import from Folder…", action: importer.chooseFolder).disabled(importer.phase == .copying || shoots.isChoosing)
            Button("Add Folder to Library…", systemImage: "folder.badge.plus") {
                library.isOpen = true
                library.addFolder()
            }
            .disabled(importer.isOpen)
            Button("Copy Photos to Folder…") { library.copyPhotos() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!library.isOpen || (!library.isCulling && choice.photos.isEmpty))
            Button("Save Search…") { library.isNamingSearch = true }.disabled(!library.isOpen || library.isCulling || !library.isFiltered)
            Divider()
            Button("Start Importing", action: importer.startOrAsk)
                .keyboardShortcut(.return)
                .disabled(!importer.isOpen || !importer.canStart)
            Button("Stop Importing", action: importer.stop)
                .keyboardShortcut(".")
                .disabled(importer.phase != .copying)
            Button("Cull Imported Photos", action: importer.cullImported).disabled(!importer.canCull)
        }
        CommandGroup(after: .newItem) {
            Button("Show in Finder", systemImage: "finder", action: model.showFolder)
                .keyboardShortcut("r", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("Find Photos…", systemImage: "magnifyingglass") {
                library.isOpen = true
                library.isSearching = true
            }
            .keyboardShortcut("f")
            .disabled(hasSheet || (library.isOpen && library.isCulling))
        }
        CommandGroup(replacing: .sidebar) {
            // The main window shows the first of these that is open: the import, the marking editor or the library.
            let isInEditor = !importer.isOpen && settings.editedMarkSet != nil
            let isInLibrary = !importer.isOpen && !isInEditor && library.isOpen && !library.isCulling
            Button((isInEditor ? showsMarkSets : showsShoots) || !(isInEditor || isInLibrary) ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.left") {
                if isInEditor { showsMarkSets.toggle() } else { showsShoots.toggle() }
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            .disabled(!isInEditor && !isInLibrary)
        }
        ToolbarCommands()
        CommandGroup(before: .toolbar) { view }
        CommandMenu("Camera") { camera }
        CommandMenu("Photo") { photo }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts", systemImage: "keyboard") { openWindow(id: "shortcuts") }
            Button("Activity Log", systemImage: "list.bullet.rectangle") { openWindow(id: "activity") }
        }
    }

    // MARK: View

    /// The screen must not change behind what is being filled in.
    private var hasSheet: Bool { importer.isOpen || shoots.isChoosing || model.isChoosingSet }

    @ViewBuilder private var view: some View {
        Button("Shoot", systemImage: "camera") { library.isOpen = false }.keyboardShortcut("1").disabled(hasSheet)
        Button("Library", systemImage: "photo.on.rectangle.angled") { library.isOpen = true }.keyboardShortcut("2").disabled(hasSheet)
        Divider()
        Group {
            Picker("Sort Library", systemImage: "arrow.up.arrow.down", selection: $library.order) {
                ForEach(LibraryModel.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Button("Larger Photos", systemImage: "plus.magnifyingglass") { gridSize = min(gridSize + 40, LibraryView.sizes.upperBound) }.keyboardShortcut("+")
            Button("Smaller Photos", systemImage: "minus.magnifyingglass") { gridSize = max(gridSize - 40, LibraryView.sizes.lowerBound) }.keyboardShortcut("-")
        }
        .disabled(!library.isOpen || library.isCulling)
        Toggle("Close-Ups", isOn: $settings.choices.cull.showsCloseUps).disabled(!library.isCulling && !importer.cull.isOpen)
        Divider()
        Picker("Layout", systemImage: "rectangle.split.2x1", selection: $settings.choices.layout.resettingSizes(of: settings)) {
            ForEach(PanelLayout.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Button("Reset Panel Sizes") { settings.choices.sizes = PanelSizes() }
        Divider()
        ForEach(settings.exposureTools + settings.framingTools.filter { $0.key != "U" }) { ToolItem(tool: $0) }
        Button(turnsPhoto ? "Turn Photo Left" : "Turn Live View Left", systemImage: "rotate.left") { turn(by: -90) }.keyboardShortcut("l").disabled(!canTurn)
        Button(turnsPhoto ? "Turn Photo Right" : "Turn Live View Right", systemImage: "rotate.right") { turn(by: 90) }.keyboardShortcut("r").disabled(!canTurn)
        Menu("Grid Design", systemImage: "grid") { GridItems(settings: settings, isPhoto: shown.current != nil) }
        Picker("Grid Line Set", systemImage: "grid", selection: $settings.choices.overlayIndex) {
            ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(index) }
        }
        Menu("Add Grid Lines") { ForEach(Overlay.Kind.allCases, id: \.self) { kind in Button(kind.rawValue) { settings.addOverlay(kind) } } }
        Button(settings.isEditingLines ? "Finish Editing Lines" : "Edit Your Own Lines") {
            if settings.isEditingLines { settings.stopEditingLines() } else { settings.editLines() }
        }
        .disabled(!model.hasFrame)
        CropPicker(settings: settings)
        Button(client.isDisplaying ? "Hide Client Display" : "Show Client Display", systemImage: "rectangle.on.rectangle") {
            client.display(!client.isDisplaying, open: openWindow)
        }
        .keyboardShortcut("d", modifiers: [.command, .shift])
        Button("Share with the Client…", systemImage: "person.2") { client.isOpen = true }
        Menu("Appearance", systemImage: "circle.lefthalf.filled") { LookItems(looks: settings.looks) }
        Menu("Around the Picture", systemImage: "photo.artframe") { SurroundItems(looks: settings.looks, place: library.isOpen || desk.current != nil ? .photo : .shooting, hasTitle: false) }
        Toggle("Night Mode", systemImage: "moon", isOn: $night.isOn).keyboardShortcut("n", modifiers: [.command, .option])
        if importer.isOpen {
            Button(importer.showsInspector ? "Hide Import Inspector" : "Show Import Inspector", systemImage: "sidebar.right") {
                importer.showsInspector.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        } else if library.isOpen {
            Button(showsInfo ? "Hide Photo Info" : "Show Photo Info", systemImage: "info.circle") { showsInfo.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(library.isCulling)
        } else {
            Button(settings.showsInspector ? "Hide Grid Line Inspector" : "Show Grid Line Inspector", systemImage: "sidebar.right") {
                settings.showsInspector.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        }
        Divider()
    }

    /// What is on screen is what turns.
    private var turnsPhoto: Bool { library.isOpen || desk.current != nil }
    private var canTurn: Bool { !importer.isOpen && (!library.isOpen || shown.current != nil || !choice.photos.isEmpty) }

    private func turn(by degrees: Int) {
        if library.isOpen, !library.isCulling { return library.turn(by: degrees) }
        if turnsPhoto { shown.turn(by: degrees) } else { settings.choices.turn = settings.choices.turn.turned(by: degrees) }
    }

    // MARK: Camera

    @ViewBuilder private var camera: some View {
        Button(series.isRunning ? "Stop Series" : series.plan.isJustOnePhoto ? "Take Photo" : "Start Series", systemImage: "camera") { model.pressShutter() }
            .disabled(!model.isConnected)
        Button("Take Photo Without Focusing") { model.takePhoto(autofocus: false) }.disabled(!model.isConnected)
        ForEach(settings.framingTools.filter { $0.key == "U" }) { ToolItem(tool: $0) }
        Button("Series…") { series.isOpen = true }.disabled(!model.isConnected)
        Button(model.camera.isRecording ? "Stop Recording" : "Record Movie", systemImage: model.camera.isRecording ? "stop.circle" : "record.circle",
               action: model.toggleMovie)
            .disabled(!model.canRecord)
        Toggle("Copy Movies to This Mac", isOn: $model.copiesMovies)
        Button(recorder.since == nil ? "Record Live View" : "Stop Recording Live View", systemImage: "rectangle.inset.badge.record", action: model.toggleLiveRecording)
            .disabled(recorder.since == nil && !model.hasFrame)
        Divider()
        ToolItem(tool: model.zoomTool).disabled(!model.isConnected)
        Toggle("Depth of Field Preview", isOn: Binding(get: { model.showsDepth }, set: { _ in model.toggleDepth() })).disabled(model.depthTool == nil)
        Button(focus.isOpen ? "Hide Focus Controls" : "Show Focus Controls") { focus.isOpen.toggle() }.disabled(!focus.canMove)
        Button("Focus Nearer") { focus.move(-1) }.disabled(!focus.canMove)
        Button("Focus Farther") { focus.move(1) }.disabled(!focus.canMove)
        Button("White Balance from Live View", systemImage: "eyedropper", action: model.neutral.begin).disabled(!model.hasFrame)
        Divider()
        OnSetItems(model: model, library: library, onSet: onSet, voice: voice)
        Divider()
        choice(of: .mode)
        ForEach(CameraSetting.forDials, id: \.self, content: choice)
        Button("Set Exposure to Auto", action: model.resetExposure).disabled(!CameraStatus.exposure.contains(where: model.camera.canBeAuto))
        Divider()
        ForEach(CameraSetting.forTiles, id: \.self, content: choice)
        Button("All Camera Settings…") { model.showsCameraSettings = true }.disabled(!model.isConnected)
        Divider()
        Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings, hasKeys: true) }
        Divider()
        Button("Show Next Camera", systemImage: "arrow.triangle.2.circlepath.camera", action: model.showNextCamera)
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(!model.canSwitchCamera || model.others.isEmpty)
        Toggle("Take Photos with All Cameras", isOn: $model.firesAll).disabled(model.others.isEmpty)
        Button("Read Shutter Count", action: model.readShutterCount).disabled(!model.canRequestShutterCount)
        Button("Copy Timing Report", action: model.copyReport)
        Button("Use Demo Camera", action: model.startDemo).disabled(model.isConnected)
    }

    private func choice(of setting: CameraSetting) -> some View {
        let values = model.camera.choices[setting] ?? []
        return Picker(setting.title, selection: model.choice(of: setting)) {
            ForEach(values, id: \.self) { Text($0.name).tag(SettingValue?.some($0)) }
        }
        .disabled(values.isEmpty)
    }

    // MARK: Photo

    /// The photos on screen, in the library or beside the live view.
    private var shown: PhotoDesk { library.isOpen ? library.desk : desk }

    /// The caption and keywords that the Mac wrote or someone corrected.
    private func describe(_ items: [CullItem]) {
        let count = model.describe(items.map(\.record))
        if count == 0 { model.report("These photos are not described yet. The Mac does that in the library when nothing else is going on.") } else if shown.current != nil { shown.say("Description sent to Lightroom", canUndo: false) }
    }

    /// Compares the next shot with the photo on screen.
    private func layOver() {
        guard let item = desk.current else { return }
        Task {
            do {
                guard let image = await item.image(maxPixels: 2400) else { throw CocoaError(.fileReadCorruptFile) }
                try settings.overlay(image, title: item.name)
                desk.close()
            } catch {
                model.report("The photo could not be used. \(error.localizedDescription)")
            }
        }
    }

    @ViewBuilder private var photo: some View {
        let isLarge = shown.current != nil, isGrid = library.isOpen && !library.isCulling
        let marks = (shown.current?.id ?? (isGrid ? library.activeItem?.id : nil)).map { self.marks[$0] } ?? PhotoMarks()
        if library.isOpen {
            Button("Cull", systemImage: "rectangle.inset.filled") { library.cull() }.disabled(!isGrid || library.count == 0)
        } else {
            Button("Open Newest Photo", systemImage: "photo") { desk.show(at: 0) }.disabled(desk.items.isEmpty)
        }
        Button("Next Photo", systemImage: "arrow.right") { shown.next(1) }.disabled(!isLarge)
        Button("Previous Photo", systemImage: "arrow.left") { shown.next(-1) }.disabled(!isLarge)
        Button("Next Group") { shown.nextGroup(1) }.disabled(!isLarge)
        Button("Previous Group") { shown.nextGroup(-1) }.disabled(!isLarge)
        Button("Next Unrated Photo") { shown.nextUnrated() }.disabled(!isLarge)
        if library.isOpen {
            Button("Back to Library", systemImage: "square.grid.2x2", action: library.stopCulling).disabled(isGrid)
        } else {
            Button("Lay Over Live View", action: layOver).disabled(!isLarge)
            Button("Back to Live View", systemImage: "camera.viewfinder", action: desk.close).disabled(!isLarge)
        }
        Divider()
        Button("Zoom", systemImage: "plus.magnifyingglass") { shown.toggleZoom() }.disabled(!isLarge)
        Button(shown.isComparing ? "Stop Comparing" : "Compare", systemImage: "rectangle.split.2x1") { shown.toggleCompare() }.disabled(!isLarge)
        Button("Keep This, Reject Others", systemImage: "checkmark.rectangle.stack") { shown.keepOnly() }.disabled(!isLarge)
        Divider()
        Button(shown.isDrawing ? "Stop Drawing" : "Draw on Photo", systemImage: "pencil.tip.crop.circle", action: shown.toggleDrawing).disabled(!isLarge)
        Toggle("Show Drawings", isOn: $showsDrawings)
        Divider()
        ForEach(settings.choices.markSets(in: library.isOpen ? .culling : .shooting), id: \.index) { index, set in
            Toggle(isOn: Binding(get: { shown.markSet == index }, set: { _ in shown.toggleMarking(index) })) {
                Label("Mark with \(set.name)", systemImage: set.symbol)
            }
            .disabled(shown.items.isEmpty)
        }
        Button("Edit Marking Buttons…", systemImage: "slider.horizontal.below.rectangle") { settings.editedMarkSet = shown.markSet ?? 0 }
            .disabled(settings.editedMarkSet != nil || importer.isOpen)
        Divider()
        MarkPickers(marks: marks) { name, change in
            if isGrid { library.mark(name, change) } else { shown.mark(name, change) }
        }
        .disabled(!isLarge && (!isGrid || library.selection.isEmpty))
        Divider()
        Button("Send to Lightroom Classic", systemImage: "photo.stack") {
            if isGrid { library.run(.lightroom) } else { shown.run(.lightroom) }
        }
        .disabled(!isLarge && (!isGrid || library.selection.isEmpty))
        Button("Send Description to Lightroom Classic") { describe(isGrid ? library.selectedItems : [shown.current].compactMap { $0 }) }
            .disabled(!isLarge && (!isGrid || library.selection.isEmpty))
        Button("Make Client Preview…", systemImage: "person.and.background.dotted") { model.previewed = shown.current ?? library.activeItem }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(hasSheet || shown.isOnCard || (!isLarge && (!isGrid || library.activeItem == nil)))
        OpenWithMenu(records: isGrid ? library.selectedItems.map(\.record) : [shown.current?.record].compactMap { $0 })
        Divider()
        Menu("Assistants for Photos") { PhotoAssistants(settings: settings, desk: importer.cull.isOpen ? importer.cull.desk : shown) }
        Menu("Culling Options") { CullOptions(settings: settings) }
    }
}

private struct CodeReaderItem: View {
    @ObservedObject var codes: CodeReader

    var body: some View {
        Toggle(isOn: $codes.isOn) { Label("Name Sets from Barcodes", systemImage: "barcode.viewfinder") }
    }
}

private struct OnSetItems: View {
    let model: ShootingModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl

    var body: some View {
        Menu("On Set", systemImage: "binoculars") {
            Button("Show On Set") { library.isOpen = false; onSet.isOpen = true }.keyboardShortcut("o", modifiers: [.command, .shift])
            Divider()
            Toggle("Watch the Set", isOn: $onSet.choices.watchesSet)
            Button("Use Photo as Reference") { onSet.useShown() }.disabled(library.isOpen)
            Divider()
            Toggle("Look for Dust and Hair in New Photos", isOn: $onSet.choices.findsFlaws)
            Button("Look for Flaws Now", action: onSet.findFlaws).keyboardShortcut("l", modifiers: [.command, .option]).disabled(library.isOpen)
            Divider()
            Toggle("Follow Everyone in Group Shots", isOn: $onSet.choices.followsGroups)
            Divider()
            Toggle("Voice Control", isOn: Binding(get: { voice.isOn }, set: { $0 ? voice.start() : voice.stop() }))
                .keyboardShortcut("v", modifiers: [.command, .shift]).disabled(!VoiceControl.isAvailable)
        }
    }
}

private struct ToolItem: View {
    let tool: ShootingTool

    var body: some View {
        Toggle(isOn: Binding(get: { tool.isOn }, set: { _ in tool.toggle() })) { Label(tool.name, systemImage: tool.symbol) }
    }
}

@MainActor
extension Binding<PanelLayout> {
    /// A strip's height makes no sense as a column's width, so sizes start afresh.
    func resettingSizes(of settings: ScreenSettings) -> Binding<PanelLayout> {
        Binding(get: { wrappedValue }, set: { new in
            if wrappedValue.controlsBelow != new.controlsBelow { settings.choices.sizes = PanelSizes() }
            wrappedValue = new
        })
    }
}

/// The keys that work without Command, which menus cannot show without also taking them
/// away from text fields.
struct ShortcutList: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        Form {
            Section("Shooting") {
                row("Take a photo", "Space")
                row("Take a photo without focusing", "Shift", "Space")
                row("Take a burst, in a continuous drive mode", "Hold Space")
                row("Series: bracket, stack, interval, Bulb", "Q")
                row("Stop a series", "Esc")
                row("Color, quality, metering and drive", "X")
                row("Choose the shooting mode", "1", "to", "8")
                row("Choose a setting", "S", "A", "I", "C", "W", "D")
                row("Change the chosen setting", "Arrow keys")
                row("Type a value for it", "Return")
                row("Next set", "N")
                row("Bring back a saved setup", "Option", "1", "to", "9")
            }
            Section("On Set") {
                row("What is watched, and the microphone", "⇧⌘O")
                row("Look for dust and hair now", "⌥⌘L")
                row("Next or previous place, while looking", "Left", "Right")
                row("It belongs there", "Delete")
                row("Photo and reference, back and forth", "\\")
                row("Voice control", "⇧⌘V")
            }
            Section("Looking at Photos") {
                row("Next or previous photo", "Arrow keys")
                row("Pick, reject, or clear all marks", "P", "X", "U")
                row("Stars, or none", "1", "to", "5", "0")
                row("Keep this one, reject the rest of its group", "K")
                row("Compare side by side", "C")
                row("Zoom in, and back", "Z")
                row("Draw on the photo", "D")
                row("Show or hide drawings", "Shift", "D")
                assistantRows
                ForEach(settings.choices.markSets, id: \.key) { set in
                    row("Mark with \(set.name)", set.key)
                    row("Its zones", set.buttons.map(\.key))
                }
                row("Back to live view", "Esc")
            }
            Section("Library and Culling") {
                row("Shooting, or the library", "⌘1", "⌘2")
                row("Find photos", "⌘F")
                row("Open the photo large", "Return")
                row("Next or previous photo", "Left", "Right")
                row("Next or previous group", "Up", "Down")
                row("First or last photo", "Home", "End")
                row("Next unrated photo", "N")
                row("Pick, reject, or clear all marks", "P", "X", "U")
                row("Stars, or none", "1", "to", "5", "0")
                row("Color label", "6", "to", "9")
                row("Keep this one, reject the rest of its group", "K")
                row("Zoom in, and back", "Space")
                row("Compare side by side", "C")
                row("Next photo of those side by side", "Tab")
                row("Close-ups of faces", "F")
                row("Draw on the photo", "D")
                row("Show or hide drawings", "Shift", "D")
                assistantRows
                row("Undo", "⌘Z")
                row("Back to all photos", "Esc")
            }
            Section("Live View") {
                row("All assistants", "T")
                row("Zoom in to check focus", "Z")
                ForEach(settings.exposureTools + settings.framingTools) { row($0.name, $0.key) }
                row("Turn left or right", "⌘L", "⌘R")
                row("Your own lines", "L")
                row("Focus controls", "K")
                row("Focus nearer or farther", ",", ".")
                row("In large steps", "Shift", ",", ".")
                row("Second display for the client", "⇧⌘D")
                row("Customize the grid lines", "⌥⌘I")
            }
            Section("Importing") {
                row("Choose a shoot", "Up", "Down")
                row("Select it for import", "Space")
                row("Name it", "N")
                row("Look at its photos and judge them, and back", "V")
                row("Next or previous photo, after a click on one", "Left", "Right")
                row("Leave the selected photos out, or take them in", "Space")
                row("Change the break between shoots", "Left", "Right")
                row("Join or separate the day", "D")
                row("Judge the imported photos, also while more are copied", "C")
                row("Import", "Return")
                row("Import while typing a name", "⌘↩")
                row("Stop importing", "⌘.")
                row("Back to shooting", "Esc")
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 640)
    }

    /// The same beside the live view and in the library.
    @ViewBuilder private var assistantRows: some View {
        row("Histogram, and the color under the pointer", "H")
        row("Blown highlights in red", "E")
        row("Blocked shadows in blue", "J")
        row("Focus points", "Y")
        row("Grid lines on the photo", "Shift", "G")
        row("What the camera wrote", "I")
        row("Turn the photo left or right", "⌘L", "⌘R")
    }

    private func row(_ name: String, _ keys: String...) -> some View { row(name, keys) }

    private func row(_ name: String, _ keys: [String]) -> some View {
        LabeledContent(name) {
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    if key == "to" { Text(key).foregroundStyle(.secondary) } else { KeyCap(key: key) }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(keys.joined(separator: " "))
        }
    }
}

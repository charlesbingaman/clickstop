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
    @ObservedObject private var client: ClientReview

    @Environment(\.openWindow) private var openWindow

    init(model: ShootingModel, settings: ScreenSettings) {
        self.model = model
        self.settings = settings
        shoots = model.shoots
        importer = model.importer
        marks = model.marks
        series = model.series
        focus = model.focus
        client = model.client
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
            Button("Start Importing", action: importer.start)
                .keyboardShortcut(.return)
                .disabled(!importer.isOpen || !importer.canStart)
            Button("Stop Importing", action: importer.stop)
                .keyboardShortcut(".")
                .disabled(importer.phase != .copying)
        }
        CommandGroup(after: .newItem) {
            Button("Show in Finder", systemImage: "finder", action: model.showFolder)
                .keyboardShortcut("r", modifiers: [.command, .shift])
        }
        ToolbarCommands()
        CommandGroup(before: .toolbar) { view }
        CommandMenu("Camera") { camera }
        CommandMenu("Photo") { photo }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts", systemImage: "keyboard") { openWindow(id: "shortcuts") }
        }
    }

    // MARK: View

    @ViewBuilder private var view: some View {
        Picker("Layout", systemImage: "rectangle.split.2x1", selection: $settings.choices.layout.resettingSizes(of: settings)) {
            ForEach(PanelLayout.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Button("Reset Panel Sizes") { settings.choices.sizes = PanelSizes() }
        Divider()
        ForEach(settings.exposureTools + settings.framingTools.filter { $0.key != "U" }) { ToolItem(tool: $0) }
        Picker("Overlay Set", systemImage: "grid", selection: $settings.choices.overlayIndex) {
            ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(index) }
        }
        Menu("Add Overlay") { ForEach(Overlay.Kind.allCases, id: \.self) { kind in Button(kind.rawValue) { settings.addOverlay(kind) } } }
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
        if importer.isOpen {
            Button(importer.showsInspector ? "Hide Import Inspector" : "Show Import Inspector", systemImage: "sidebar.right") {
                importer.showsInspector.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        } else {
            Button(settings.showsInspector ? "Hide Overlay Inspector" : "Show Overlay Inspector", systemImage: "sidebar.right") {
                settings.showsInspector.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        }
        Divider()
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
        Divider()
        ToolItem(tool: model.zoomTool).disabled(!model.isConnected)
        Button(focus.isOpen ? "Hide Focus Controls" : "Show Focus Controls") { focus.isOpen.toggle() }.disabled(!focus.canMove)
        Button("Focus Nearer") { focus.move(-1) }.disabled(!focus.canMove)
        Button("Focus Farther") { focus.move(1) }.disabled(!focus.canMove)
        Button("White Balance from Live View", systemImage: "eyedropper", action: model.neutral.begin).disabled(!model.hasFrame)
        Divider()
        choice(of: .mode)
        ForEach(CameraSetting.forDials, id: \.self, content: choice)
        Divider()
        Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings, hasKeys: true) }
        Divider()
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

    @ViewBuilder private var photo: some View {
        let marks = model.reviewed.map { self.marks[$0] } ?? PhotoMarks()
        Button("Open Newest Photo", systemImage: "photo") { model.photos.first.map(model.review) }.disabled(model.photos.isEmpty)
        Button("Next Photo", systemImage: "arrow.right") { model.reviewNext(1) }.disabled(model.reviewed == nil)
        Button("Previous Photo", systemImage: "arrow.left") { model.reviewNext(-1) }.disabled(model.reviewed == nil)
        Button("Lay Over Live View") {
            guard let photo = model.reviewed, let image = model.reviewImage else { return }
            do { try settings.overlay(image, title: photo.name) } catch { model.report("The photo could not be used. \(error.localizedDescription)") }
            model.closeReview()
        }
        .disabled(model.reviewed == nil)
        Button("Back to Live View", systemImage: "camera.viewfinder", action: model.closeReview).disabled(model.reviewed == nil)
        Divider()
        ForEach(Array(settings.choices.markSets.enumerated()), id: \.offset) { index, set in
            Toggle(isOn: Binding(get: { model.markSet == index }, set: { _ in model.toggleMarking(index) })) {
                Label("Mark with \(set.name)", systemImage: set.symbol)
            }
            .disabled(model.photos.isEmpty)
        }
        Divider()
        Group {
            Picker("Flag", selection: Binding(get: { marks.flag }, set: { flag in model.mark { $0.flag = flag } })) {
                Text("Pick").tag(PhotoMarks.Flag?.some(.pick))
                Text("Reject").tag(PhotoMarks.Flag?.some(.reject))
                Text("None").tag(PhotoMarks.Flag?.none)
            }
            Picker("Rating", selection: Binding(get: { marks.stars }, set: { stars in model.mark { $0.stars = stars } })) {
                Text("None").tag(0)
                ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
            }
            Picker("Color Label", selection: Binding(get: { marks.color }, set: { color in model.mark { $0.color = color } })) {
                ForEach(PhotoMarks.Color.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(PhotoMarks.Color?.some($0)) }
                Text("None").tag(PhotoMarks.Color?.none)
            }
        }
        .disabled(model.reviewed == nil)
    }
}

private struct CodeReaderItem: View {
    @ObservedObject var codes: CodeReader

    var body: some View {
        Toggle(isOn: $codes.isOn) { Label("Name Sets from Barcodes", systemImage: "barcode.viewfinder") }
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
            Section("Looking at Photos") {
                row("Next or previous photo", "Arrow keys")
                ForEach(settings.choices.markSets, id: \.key) { set in
                    row("Mark with \(set.name)", set.key)
                    row("Its four buttons", set.buttons.map(\.key))
                }
                row("Back to live view", "Esc")
            }
            Section("Live View") {
                row("All assistants", "T")
                row("Zoom in to check focus", "Z")
                ForEach(settings.exposureTools + settings.framingTools) { row($0.name, $0.key) }
                row("Your own lines", "L")
                row("Focus controls", "K")
                row("Focus nearer or farther", ",", ".")
                row("In large steps", "Shift", ",", ".")
                row("Second display for the client", "⇧⌘D")
                row("Customize the overlays", "⌥⌘I")
            }
            Section("Importing") {
                row("Choose a shoot", "Up", "Down")
                row("Select it for import", "Space")
                row("Name it", "N")
                row("Look at its photos, and back", "V")
                row("Next or previous photo, after a click on one", "Left", "Right")
                row("Leave the selected photos out, or take them in", "Space")
                row("Change the break between shoots", "Left", "Right")
                row("Join or separate the day", "D")
                row("Import", "Return")
                row("Import while typing a name", "⌘↩")
                row("Stop importing", "⌘.")
                row("Back to shooting", "Esc")
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 640)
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

import AppKit
import Cameras
import Combine
import LiveTools
import Shortcuts
import SwiftUI

/// Puts the panels around the live view: that comes first, then the photos, the controls, and the bar beside each of them. The
/// live view stays the same view in every layout, so it goes on without a break when the camera is turned.
private struct PanelStack: Layout {
    let layout: PanelLayout
    let sizes: PanelSizes

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1100, height: 700))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = PanelFrames(layout, sizes, in: bounds, gap: Theme.gap)
        for (view, frame) in zip(subviews, [frames.picture, frames.photos, frames.controls, frames.photosEdge, frames.controlsEdge]) {
            view.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
        }
    }
}

/// The shooting screen: live view in the middle, photos and camera controls around it.
struct ShootingView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor
    @ObservedObject private var shoots: ShootBook
    @ObservedObject private var lightroom: LightroomLink
    @ObservedObject private var importer: ImportModel
    @ObservedObject private var library: LibraryModel
    @ObservedObject private var desk: PhotoDesk
    @ObservedObject private var series: SeriesControl
    @ObservedObject private var focus: FocusControl
    @ObservedObject private var client: ClientReview
    @ObservedObject private var copies: SecondCopies
    @ObservedObject private var space: DriveSpace

    @ViewState private var active = CameraSetting.shutterSpeed
    @ViewState private var typing: CameraSetting?
    /// Where each dial is, so that scrolling changes the one under the pointer.
    @ViewState private var dialFrames: [CameraSetting: CGRect] = [:]
    @ViewState private var showsCamera = false
    /// The setting whose values are open in a grid.
    @ViewState private var showsNight = false
    @ViewState private var openTile: CameraSetting?
    /// Going from flaw to flaw, which has its buttons in the column beside the photo.
    @ViewState private var isTouring = false
    /// Asked for its place when something happens there, because a reported one can be out of date.
    @ViewState private var viewerPlace = PlaceFinder.Place()
    @ViewState private var controlsPlace = PlaceFinder.Place()
    private var viewerFrame: CGRect { viewerPlace.frame }
    @ViewState private var reader = KeyReader()
    /// The key that holds the shutter down for a burst.
    @ViewState private var held: UInt16?
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openWindow) private var openWindow
    /// A sheet that opens together with its window never gets the cursor, so the first one waits a moment.
    @ViewState private var hasWindow = false

    init(model: ShootingModel, settings: ScreenSettings, input: InputMonitor) {
        self.model = model
        self.settings = settings
        self.input = input
        shoots = model.shoots
        lightroom = model.lightroom
        importer = model.importer
        library = model.library
        desk = model.desk
        series = model.series
        focus = model.focus
        client = model.client
        copies = model.copies
        space = model.space
    }

    /// How many characters fit beside the toolbar, below the name of the shoot.
    @ViewState private var titleRoom = 24
    /// The camera's name leaves the toolbar first, so that no button has to.
    @ViewState private var isNarrow = false

    /// The set and the next photo. The end of the name is what changes from photo to photo, so a narrow window cuts its start.
    static func subtitle(set: String, next: String, room: Int) -> String {
        func cut(_ text: String, to length: Int) -> String { text.count > length ? String(text.prefix(length - 1)) + "…" : text }
        let label = "Next: ", shortest = min(next.count, 10)
        let forSet = room - label.count - shortest - 2
        let set = forSet < 4 ? "" : cut(set, to: forSet)
        let left = max(room - label.count - (set.isEmpty ? 0 : set.count + 2), shortest)
        return (set.isEmpty ? "" : set + "  ") + label + (next.count > left ? "…" + next.suffix(left - 1) : next)
    }

    /// As the panels are now.
    private var layout: PanelLayout {
        model.isUpright && settings.choices.movesPhotosAside ? settings.choices.layout.upright : settings.choices.layout
    }

    private var dials: [CameraSetting] { CameraSetting.dials(settings.choices.dials, for: model.camera) }

    /// While a photo is open, what there is to know about it takes the place of the dials. The shutter button stays.
    private var showsPhotoColumn: Bool { desk.current != nil && (isTouring || PhotoColumn.isShown(settings.choices.cull, hasCloseUps: false)) }

    private var isFlexible: Bool { model.value(of: .mode)?.name == "Fv" }

    var body: some View {
        ZStack {
            if importer.isOpen {
                ImportView(importer: importer, settings: settings, input: input).onDisappear(perform: listen)
            } else if settings.editedMarkSet != nil {
                MarkEditor(model: model, settings: settings, input: input).onDisappear(perform: listen)
            } else if library.isOpen {
                LibraryView(model: model, library: library, settings: settings, choice: library.choice, input: input).onDisappear(perform: listen)
            } else {
                panels
                    .padding(Theme.gap)
                    .modifier(ShootTitle(voice: model.voice, title: shoots.current?.title ?? "No Shoot",
                                         subtitle: Self.subtitle(set: shoots.current?.setTitle ?? "", next: model.nextName, room: titleRoom), room: titleRoom))
                    .toolbar(id: "shooting") { toolbar }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // In steps, so that it does not draw everything anew for each point. Up to 1200 the title gets no wider, and then by half
        // as much as the window, because the modes stay in the middle.
        .onGeometryChange(for: Int.self) { 24 + max(Int($0.size.width - 1200) / 22, 0) * 2 } action: { titleRoom = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 1140 } action: { isNarrow = $0 }
        .background(Theme.ground)
        .inked()
        .background(WindowFinder {
            input.window = $0
            if let window = $0 { client.close(with: window) }
        })
        // Around everything that stays: on the panels, a change of their layout sent the window's layout round in circles.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .inspector(isPresented: showsInspector) {
            // Outside the view that has this color already, and without it the headings are dim.
            OverlayInspector(model: model, settings: settings).inked().matchedPane(Theme.panel).inspectorColumnWidth(min: 280, ideal: 310, max: 400)
        }
        .plainToolbar()
        .modifier(SetupNaming(model: model, settings: settings))
        .sheet(isPresented: Binding(get: { shoots.isChoosing && hasWindow }, set: { shoots.isChoosing = $0 })) { NewShootView(model: model) }
        .sheet(item: $model.previewed) { ClientPreviewSheet(item: $0, loader: desk.loader, folder: model.previewFolder(of: $0.id)) }
        .task {
            while input.window?.isVisible != true, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
            try? await Task.sleep(for: .milliseconds(300))
            hasWindow = true
        }
        .onAppear {
            useUndo(undoManager)
            let actions = AppActions(model: model, settings: settings, openWindow: openWindow)
            input.run = { actions.run($0) }
            input.interrupts = { [weak model = model] in model?.voice.interrupt() == true }
            settings.help.openWindow = openWindow
            desk.follow(settings.choices.cull)
            listen()
        }
        .onDisappear { input.stop() }
        .onChange(of: undoManager) { _, manager in useUndo(manager) }
        .onChange(of: settings.choices.cull) { _, cull in desk.follow(cull) }
        .onChange(of: settings.choices.tools) { _, tools in model.tools = tools }
        // The keys and the scroll wheel then go to what is changed most on Fv.
        .onChange(of: isFlexible) { _, isFlexible in if isFlexible { active = .exposureCompensation } }
        .onChange(of: settings.choices.turn) { model.rotate(by: settings.choices) }
        .onChange(of: settings.choices.rotatesWithCamera) { model.rotate(by: settings.choices) }
        .onChange(of: desk.current == nil) { model.arrange() }
        .onChange(of: settings.choices.usesAutofocus) { _, uses in model.usesAutofocus = uses }
        .dressed(settings.looks, in: library.isOpen || importer.isOpen ? .library : .shooting)
        // Last, so that the toolbar and what it opens know them too.
        .environment(\.keys, settings.keys)
    }

    /// Grid lines belong to the live view. The library and the marking editor bring inspectors of their own.
    private var showsInspector: Binding<Bool> {
        let isHere = !importer.isOpen && !library.isOpen && settings.editedMarkSet == nil
        return Binding(get: { settings.showsInspector && isHere }, set: { if isHere { settings.showsInspector = $0 } })
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some CustomizableToolbarContent {
        placeItems
        ToolbarItem(id: "mode", placement: .principal) { ModePicker(model: model) }
        // Keeps the last two at the window's right edge.
        if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }
        ToolbarItem(id: "client", placement: .primaryAction) {
            Button("Client", systemImage: "person.2") { client.isOpen.toggle() }
                .help("Show photos on a second display, or on the client's phone or tablet")
                .matchedPopover(isPresented: $client.isOpen, arrowEdge: .bottom) { ClientPanel(model: model, client: client) }
        }
        ToolbarItem(id: "setups", placement: .primaryAction) {
            Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings) }
                .help("Bring back saved camera settings, grid lines, layout and how files are kept")
        }
        ToolbarItem(id: "camera", placement: .primaryAction) {
            Button { showsCamera = true } label: {
                Label(cameraTitle, systemImage: model.hasLowBattery ? "battery.25percent" : needsAttention ? "exclamationmark.triangle" : "camera")
                    .labelStyle(CameraLabelStyle(isShort: isNarrow))
                    .monospacedDigit()
            }
            .help(isNarrow ? "\(cameraTitle). The camera, its connection and Lightroom Classic" : "The camera, its connection and Lightroom Classic")
            .accessibilityValue(model.hasLowBattery ? "Battery low" : needsAttention ? "Needs attention" : "")
            .matchedPopover(isPresented: $showsCamera, arrowEdge: .bottom) { CameraDetails(model: model, lightroom: lightroom, copies: copies, space: space, importer: importer, sends: sends) }
        }
        ToolbarItem(id: "image", placement: .primaryAction) {
            Button("Camera Settings", systemImage: "camera.aperture") { model.showsCameraSettings.toggle() }
                // This symbol is partly see-through on its own, and would look switched off beside the others.
                .symbolRenderingMode(.monochrome)
                .tip("RAW and JPEG, color, drive, focus and all other camera settings", .cameraSettings)
                .matchedPopover(isPresented: $model.showsCameraSettings, arrowEdge: .bottom) {
                    CameraSettingsPanel(model: model, neutral: model.neutral) { model.showsCameraSettings = false }
                }
        }
        ToolbarItem(id: "series", placement: .primaryAction) {
            Button("Series", systemImage: "square.stack") { series.isOpen.toggle() }
                .tip("Bracketing, focus stacking, interval, timer and Bulb", .series)
                .matchedPopover(isPresented: $series.isOpen, arrowEdge: .bottom) { SeriesPanel(model: model, series: series) }
        }
        helpItems
    }

    /// What helps while shooting. Apart from the others, because a toolbar takes at most ten items at a time.
    @ToolbarContentBuilder private var helpItems: some CustomizableToolbarContent {
        ToolbarItem(id: "onSet", placement: .primaryAction) { OnSetButton(model: model, onSet: model.onSet, voice: model.voice) }
    }

    @ToolbarContentBuilder private var placeItems: some CustomizableToolbarContent {
        MarkItem()
        ToolbarItem(id: "shoot", placement: .navigation) {
            LeadingButton("Shoot and Sets", systemImage: "folder") { model.isChoosingSet = true }
                .tip("Change the set or start a new shoot", .changeSet)
                .matchedPopover(isPresented: $model.isChoosingSet, arrowEdge: .bottom) {
                    ShootMenu(model: model, shoots: shoots, lightroom: lightroom, codes: model.codes)
                }
        }
        .customizationBehavior(.disabled)
        // At the same places in the library, so nothing can go before them.
        PlaceItem(library: library)
        ToolbarItem(id: "import", placement: .navigation) { ImportButton(importer: importer) }.customizationBehavior(.disabled)
        // Few need it, so it waits in View > Customize Toolbar.
        ToolbarItem(id: "night", placement: .primaryAction) {
            Button("Night Mode", systemImage: "moon") { showsNight.toggle() }
                .tip("Darken and redden the display", .nightMode)
                .matchedPopover(isPresented: $showsNight, arrowEdge: .bottom) { NightPanel(night: settings.night) }
        }
        .defaultCustomization(.hidden)
    }

    private var sends: Bool { shoots.current?.sendsToLightroom == true }

    /// What the photographer should know about, but not be interrupted for. A slower cable works, so it is only named in the
    /// details. Photos that wait for Lightroom to be opened are fine too.
    private var needsAttention: Bool {
        model.hasLowBattery || space.rooms.contains { $0.level > .plenty } || copies.isAway || copies.fault != nil || (sends && ![.ready, .closed, .starting].contains(lightroom.state) && lightroom.waiting > 0)
    }

    private var cameraTitle: String {
        guard let name = model.cameraName else { return "No Camera" }
        let short = name.replacingOccurrences(of: "Canon ", with: "")
        return model.camera.photosLeft.map { "\(short), \($0) left" } ?? short
    }

    // MARK: Panels

    private var panels: some View {
        PanelStack(layout: layout, sizes: settings.choices.sizes) {
            viewer
            fading(photos, with: layout.photos == .bottom)
            fading(controls, with: layout.controls == .bottom)
            PanelEdge(settings: settings, panel: .photos, layout: layout)
            PanelEdge(settings: settings, panel: .controls, layout: layout)
        }
    }

    /// A panel that goes from below the picture to its side fades from one place to the other. The picture has its new place at once.
    private func fading(_ panel: some View, with isBelow: Bool) -> some View {
        panel.id(isBelow).transition(.opacity).animation(.easeOut(duration: 0.2), value: isBelow)
    }

    private var viewer: some View {
        Viewer(model: model, settings: settings)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PlaceFinder(place: viewerPlace))
            .tourSpot(.picture)
    }

    private var photos: some View {
        PhotoStrip(model: model, desk: desk, settings: settings, shoots: shoots, isVertical: layout.photos != .bottom,
                   size: settings.choices.sizes.size(.photos, in: layout))
            .tourSpot(.strip)
    }

    private var controls: some View {
        let isRow = layout.controls == .bottom
        let arrangement = isRow ? AnyLayout(HStackLayout(spacing: Theme.gap)) : AnyLayout(VStackLayout(spacing: Theme.gap))
        return GeometryReader { area in
            let row = isRow ? controlRow(width: area.size.width) : nil
            arrangement {
                if showsPhotoColumn {
                    PhotoColumn(desk: desk, settings: settings, hasCloseUps: false, onSet: model.onSet, isRow: isRow).frame(maxWidth: .infinity, maxHeight: .infinity).besidePhoto()
                } else {
                    ForEach(dials, id: \.self) { setting in
                        ExposureDial(model: model, setting: setting, isActive: active == setting, typing: $typing, customize: customize) {
                            active = setting
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dialFrames[setting] = $0 }
                        .tourSpot(.dials)
                    }
                    if !settings.choices.tiles.isEmpty { CameraTiles(model: model, settings: settings.choices.tiles, open: $openTile, row: row, count: shownCount(area.size), customize: customize).tourSpot(.tiles) }
                }
                ShutterPanel(model: model, series: series, settings: settings, row: row, fits: shownCount(area.size), side: layout.controls, canCustomize: !showsPhotoColumn)
                    .tourSpot(.shutter)
                    .frame(width: row?.shutter, height: isRow ? nil : 164)
            }
            .frame(width: area.size.width, height: area.size.height)
        }
        .background(PlaceFinder(place: controlsPlace))
        .onReceive(model.onSet.$stop.map { $0 != nil }.removeDuplicates()) { isTouring = $0 }
        .onChange(of: showsPhotoColumn) { _, shows in
            // What was open on a dial or a button would take the keys without being seen.
            if shows { (typing, openTile, settings.isChoosingControls) = (nil, nil, false) }
        }
    }

    private func customize() { settings.isChoosingControls = true }

    private func controlRow(width: CGFloat) -> ControlRow {
        ControlRow(width: width, dials: dials.count, tiles: settings.choices.tiles.count)
    }

    /// How many buttons there is room for.
    private func shownCount(_ size: CGSize) -> Int {
        let tiles = settings.choices.tiles
        return layout.controls == .bottom ? controlRow(width: size.width).shown
            : ControlColumn(height: size.height, dials: dials.count, tiles: tiles.count, hasWide: tiles.hasWideTile).shown
    }

    private var shownTiles: ArraySlice<CameraSetting> { showsPhotoColumn ? [] : settings.choices.tiles.prefix(shownCount(controlsPlace.frame.size)) }

    // MARK: Keys and scrolling

    private func useUndo(_ manager: UndoManager?) {
        model.marks.undo = manager
        settings.undo = manager
    }

    private func listen() {
        // Another screen may already be listening when this one is told that it is back.
        guard !importer.isOpen, !library.isOpen, settings.editedMarkSet == nil else { return }
        model.tools = settings.choices.tools
        model.rotate(by: settings.choices)
        model.usesAutofocus = settings.choices.usesAutofocus
        input.wantsScroll = { dial(at: $0) != nil || turnsLine(at: $0) || movesLens(at: $0) || fadesPicture(at: $0) }
        input.onScroll = { steps, place in
            if turnsLine(at: place) {
                settings.turnLine(by: Double(steps) * 0.25)
                return true
            }
            if movesLens(at: place) {
                focus.move(steps)
                return true
            }
            if fadesPicture(at: place) {
                settings.change("Fade Picture") { $0.picture.opacity = min(max($0.picture.opacity + Double(steps) * 0.05, 0.05), 1) }
                return true
            }
            guard let setting = dial(at: place) else { return false }
            active = setting
            model.step(setting, by: steps)
            return true
        }
        input.onKey = press
        input.onKeyUp = { event in
            if reader.release(event, desk) { return true }
            guard event.keyCode == held, model.isHolding else { return false }
            held = nil
            model.shutterLetGo()
            return true
        }
        input.start()
    }

    private func dial(at place: CGPoint) -> CameraSetting? {
        shoots.isChoosing || showsPhotoColumn ? nil : dials.first { dialFrames[$0]?.contains(place) == true }
    }

    private func turnsLine(at place: CGPoint) -> Bool {
        settings.isEditingLines && !model.isZoomed && settings.selected != nil && !shoots.isChoosing && viewerFrame.contains(place)
    }

    private func fadesPicture(at place: CGPoint) -> Bool {
        settings.choices.showsLastPhoto && !settings.isEditingLines && !focus.isOpen && !model.isZoomed && desk.current == nil
            && !shoots.isChoosing && viewerFrame.contains(place) && !(settings.choices.showsHistogram && settings.scopePlace.frame.contains(place))
    }

    private func movesLens(at place: CGPoint) -> Bool {
        focus.isOpen && !settings.isEditingLines && desk.current == nil && !shoots.isChoosing && viewerFrame.contains(place)
    }

    /// Keys that work on the chosen line while lines are being edited.
    private func pressForLines(_ event: NSEvent) -> Bool {
        let turns = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 123: turns ? settings.turnLine(by: 0.1) : settings.nudgeLine(x: -1, y: 0)
        case 124: turns ? settings.turnLine(by: -0.1) : settings.nudgeLine(x: 1, y: 0)
        case 125: settings.nudgeLine(x: 0, y: 1)
        case 126: settings.nudgeLine(x: 0, y: -1)
        case 51, 117: settings.removeLine() // backspace, delete
        case 36, 53: settings.stopEditingLines() // return, escape
        default: return false
        }
        return true
    }

    private func press(_ event: NSEvent) -> Bool {
        guard !shoots.isChoosing, !model.isChoosingSet, model.previewed == nil, typing == nil else { return false }
        if settings.isEditingLines, !model.isZoomed, desk.current == nil, pressForLines(event) { return true }
        if model.onSet.press(event) || pressFixed(event) { return true }
        let place: KeyPlace = desk.current == nil ? .live : .photo
        // While lines are placed, a marking button must not open a photo over them.
        switch reader.read(event, in: place, settings.isEditingLines && place == .live ? nil : desk, settings) {
        case .used: return true
        case .nothing: return false
        case .command(let command): return perform(command, event)
        }
    }

    /// Keys that always do the same here: the way out, and those that point into something that is open.
    private func pressFixed(_ event: NSEvent) -> Bool {
        guard let key = event.plainKey else { return false }
        if key == "Tab", desk.isComparing {
            desk.nextCompared(event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        }
        if let openTile, desk.current == nil || key == "Return" {
            // In a grid the arrows go where they point.
            let across = ["Left": -1, "Right": 1][key] ?? 0, down = ["Up": -1, "Down": 1][key] ?? 0
            if key == "Return" {
                self.openTile = nil
                return true
            }
            if across != 0 || down != 0 {
                step(openTile, across: across, down: down)
                return true
            }
        }
        return key == "Esc" && stepBack(from: event.window)
    }

    private func step(_ setting: CameraSetting, across: Int, down: Int) {
        if setting == .quality { return model.stepFormat(raw: down, jpeg: across) }
        guard let choices = model.camera.choices[setting], let value = model.value(of: setting), let index = choices.firstIndex(of: value) else { return }
        let new = index + across + down * ChoiceButton.columns.count
        if choices.indices.contains(new) { model.set(setting, to: choices[new]) }
    }

    /// Escape leaves one thing after the other. False when nothing was left.
    private func stepBack(from window: NSWindow?) -> Bool {
        if series.isRunning { series.stop(); return true }
        if openTile != nil { openTile = nil; return true }
        if settings.isPlacingPoint { settings.isPlacingPoint = false; return true }
        if model.neutral.isPicking { model.neutral.isPicking = false; return true }
        if series.isOpen || model.showsCameraSettings || client.isOpen || model.onSet.isOpen || settings.isChoosingControls {
            (series.isOpen, model.showsCameraSettings, client.isOpen, model.onSet.isOpen, settings.isChoosingControls) = (false, false, false, false, false)
            return true
        }
        if focus.isOpen, desk.current == nil { focus.isOpen = false; return true }
        if settings.showsAssistants { settings.showsAssistants = false; return true }
        // Any other panel closes by itself, and the photo behind it stays open.
        guard desk.current != nil, window?.parent == nil else { return false }
        if !desk.stepBack() { model.closeReview() }
        return true
    }

    /// Does what only this screen can. The rest is done as from the menu bar.
    private func perform(_ command: KeyCommand, _ event: NSEvent) -> Bool {
        if let mode = KeyCommand.modes.firstIndex(of: command) {
            guard model.shootingModes.indices.contains(mode) else { return false }
            model.set(.mode, to: model.shootingModes[mode])
            return true
        }
        if let setting = command.setting { return choose(setting) }
        switch command {
        case .takePhoto, .takeWithoutFocus:
            let autofocus = command == .takeWithoutFocus ? false : nil
            // With Command held, the Mac does not say when a key is let go, so there is no burst.
            if event.isPlain, model.shutterHeld(autofocus: autofocus) { held = event.keyCode } else { model.pressShutter(autofocus: autofocus) }
        case .valueUp: model.step(active, by: 1)
        case .valueDown: model.step(active, by: -1)
        case .resetValue: model.reset(active)
        case .typeValue:
            guard !showsPhotoColumn, dials.contains(active), model.camera.canTurn(active) else { return false }
            typing = active
        case .series: series.isOpen.toggle()
        case .cameraSettings: model.showsCameraSettings.toggle()
        default: return input.run(command)
        }
        return true
    }

    /// Makes its dial the one that the arrow keys turn, or opens its values.
    private func choose(_ setting: CameraSetting) -> Bool {
        // While a photo is open, what is known about it can stand in the place of the dials and buttons.
        guard !showsPhotoColumn else { return false }
        if dials.contains(setting) {
            active = setting
        } else if CameraSetting.forTiles.contains(setting) {
            // Without its button, the grid has no place to open from.
            if shownTiles.contains(setting) { openTile = openTile == setting ? nil : setting } else { model.showsCameraSettings = true }
        } else {
            return false
        }
        return true
    }
}

/// The shooting modes the computer may choose. On a camera with a real mode dial
/// the dial decides, so the mode is only shown.
private struct ModePicker: View {
    @ObservedObject var model: ShootingModel
    @Environment(\.keys) private var keys

    /// Another camera can have other modes.
    private static var kept: (names: [String], segments: Segments)?

    private static func segments(for names: [String]) -> Segments {
        if let kept, kept.names == names { return kept.segments }
        // It lies in the toolbar's glass, which cuts off what gets higher than itself.
        let segments = Segments("Shooting Mode", names, room: 16, lift: 7)
        kept = (names, segments)
        return segments
    }

    private func chosen(of modes: [SettingValue]) -> Binding<Int> {
        Binding(get: { modes.firstIndex { $0 == model.value(of: .mode) } ?? -1 },
                set: { if modes.indices.contains($0) { model.set(.mode, to: modes[$0]) } })
    }

    /// "Shooting mode. Press 1 to 8."
    private var tip: String {
        let all = KeyCommand.modes.prefix(model.shootingModes.count).compactMap { keys.shortcut(for: $0)?.title }
        guard let first = all.first, let last = all.last else { return "Shooting mode" }
        return "Shooting mode. Press \(first) to \(last)."
    }

    var body: some View {
        let modes = model.shootingModes
        let current = model.value(of: .mode)
        if modes.isEmpty {
            if let current {
                Text("Mode \(current.name)").padding(.horizontal, 8)
                    .help("Turn the dial on the camera to change the shooting mode.")
            }
        } else {
            KeptPicker(segments: Self.segments(for: modes.map(\.name)), chosen: chosen(of: modes), tip: tip)
        }
    }
}

/// Two styles cannot change places in one view, so this one draws both.
private struct CameraLabelStyle: LabelStyle {
    let isShort: Bool

    func makeBody(configuration: Configuration) -> some View {
        if isShort {
            configuration.icon
        } else {
            HStack(spacing: 6) { configuration.icon; configuration.title }
        }
    }
}

/// What the camera button in the toolbar opens.
struct CameraDetails: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var lightroom: LightroomLink
    @ObservedObject var copies: SecondCopies
    @ObservedObject var space: DriveSpace
    @ObservedObject var importer: ImportModel
    let sends: Bool

    var body: some View {
        Form {
            Section(model.cameraName ?? "No Camera") {
                if model.isConnected {
                    if let level = model.camera.battery {
                        LabeledContent("Battery") {
                            Label("About \(level)%", systemImage: "battery.\([0, 25, 50, 75, 100].min { abs($0 - level) < abs($1 - level) } ?? 100)percent")
                                .foregroundStyle(model.hasLowBattery ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(.secondary))
                        }
                    }
                    if let left = model.camera.photosLeft { LabeledContent("Photos left on the card", value: left.formatted()) }
                    if !model.camera.keepsPhotosOnCard {
                        Label(copies.isOn ? "Photos go to the Mac and the second drive. The camera keeps none on its card."
                            : "Photos go only to the Mac. The camera keeps none on its card. Settings > Files can save each one to a second drive too.",
                              systemImage: "info.circle").foregroundStyle(Theme.soft)
                    }
                    if model.isWireless {
                        LabeledContent("Connection", value: "Wi-Fi")
                        if let speed = model.timings.summary(.downloadRate) {
                            LabeledContent("Copying speed", value: "About \(speed.median.formatted(.number.precision(.fractionLength(speed.median < 10 ? 1 : 0)))) MB/s")
                        }
                        Label(model.copiesOnlyJPEG ? "RAW files stay on the card. Import brings them in later."
                            : "RAW files take a while over Wi-Fi. Settings > Files can leave them on the card and copy only the JPEG.", systemImage: "info.circle")
                            .foregroundStyle(Theme.soft)
                    }
                    if let link = model.link {
                        LabeledContent("Cable", value: link.name)
                        if !link.isFast {
                            Label("A USB 3 cable and port copy photos faster.", systemImage: "info.circle").foregroundStyle(Theme.soft)
                        }
                    }
                    if model.link?.isBehindHub == true {
                        Label("Connected through a hub. Plug it into the Mac itself if the connection drops.", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                    if model.isUntried { Label("This model has not been tried with Clickstop.", systemImage: "questionmark.circle").foregroundStyle(.secondary) }
                } else {
                    Text(model.status).foregroundStyle(.secondary)
                }
            }
            CameraList(model: model)
            Section("Copies") {
                ForEach(space.rooms, id: \.name) { room in
                    LabeledContent("Room on \(room.name)") {
                        Text("About \(room.photos.formatted()) photos")
                            .foregroundStyle(room.level > .plenty ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(Theme.soft))
                    }
                }
                if !importer.leftOnCard.isEmpty { LabeledContent("RAW files only on the card", value: importer.leftOnCard.count.formatted()) }
                SecondCopyStatus(copies: copies, importer: importer)
            }
            if sends { Section("Lightroom Classic") { LightroomStatus(lightroom: lightroom) } }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}

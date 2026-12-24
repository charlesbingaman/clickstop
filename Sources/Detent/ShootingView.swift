import AppKit
import Cameras
import LiveTools
import SwiftUI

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
    @ViewState private var showsTools = false
    @ViewState private var showsCamera = false
    /// The setting whose values are open in a grid.
    @ViewState private var showsNight = false
    @ViewState private var openTile: CameraSetting?
    /// Asked for its place when something happens there, because a reported one can be out of date.
    @ViewState private var viewerPlace = PlaceFinder.Place()
    @ViewState private var controlsPlace = PlaceFinder.Place()
    private var viewerFrame: CGRect { viewerPlace.frame }
    @ViewState private var markKeys = MarkKeys()
    @Environment(\.undoManager) private var undoManager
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

    /// The set and the next photo. The end of the name is what changes from photo to photo, so a narrow window cuts its start.
    static func subtitle(set: String, next: String, room: Int) -> String {
        func cut(_ text: String, to length: Int) -> String { text.count > length ? String(text.prefix(length - 1)) + "…" : text }
        let label = "Next: ", shortest = min(next.count, 10)
        let forSet = room - label.count - shortest - 2
        let set = forSet < 4 ? "" : cut(set, to: forSet)
        let left = max(room - label.count - (set.isEmpty ? 0 : set.count + 2), shortest)
        return (set.isEmpty ? "" : set + "  ") + label + (next.count > left ? "…" + next.suffix(left - 1) : next)
    }

    private var layout: PanelLayout { settings.choices.layout }

    /// In manual exposure the camera ignores compensation, so it makes room for the other dials. On Fv it is the main
    /// control and stays, also while all three values are locked for a moment.
    private var dials: [CameraSetting] {
        var dials = settings.choices.dials.filter { !(model.camera.isManual && !isFlexible && $0 == .exposureCompensation) }
        // The temperature appears while the white balance uses it.
        if model.value(of: .whiteBalance)?.name == "Kelvin", !dials.contains(.kelvin) { dials.append(.kelvin) }
        // It is how the light is changed wherever the camera chooses, so it is there also when it was left out.
        if ["P", "Tv", "Av", "Fv"].contains(model.value(of: .mode)?.name), !dials.contains(.exposureCompensation) { dials.append(.exposureCompensation) }
        return dials
    }

    /// While a photo is open, what there is to know about it takes the place of the dials. The shutter button stays.
    private var showsPhotoColumn: Bool { desk.current != nil && PhotoColumn.isShown(settings.choices.cull, hasCloseUps: false) }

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
                    .navigationTitle(shoots.current?.title ?? "No Shoot")
                    .navigationSubtitle(Self.subtitle(set: shoots.current?.setTitle ?? "", next: model.nextName, room: titleRoom))
                    .toolbar(id: "shooting") { toolbar }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // In steps, so that it does not draw everything anew for each point.
        .onGeometryChange(for: Int.self) { 24 + max(Int($0.size.width - 1100) / 28, 0) * 2 } action: { titleRoom = $0 }
        .background(Theme.ground)
        .foregroundStyle(Theme.ink)
        .background(WindowFinder {
            input.window = $0
            if let window = $0 { client.close(with: window) }
        })
        // Around everything that stays: on the panels, a change of their layout sent the window's layout round in circles.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .inspector(isPresented: showsInspector) {
            // Outside the view that has this color already, and without it the headings are dim.
            OverlayInspector(model: model, settings: settings).foregroundStyle(Theme.ink).inspectorColumnWidth(min: 280, ideal: 310, max: 400)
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
            desk.follow(settings.choices.cull)
            listen()
        }
        .onDisappear { input.stop() }
        .onChange(of: undoManager) { _, manager in useUndo(manager) }
        .onChange(of: settings.choices.cull) { _, cull in desk.follow(cull) }
        .onChange(of: settings.choices.tools) { _, tools in model.tools = tools }
        // The keys and the scroll wheel then go to what is changed most on Fv.
        .onChange(of: isFlexible) { _, isFlexible in if isFlexible { active = .exposureCompensation } }
        .onChange(of: settings.choices.turn) { _, turn in model.turn = turn }
        .onChange(of: settings.choices.usesAutofocus) { _, uses in model.usesAutofocus = uses }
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
                .popover(isPresented: $client.isOpen, arrowEdge: .bottom) { ClientPanel(model: model, client: client) }
        }
        ToolbarItem(id: "setups", placement: .primaryAction) {
            Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings) }
                .help("Bring back saved camera settings, grid lines, layout and how files are kept")
        }
        ToolbarItem(id: "camera", placement: .primaryAction) {
            Button { showsCamera = true } label: {
                Label(cameraTitle, systemImage: model.hasLowBattery ? "battery.25percent" : needsAttention ? "exclamationmark.triangle" : "camera")
                    .labelStyle(.titleAndIcon)
                    .monospacedDigit()
            }
            .help("The camera, its connection and Lightroom Classic")
            .accessibilityValue(model.hasLowBattery ? "Battery low" : needsAttention ? "Needs attention" : "")
            .popover(isPresented: $showsCamera, arrowEdge: .bottom) { CameraDetails(model: model, lightroom: lightroom, copies: copies, space: space, importer: importer, sends: sends) }
        }
        ToolbarItem(id: "image", placement: .primaryAction) {
            Button("Camera Settings", systemImage: "camera.aperture") { model.showsCameraSettings.toggle() }
                // This symbol is partly see-through on its own, and would look switched off beside the others.
                .symbolRenderingMode(.monochrome)
                .help("RAW and JPEG, color, drive, focus and all other camera settings (X)")
                .popover(isPresented: $model.showsCameraSettings, arrowEdge: .bottom) {
                    CameraSettingsPanel(model: model, neutral: model.neutral) { model.showsCameraSettings = false }
                }
        }
        ToolbarItem(id: "series", placement: .primaryAction) {
            Button("Series", systemImage: "square.stack") { series.isOpen.toggle() }
                .help("Bracketing, focus stacking, interval, timer and Bulb (Q)")
                .popover(isPresented: $series.isOpen, arrowEdge: .bottom) { SeriesPanel(model: model, series: series) }
        }
        helpItems
    }

    /// What helps while shooting. Apart from the others, because a toolbar takes at most ten items at a time.
    @ToolbarContentBuilder private var helpItems: some CustomizableToolbarContent {
        ToolbarItem(id: "onSet", placement: .primaryAction) { OnSetButton(model: model, onSet: model.onSet, voice: model.voice) }
        ToolbarItem(id: "assistants", placement: .primaryAction) {
            Button("Assistants", systemImage: "slider.horizontal.3") { showsTools.toggle() }
                .help("Exposure, focus and framing assistants (T)")
                .popover(isPresented: $showsTools, arrowEdge: .bottom) { ToolTray(model: model, settings: settings) { showsTools = false } }
        }
    }

    @ToolbarContentBuilder private var placeItems: some CustomizableToolbarContent {
        MarkItem()
        ToolbarItem(id: "shoot", placement: .navigation) {
            LeadingButton("Shoot and Sets", systemImage: "folder") { model.isChoosingSet = true }
                .help("Change the set or start a new shoot (N)")
                .popover(isPresented: $model.isChoosingSet, arrowEdge: .bottom) {
                    ShootMenu(model: model, shoots: shoots, lightroom: lightroom, codes: model.codes)
                }
        }
        .customizationBehavior(.disabled)
        // At the same places in the library, so nothing can go before them.
        ToolbarItem(id: "place", placement: .navigation) { PlacePicker(library: library) }.customizationBehavior(.disabled)
        ToolbarItem(id: "import", placement: .navigation) { ImportButton(importer: importer) }.customizationBehavior(.disabled)
        // Few need it, so it waits in View > Customize Toolbar.
        ToolbarItem(id: "night", placement: .primaryAction) {
            Button("Night Mode", systemImage: "moon") { showsNight.toggle() }
                .help("Darken and redden the display (Command-Option-N)")
                .popover(isPresented: $showsNight, arrowEdge: .bottom) { NightPanel(night: settings.night) }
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

    @ViewBuilder private var panels: some View {
        switch layout {
        case .photosLeft:
            VStack(spacing: 0) {
                HStack(spacing: 0) { photos; edge(.photos, .trailing); viewer }
                edge(.controls, .top)
                controls
            }
        case .photosRight:
            VStack(spacing: 0) {
                HStack(spacing: 0) { viewer; edge(.photos, .leading); photos }
                edge(.controls, .top)
                controls
            }
        case .controlsLeft:
            HStack(spacing: 0) {
                controls
                edge(.controls, .trailing)
                VStack(spacing: 0) { viewer; edge(.photos, .top); photos }
            }
        case .controlsRight:
            HStack(spacing: 0) {
                VStack(spacing: 0) { viewer; edge(.photos, .top); photos }
                edge(.controls, .leading)
                controls
            }
        }
    }

    private func size(_ panel: PanelSizes.Panel) -> CGFloat { settings.choices.sizes.size(panel, in: layout) }

    private func edge(_ panel: PanelSizes.Panel, _ edge: Edge) -> some View {
        PanelEdge(settings: settings, panel: panel, edge: edge)
    }

    private var viewer: some View {
        VStack(spacing: 0) {
            Viewer(model: model, settings: settings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PlaceFinder(place: viewerPlace))
            OnSetLine(onSet: model.onSet, voice: model.voice)
        }
    }

    private var photos: some View {
        PhotoStrip(model: model, desk: desk, settings: settings, shoots: shoots, isVertical: layout.controlsBelow, size: size(.photos))
            .frame(width: layout.controlsBelow ? size(.photos) : nil,
                   height: layout.controlsBelow ? nil : size(.photos))
    }

    private var controls: some View {
        let isRow = layout.controlsBelow
        let arrangement = isRow ? AnyLayout(HStackLayout(spacing: Theme.gap)) : AnyLayout(VStackLayout(spacing: Theme.gap))
        return GeometryReader { area in
            let row = isRow ? controlRow(width: area.size.width) : nil
            arrangement {
                if showsPhotoColumn {
                    PhotoColumn(desk: desk, settings: settings, hasCloseUps: false, isRow: isRow).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(dials, id: \.self) { setting in
                        ExposureDial(model: model, setting: setting, isActive: active == setting, typing: $typing) {
                            active = setting
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dialFrames[setting] = $0 }
                    }
                    if !settings.choices.tiles.isEmpty { CameraTiles(model: model, settings: settings.choices.tiles, open: $openTile, row: row, count: shownCount(area.size)) }
                }
                ShutterButton(model: model, series: series).frame(width: row?.shutter, height: isRow ? nil : 164)
            }
            .frame(width: area.size.width, height: area.size.height)
        }
        .background(PlaceFinder(place: controlsPlace))
        .onChange(of: showsPhotoColumn) { _, shows in
            // What was open on a dial or a button would take the keys without being seen.
            if shows { (typing, openTile) = (nil, nil) }
        }
        .frame(width: isRow ? nil : size(.controls), height: isRow ? size(.controls) : nil)
    }

    private func controlRow(width: CGFloat) -> ControlRow {
        ControlRow(width: width, dials: dials.count, tiles: settings.choices.tiles.count)
    }

    /// How many buttons there is room for.
    private func shownCount(_ size: CGSize) -> Int {
        let tiles = settings.choices.tiles
        return layout.controlsBelow ? controlRow(width: size.width).shown
            : ControlColumn(height: size.height, dials: dials.count, tiles: tiles.count, hasWide: tiles.contains(.quality)).shown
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
        model.turn = settings.choices.turn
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
            if markKeys.release(event, desk) { return true }
            guard event.keyCode == 49, model.isHolding else { return false }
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

    /// 1 to 9 in the row above the letters.
    private static let numberKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    /// The live view's assistants.
    private var tools: [ShootingTool] { [model.zoomTool] + settings.exposureTools + settings.framingTools + [model.depthTool].compactMap { $0 } }

    private func press(_ event: NSEvent) -> Bool {
        guard !shoots.isChoosing, !model.isChoosingSet, model.previewed == nil, typing == nil else { return false }
        if settings.isEditingLines, !model.isZoomed, pressForLines(event) { return true }
        // Counted from the key's place, because some keyboards need Shift for a digit.
        let number = Self.numberKeys.firstIndex(of: event.keyCode)
        if model.onSet.press(event) { return true }
        if desk.current != nil {
            if markKeys.pressZone(event, desk, settings.choices) { return true }
            // The same keys as in the library. They must not change the camera while a photo is being judged.
            if !settings.isEditingLines, CullKeys.judge(event, desk) || CullKeys.assist(event, desk, settings, .shooting) { return true }
        }
        switch event.keyCode {
        case 123...126 where desk.current != nil:
            // Right and down go on along the filmstrip.
            desk.next([124, 125].contains(event.keyCode) ? 1 : -1)
            return true
        case 49: // space
            guard !event.isARepeat else { return true }
            let autofocus = event.modifierFlags.contains(.shift) ? false : nil
            if !model.shutterHeld(autofocus: autofocus) { model.pressShutter(autofocus: autofocus) }
            return true
        case 36 where openTile != nil, 76 where openTile != nil: // return, enter
            openTile = nil
            return true
        case 51, 117: // backspace, delete: like the trash button on the camera
            guard desk.current == nil else { return false }
            if event.isARepeat { return true }
            if event.modifierFlags.contains(.option) { model.resetExposure() } else { model.reset(active) }
            return true
        case 36, 76: // return, enter
            guard !showsPhotoColumn, dials.contains(active), model.camera.choices[active]?.isEmpty == false else { return false }
            typing = active
            return true
        case 43, 47: // comma, period
            // Behind a photo no one sees what the lens does.
            guard desk.current == nil else { return false }
            focus.move(event.keyCode == 43 ? -1 : 1, event.modifierFlags.contains(.shift) ? .large : nil)
            return true
        case 123...126 where openTile != nil:
            // In a grid the arrows go where they point.
            let across = [123: -1, 124: 1][event.keyCode] ?? 0, down = [126: -1, 125: 1][event.keyCode] ?? 0
            if openTile == .quality {
                model.stepFormat(raw: down, jpeg: across)
            } else if let setting = openTile, let choices = model.camera.choices[setting], let value = model.value(of: setting),
                      let index = choices.firstIndex(of: value), choices.indices.contains(index + across + down * ChoiceButton.columns.count) {
                model.set(setting, to: choices[index + across + down * ChoiceButton.columns.count])
            }
            return true
        case 124, 126: // right, up
            model.step(active, by: 1)
            return true
        case 123, 125: // left, down
            model.step(active, by: -1)
            return true
        case 53: // escape
            if series.isRunning { series.stop(); return true }
            if openTile != nil { openTile = nil; return true }
            if settings.isPlacingPoint { settings.isPlacingPoint = false; return true }
            if model.neutral.isPicking { model.neutral.isPicking = false; return true }
            if series.isOpen || model.showsCameraSettings || client.isOpen || model.onSet.isOpen {
                (series.isOpen, model.showsCameraSettings, client.isOpen, model.onSet.isOpen) = (false, false, false, false)
                return true
            }
            if focus.isOpen, desk.current == nil { focus.isOpen = false; return true }
            if showsTools { showsTools = false; return true }
            // Any other panel closes by itself, and the photo behind it stays open.
            guard desk.current != nil, event.window?.parent == nil else { return false }
            if !desk.stepBack() { model.closeReview() }
            return true
        default:
            break
        }
        guard let key = event.charactersIgnoringModifiers?.uppercased() else { return false }
        if let number {
            guard model.shootingModes.indices.contains(number) else { return false }
            model.set(.mode, to: model.shootingModes[number])
        } else if !settings.isEditingLines, markKeys.pressSwitch(event, desk, settings.choices, .shooting) {
            return true
        } else if showsPhotoColumn, (dials + CameraSetting.forTiles).contains(where: { $0.key == key }) {
            // Their dials and buttons are out of sight.
            return false
        } else if let setting = dials.first(where: { $0.key == key }) {
            active = setting
        } else if let setting = CameraSetting.forTiles.first(where: { $0.key == key }) {
            // Without its button, the grid has no place to open from.
            if shownTiles.contains(setting) { openTile = openTile == setting ? nil : setting } else { model.showsCameraSettings = true }
        } else if key == "N", shoots.current != nil {
            model.isChoosingSet = true
        } else if desk.current != nil, key == "L" || tools.contains(where: { $0.key == key }) {
            // They would change the live view behind the photo, where no one sees it.
            return false
        } else if key == "H", event.modifierFlags.contains(.shift) {
            if !event.isARepeat { settings.nextScope(isPhoto: false) }
        } else if key == "L" {
            if settings.isEditingLines { settings.stopEditingLines() } else { showsTools = false; settings.editLines() }
        } else if key == "K" {
            if !event.isARepeat, focus.canMove { focus.isOpen.toggle() }
        } else if key == "Q" {
            if !event.isARepeat { series.isOpen.toggle() }
        } else if key == "X" {
            if !event.isARepeat { model.showsCameraSettings.toggle() }
        } else if key == "T" {
            showsTools.toggle()
        } else if let tool = tools.first(where: { $0.key == key }) {
            if !event.isARepeat { tool.toggle() }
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

    var body: some View {
        let modes = model.shootingModes
        let current = model.value(of: .mode)
        if modes.isEmpty {
            if let current {
                Text("Mode \(current.name)").padding(.horizontal, 8)
                    .help("Turn the dial on the camera to change the shooting mode.")
            }
        } else {
            Picker("Shooting Mode", selection: model.choice(of: .mode)) {
                ForEach(modes, id: \.self) { Text($0.name).tag(SettingValue?.some($0)) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            // The toolbar's capsule is only as wide as its content, and rounder than the chosen mode.
            .padding(.horizontal, 4)
            .help("Shooting mode. Press 1 to \(modes.count).")
        }
    }
}

/// What the camera button in the toolbar opens.
private struct CameraDetails: View {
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
                    if let link = model.link {
                        LabeledContent("Cable", value: link.name)
                        if !link.isFast {
                            Label("A USB 3 cable and port copy photos faster.", systemImage: "info.circle").foregroundStyle(Theme.soft)
                        }
                    }
                    if model.link?.isBehindHub == true {
                        Label("Connected through a hub. Plug it into the Mac itself if the connection drops.", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                    if model.isUntried { Label("This model has not been tried with Detent.", systemImage: "questionmark.circle").foregroundStyle(.secondary) }
                } else {
                    Text(model.status).foregroundStyle(.secondary)
                }
            }
            CameraList(model: model)
            Section("Copies") {
                ForEach(space.rooms, id: \.name) { room in
                    LabeledContent("Room on \(room.name)") {
                        Text("About \(room.photos.formatted()) photos")
                            .foregroundStyle(room.level > .plenty ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(.secondary))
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

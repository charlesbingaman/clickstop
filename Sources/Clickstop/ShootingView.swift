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
    private let library: LibraryModel
    @ObservedObject private var desk: PhotoDesk
    @ObservedObject private var series: SeriesControl
    @ObservedObject private var focus: FocusControl
    @ObservedObject private var client: ClientReview

    @ViewState private var active = CameraSetting.shutterSpeed
    @ViewState private var typing: CameraSetting?
    /// Where each dial is among the controls, so that scrolling changes the one under the pointer.
    @ViewState private var dialFrames: [CameraSetting: CGRect] = [:]
    /// The setting whose values are open in a grid.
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

    init(model: ShootingModel, settings: ScreenSettings, input: InputMonitor) {
        self.model = model
        self.settings = settings
        self.input = input
        shoots = model.shoots
        library = model.library
        desk = model.desk
        series = model.series
        focus = model.focus
        client = model.client
    }

    /// As the panels are now.
    private var layout: PanelLayout {
        model.isUpright && settings.choices.movesPhotosAside ? settings.choices.layout.upright : settings.choices.layout
    }

    private var dials: [CameraSetting] { CameraSetting.dials(settings.shownDials, for: model.camera) }

    /// While a photo is open, what there is to know about it takes the place of the dials. The shutter button stays.
    private var showsPhotoColumn: Bool { desk.current != nil && (isTouring || PhotoColumn.isShown(settings.choices.cull, hasCloseUps: false)) }

    private var isFlexible: Bool { model.value(of: .mode)?.name == "Fv" }

    var body: some View {
        PanelStack(layout: layout, sizes: settings.choices.sizes) {
            viewer
            fading(photos, with: layout.photos == .bottom)
            fading(controls, with: layout.controls == .bottom)
            PanelEdge(settings: settings, panel: .photos, layout: layout)
            PanelEdge(settings: settings, panel: .controls, layout: layout)
        }
        .padding(Theme.gap)
        .background(Theme.ground)
        .onAppear { if !library.isOpen { listen() } }
        // Not watched, or all panels would be drawn anew just when they show again.
        .onReceive(library.shown.$isOpen.dropFirst()) { if !$0 { listen() } }
        // The box takes the keyboard from a value that is being typed on a dial.
        .onReceive(settings.box.$isOpen) { if $0, typing != nil || openTile != nil { (typing, openTile) = (nil, nil) } }
        // The keys and the scroll wheel then go to what is changed most on Fv.
        .onChange(of: isFlexible) { _, isFlexible in if isFlexible { active = .exposureCompensation } }
    }

    // MARK: Panels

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
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("controls")) } action: { dialFrames[setting] = $0 }
                        .tourSpot(.dials)
                    }
                    if !settings.shownTiles.isEmpty { CameraTiles(model: model, settings: settings.shownTiles, open: $openTile, row: row, count: shownCount(area.size), customize: customize).tourSpot(.tiles) }
                }
                ShutterPanel(model: model, series: series, settings: settings, row: row, fits: shownCount(area.size), side: layout.controls, canCustomize: !showsPhotoColumn)
                    .tourSpot(.shutter)
                    .frame(width: row?.shutter, height: isRow ? nil : 164)
            }
            .frame(width: area.size.width, height: area.size.height)
            .coordinateSpace(.named("controls"))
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
        ControlRow(width: width, dials: dials.count, tiles: settings.shownTiles.count)
    }

    /// How many buttons there is room for.
    private func shownCount(_ size: CGSize) -> Int {
        let tiles = settings.shownTiles
        return layout.controls == .bottom ? controlRow(width: size.width).shown
            : ControlColumn(height: size.height, dials: dials.count, tiles: tiles.count, hasWide: tiles.hasWideTile).shown
    }

    private var shownTiles: ArraySlice<CameraSetting> { showsPhotoColumn ? [] : settings.shownTiles.prefix(shownCount(controlsPlace.frame.size)) }

    // MARK: Keys and scrolling

    private func listen() {
        model.tools = settings.choices.tools
        model.rotate(by: settings.choices)
        model.usesAutofocus = settings.choices.usesAutofocus
        input.wantsScroll = { dial(at: $0) != nil || slider(at: $0) != nil || turnsLine(at: $0) || movesLens(at: $0) || fadesPicture(at: $0) }
        input.onScroll = { steps, place in
            model.endGlance()
            if let slider = slider(at: place) {
                desk.step(slider, by: steps)
                return true
            }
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

    private func slider(at place: CGPoint) -> PhotoDesk.Slider? { shoots.isChoosing ? nil : desk.slider(at: place) }

    private func dial(at place: CGPoint) -> CameraSetting? {
        guard !shoots.isChoosing, !showsPhotoColumn else { return nil }
        let origin = controlsPlace.frame.origin, place = CGPoint(x: place.x - origin.x, y: place.y - origin.y)
        return dials.first { dialFrames[$0]?.contains(place) == true }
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
        guard !library.isOpen, !shoots.isChoosing, !model.isChoosingSet, model.previewed == nil, model.exported == nil, typing == nil else { return false }
        if model.glance != nil {
            model.endGlance()
            if event.plainKey == "Esc" { return true }
        }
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

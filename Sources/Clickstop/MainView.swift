import AppKit
import SwiftUI

/// The main window: shooting, the library, the import or the marking editor, with the toolbar and the sheets that belong to it.
struct MainView: View {
    let model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor
    @ObservedObject private var shoots: ShootBook
    @ObservedObject private var importer: ImportModel
    @ObservedObject private var place: ShownPlace
    @ObservedObject private var desk: PhotoDesk
    private let library: LibraryModel
    private let client: ClientReview

    @Environment(\.undoManager) private var undoManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    /// Whose title and toolbar the window has.
    @ViewState private var hasLibraryBar: Bool
    @ViewState private var isShootingBuilt = false
    @ViewState private var isLibraryBuilt = false
    /// A sheet that opens together with its window never gets the cursor, so the first one waits a moment.
    @ViewState private var hasWindow = false
    /// How many characters fit beside the toolbar, below the name of the shoot.
    @ViewState private var titleRoom = 24
    /// The camera's name leaves the toolbar first, so that no button has to.
    @ViewState private var isNarrow = false

    init(model: ShootingModel, settings: ScreenSettings, input: InputMonitor) {
        self.model = model
        self.settings = settings
        self.input = input
        shoots = model.shoots
        importer = model.importer
        place = model.library.shown
        desk = model.desk
        (library, client) = (model.library, model.client)
        _hasLibraryBar = ViewState(initialValue: model.library.isOpen)
    }

    var body: some View {
        ZStack {
            if importer.isOpen {
                ImportView(importer: importer, settings: settings, input: input)
            } else if settings.editedMarkSet != nil {
                MarkEditor(model: model, settings: settings, input: input)
            } else {
                places
            }
            CommandBoxView(box: settings.box)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // In steps, so that it does not draw everything anew for each point. Up to 1400 the command bar takes what is added, and
        // then the title gets half of it, because the bar stays in the middle.
        .onGeometryChange(for: Int.self) { 24 + max(Int($0.size.width - 1400) / 24, 0) * 2 } action: { titleRoom = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < BarPlace.wide } action: { isNarrow = $0 }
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
        // With the panel at the side: the toolbar goes over both.
        .onGeometryChange(for: CGFloat.self) { ($0.size.width / 20).rounded(.down) * 20 } action: { settings.box.windowWidth = $0; nudge(input) }
        .plainToolbar()
        .modifier(SetupNaming(model: model, settings: settings))
        .sheet(isPresented: Binding(get: { shoots.isChoosing && hasWindow }, set: { shoots.isChoosing = $0 })) { NewShootView(model: model, help: settings.help) }
        .modifier(ShootQuestion(shoots: shoots, help: settings.help, tour: settings.help.tour, isFree: !importer.isOpen && !place.isOpen && settings.editedMarkSet == nil))
        .modifier(PreviewSheet(model: model))
        .modifier(ExportSheets(model: model))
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
            settings.box.begin(actions, input) { openSettings() }
            settings.help.openWindow = openWindow
            desk.follow(settings.choices.cull)
            model.onMode = { ModeSwitch.slide(to: $0, in: $1) }
        }
        .task(id: isShootingBuilt && isLibraryBuilt) { await buildAhead() }
        .onDisappear { input.stop() }
        .onChange(of: place.isOpen) {
            // The cursor does not stay in a field that is gone.
            if input.window?.firstResponder is NSText { input.window?.makeFirstResponder(nil) }
            PlaceItem.afterSlide { hasLibraryBar = library.isOpen }
        }
        .onChange(of: undoManager) { _, manager in useUndo(manager) }
        .onChange(of: settings.choices.cull) { _, cull in desk.follow(cull) }
        .onChange(of: settings.choices.tools) { _, tools in model.tools = tools }
        .onChange(of: settings.choices.turn) { model.rotate(by: settings.choices) }
        .onChange(of: settings.choices.rotatesWithCamera) { model.rotate(by: settings.choices) }
        .onChange(of: desk.current == nil) { model.arrange() }
        .onChange(of: settings.choices.usesAutofocus) { _, uses in model.usesAutofocus = uses }
        .onChange(of: settings.choices.showsNewPhotos, initial: true) { _, shows in model.showsNewPhotos = shows }
        .dressed(settings.looks, in: hasLibraryBar || importer.isOpen ? .library : .shooting)
        // Last, so that the toolbar and what it opens know them too.
        .environment(\.keys, settings.keys)
    }

    /// Shooting and the library. Each stays built while the other is shown, and the toolbar comes when the glass of its switch has
    /// arrived: both are too much work for the time in which it slides.
    @ViewBuilder private var places: some View {
        if place.isOpen, place.isCulling { CullView(model: model, library: library, desk: library.desk, settings: settings, input: input) }
        if hasLibraryBar, place.isCulling {
            Color.clear.modifier(CullTools(model: model, library: library, desk: library.desk, settings: settings, input: input))
        } else if hasLibraryBar {
            Color.clear.modifier(LibraryBar(model: model, library: library, choice: library.choice, input: input, box: settings.box))
        } else {
            Color.clear
                .modifier(ShootTitle(model: model, shoots: shoots, voice: model.voice, room: titleRoom))
                .modifier(ShootBar(model: model, settings: settings, isNarrow: isNarrow, isSimple: !settings.choices.showsAllControls, offersSimple: settings.choices.beganSimple))
        }
        if !place.isOpen || isShootingBuilt {
            KeptPlace(isShown: !place.isOpen) { ShootingView(model: model, settings: settings, input: input).inked().dressed(settings.looks, in: .shooting) }
                .onAppear { isShootingBuilt = true }
                .onDisappear { isShootingBuilt = false }
        }
        if !place.isCulling, place.isOpen || isLibraryBuilt {
            KeptPlace(isShown: place.isOpen) { LibraryView(model: model, library: library, settings: settings, choice: library.choice, input: input).inked().dressed(settings.looks, in: .library) }
                .onAppear { isLibraryBuilt = true }
                .onDisappear { isLibraryBuilt = false }
        }
    }

    /// The first look at the library, or at the panels after an import, takes a third of a second. So it is built before anyone asks
    /// for it, in a quiet moment: not while photos come in or a series runs, and not under someone's hands.
    private func buildAhead() async {
        while !isShootingBuilt || !isLibraryBuilt {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            let isQuiet = ProcessInfo.processInfo.systemUptime - (NSApp.currentEvent?.timestamp ?? 0) > 2
            guard isQuiet, hasWindow, !shoots.isChoosing, !importer.isOpen, !importer.isCopying, settings.editedMarkSet == nil, !place.isCulling, !model.hasPhotosOnTheWay else { continue }
            if !isShootingBuilt { isShootingBuilt = true } else if library.hasLooked { isLibraryBuilt = true } else { library.lookAhead() }
        }
    }

    /// Grid lines belong to the live view. The library and the marking editor bring inspectors of their own.
    private var showsInspector: Binding<Bool> {
        let isHere = !importer.isOpen && !place.isOpen && settings.editedMarkSet == nil
        return Binding(get: { settings.showsInspector && isHere }, set: { if isHere { settings.showsInspector = $0 } })
    }

    private func useUndo(_ manager: UndoManager?) {
        model.marks.undo = manager
        settings.undo = manager
    }
}

/// Asks for the name of a new shoot once a camera is connected, and not in the middle of something else.
private struct ShootQuestion: ViewModifier {
    @ObservedObject var shoots: ShootBook
    @ObservedObject var help: HelpDesk
    @ObservedObject var tour: TourGuide
    /// Whether the shooting screen is on show.
    let isFree: Bool

    func body(content: Content) -> some View {
        content.onChange(of: shoots.isDue && help.hasCamera && !tour.isRunning && isFree, initial: true) { _, isTime in
            if isTime { shoots.isChoosing = true }
        }
    }
}

/// Watches the model in place of the whole window.
private struct PreviewSheet: ViewModifier {
    @ObservedObject var model: ShootingModel

    func body(content: Content) -> some View {
        content.sheet(item: $model.previewed) { ClientPreviewSheet(item: $0, loader: model.desk.loader, folder: model.previewFolder(of: $0.id)) }
    }
}

private struct ExportSheets: ViewModifier {
    @ObservedObject var model: ShootingModel

    func body(content: Content) -> some View { content.sheet(item: $model.exported) { ExportSheet(model: model, request: $0) } }
}

@MainActor func nudge(_ input: InputMonitor) {
    let kind = ProcessInfo.processInfo.environment["NUDGE"] ?? "0"
    guard kind != "0" else { return }
    Task { try? await Task.sleep(for: .milliseconds(400))
        guard let window = input.window, let bar = window.toolbar else { return }
        switch kind {
        case "1":
            for item in bar.items { var v = item.view; while let x = v { x.invalidateIntrinsicContentSize(); x.needsLayout = true; x.needsUpdateConstraints = true; v = x.superview } }
            window.layoutIfNeeded()
        case "2":
            var f = window.frame; f.size.width += 1; window.setFrame(f, display: true); try? await Task.sleep(for: .milliseconds(30)); f.size.width -= 1; window.setFrame(f, display: true)
        case "3": bar.validateVisibleItems(); let c = bar.centeredItemIdentifiers; bar.centeredItemIdentifiers = []; bar.centeredItemIdentifiers = c
        case "4": let m = bar.displayMode; bar.displayMode = .labelOnly; bar.displayMode = m
        default: break
        }
    }
}

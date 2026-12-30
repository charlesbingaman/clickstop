import AppKit
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// The page of a large photo in the library and on a card. Beside the live view, ShootingView puts the same parts together, with the
/// shutter button below the column.
struct PhotoPage: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let place: KeyPlace
    var hasCloseUps = true
    /// Nil for photos that are still on a card.
    var flaws: FlawFinder?
    /// Said after the photo's name.
    var note: String?

    var body: some View {
        let layout = settings.choices.panels(isUpright: desk.isUpright)
        Panels(settings: settings, layout: layout, hasControls: PhotoColumn.isShown(settings.choices.cull, hasCloseUps: hasCloseUps, isOnCard: place == .card)) {
            PhotoStage(desk: desk, marks: desk.marks, settings: settings, place: place, hasCloseUps: hasCloseUps, note: note).tourSpot(.picture)
        } photos: {
            PhotoStrip(desk: desk, settings: settings, place: .culling, layout: layout)
        } controls: {
            PhotoColumn(desk: desk, settings: settings, hasCloseUps: hasCloseUps, flaws: flaws, isRow: layout.controls == .bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity).besidePhoto()
        }
        .padding(Theme.gap)
        .onChange(of: hasCloseUps && settings.choices.cull.showsCloseUps, initial: true) { _, shows in desk.showsFaces = shows }
        .onDisappear { desk.showsFaces = false }
    }
}

/// Judging the photos of the library one after another.
struct CullView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor

    @ViewState private var keys = CullKeys()

    private var cull: CullChoices { settings.choices.cull }

    var body: some View {
        PhotoPage(desk: desk, settings: settings, place: .culling, flaws: model.onSet.flaws)
            .overlay(alignment: .bottomTrailing) { CopyStatus(copier: library.copier).padding(Theme.gap) }
            .onAppear {
                follow()
                listen()
            }
            .onChange(of: settings.choices.cull) { follow() }
    }

    private func follow() {
        library.follow(cull)
        if let screen = NSScreen.main { desk.loader.screenPixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor) }
    }

    private func listen() {
        input.wantsScroll = { desk.slider(at: $0) != nil }
        input.onScroll = { steps, place in
            guard let slider = desk.slider(at: place) else { return false }
            desk.step(slider, by: steps)
            return true
        }
        input.onKey = { keys.press($0, in: .culling, desk, settings, close: library.stopCulling, otherwise: input.run) }
        input.onKeyUp = { keys.release($0, desk) }
    }
}

/// The title and the toolbar of the window meanwhile, with the same first four places as everywhere else.
struct CullTools: ViewModifier {
    @ObservedObject var model: ShootingModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var desk: PhotoDesk
    let settings: ScreenSettings
    let input: InputMonitor

    func body(content: Content) -> some View {
        content.navigationTitle(library.title).navigationSubtitle(subtitle).toolbar { toolbar }
    }

    private var subtitle: String {
        let shoot = desk.current.flatMap { library.shootTitle(of: $0.id) }.map { "\($0), " } ?? ""
        return loc("\(shoot)\(desk.tally.marked) of \(desk.items.count) marked, \(desk.tally.picked) picked")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        MarkItem()
        ToolbarItem(placement: .navigation) {
            LeadingButton("Back to Library", systemImage: "chevron.left", action: library.stopCulling).help("Back to all photos (Esc)")
        }
        PlaceItem(library: library)
        ToolbarItem(placement: .navigation) {
            PremiumGate(purchases: model.purchases, title: loc("Import Photos"), symbol: "square.and.arrow.down") { ImportButton(importer: model.importer) }
        }
        CommandBarItem(box: settings.box, place: .culling)
        ToolbarItemGroup(placement: .primaryAction) {
            Menu("Culling Options", systemImage: "ellipsis.circle") { CullOptions(settings: settings) }
                .help("Moving on, groups and suggestions")
            Button { _ = input.run(.export) } label: {
                Text(desk.tally.picked == 0 ? loc("Export") : desk.tally.picked == 1 ? loc("Export 1 Pick") : loc("Export \(desk.tally.picked) Picks")).toolbarWords()
            }
                .prominentInToolbar()
                .disabled(desk.items.isEmpty)
                .tip(loc("Send the picked photos, or this one if none is picked, to AirDrop, Mail, a folder or Lightroom Classic"), .export)
        }
    }
}

/// The same choices in the toolbar, the menu bar and Settings.
struct CullOptions: View {
    @ObservedObject var settings: ScreenSettings
    var isMenu = true

    /// Menus write every word large, settings only the first.
    private func words(_ title: String) -> String { isMenu || !WordTable.shared.isEnglish ? title : title.prefix(1) + title.dropFirst().lowercased() }

    var body: some View {
        Toggle(isOn: $settings.choices.cull.movesOn) {
            Text(words(loc("Auto-Advance on Rating")))
            // Menus would show it as a second line.
            if !isMenu { Text("Shows the next photo after a flag, stars or a color") }
        }
        .help("Shows the next photo after a flag, stars or a color")
        Picker(words(loc("Group Photos Taken Within")), selection: $settings.choices.cull.pause) {
            ForEach(PhotoGroups.pauses, id: \.self) { Text(CullChoices.title(ofPause: $0)).tag($0) }
        }
        Toggle(words(loc("Suggest Closed Eyes and Missed Focus")), isOn: $settings.choices.cull.showsSuggestions)
            .help("Found on this Mac. Nothing is ever marked for you.")
        if isMenu { Divider() }
        Toggle(words(loc("Show Focus Points")), isOn: $settings.choices.cull.showsFocusPoints)
        Toggle(words(loc("Show Marking Bar")), isOn: $settings.choices.cull.showsBar)
        Picker(words(loc("Write Over the Photo")), selection: $settings.choices.cull.info) {
            ForEach(CullChoices.Info.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
        }
    }
}

/// The keys for judging photos one after the other, in the library or on a card.
@MainActor
final class CullKeys {
    private let reader = KeyReader()

    /// - Parameters:
    ///   - close: goes back to all photos.
    ///   - otherwise: does what is not about these photos.
    func press(_ event: NSEvent, in place: KeyPlace, _ desk: PhotoDesk, _ settings: ScreenSettings, close: () -> Void, otherwise: (KeyCommand) -> Bool) -> Bool {
        switch event.plainKey {
        case "Esc":
            if settings.showsAssistants { settings.showsAssistants = false } else if settings.isPlacingPoint { settings.isPlacingPoint = false } else if !desk.stepBack() { close() }
            return true
        case "Tab" where desk.isComparing:
            desk.nextCompared(event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        default: break
        }
        switch reader.read(event, in: place, desk, settings) {
        case .used: return true
        case .nothing: return false
        case .command(.backToLibrary), .command(.judgeCard):
            close()
            return true
        case .command(let command): return desk.perform(command, settings) || otherwise(command)
        }
    }

    func release(_ event: NSEvent, _ desk: PhotoDesk) -> Bool { reader.release(event, desk) }
}

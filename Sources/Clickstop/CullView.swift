import AppKit
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI

/// Judging photos one after another: the photo large, its neighbors below, and its faces beside it.
struct CullView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor

    @ViewState private var keys = CullKeys()

    private var cull: CullChoices { settings.choices.cull }

    var body: some View {
        HStack(spacing: Theme.gap) {
            VStack(spacing: Theme.gap) {
                PhotoStage(desk: desk, marks: model.marks, settings: settings, place: .culling).tourSpot(.picture)
                HStack(spacing: 10) {
                    if !settings.choices.markSets(in: .culling).isEmpty {
                        MarkSwitches(desk: desk, settings: settings, place: .culling, height: Filmstrip.culling)
                    }
                    Filmstrip(desk: desk, settings: settings, place: .culling, height: Filmstrip.culling).equatable()
                }
                .frame(height: Filmstrip.culling)
            }
            if PhotoColumn.isShown(cull) { PhotoColumn(desk: desk, settings: settings, flaws: model.onSet.flaws).frame(width: PhotoColumn.width).besidePhoto() }
        }
        .overlay(alignment: .bottomTrailing) { CopyStatus(copier: library.copier) }
        .padding(Theme.gap)
        .navigationTitle(library.title)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .onAppear {
            follow()
            listen()
        }
        .onDisappear { desk.looksForFaces = false }
        .onChange(of: settings.choices.cull) { follow() }
    }

    private var subtitle: String {
        let shoot = desk.current.flatMap { library.shootTitle(of: $0.id) }.map { "\($0), " } ?? ""
        return "\(shoot)\(desk.tally.marked) of \(desk.items.count) marked, \(desk.tally.picked) picked"
    }

    private func follow() {
        library.follow(cull)
        desk.looksForFaces = cull.showsCloseUps
        if let screen = NSScreen.main { desk.loader.screenPixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor) }
    }

    private func listen() {
        input.wantsScroll = { _ in false }
        input.onKey = { keys.press($0, in: .culling, desk, settings, close: library.stopCulling, otherwise: input.run) }
        input.onKeyUp = { keys.release($0, desk) }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        MarkItem()
        ToolbarItem(placement: .navigation) {
            LeadingButton("Back to Library", systemImage: "chevron.left", action: library.stopCulling).help("Back to all photos (Esc)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            CloseUpsButton(settings: settings)
            HistogramButton(settings: settings)
            GridLinesButton(settings: settings)
            AssistantsMenu(settings: settings, desk: desk)
            Menu("Culling Options", systemImage: "ellipsis.circle") { CullOptions(settings: settings) }
                .help("Moving on, groups and suggestions")
            Button("Copy to Folder", systemImage: "folder.badge.plus", action: library.copyPhotos)
                .tip("Copy the picked photos, or this one if none is picked, to another folder", .copyToFolder)
            Button(action: send) {
                Text(desk.tally.picked == 0 ? "Send Picks" : desk.tally.picked == 1 ? "Send 1 Pick" : "Send \(desk.tally.picked) Picks").toolbarWords()
            }
                .prominentInToolbar()
                .disabled(desk.tally.picked == 0 || !model.lightroom.isInstalled)
                .help("Add the picked photos to Lightroom Classic, where they are, with their marks")
        }
    }

    private func send() {
        let picks = library.picks.map(\.record)
        library.sendToLightroom(picks)
        desk.say(picks.count == 1 ? "1 photo sent to Lightroom" : "\(picks.count) photos sent to Lightroom", canUndo: false)
    }
}

/// A filled icon when on, and not a blue button, which would compete with the main one.
struct CloseUpsButton: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        let isOn = settings.choices.cull.showsCloseUps
        Button(isOn ? "Hide Close-Ups" : "Show Close-Ups", systemImage: isOn ? "person.crop.square.fill" : "person.crop.square") {
            settings.choices.cull.showsCloseUps.toggle()
        }
        .tip("Faces and the focus point, large", .closeUps)
    }
}

/// These two are used all the time, so they are not only in the menu beside them.
struct HistogramButton: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        let isOn = settings.choices.cull.showsTones
        Button(isOn ? "Hide Histogram" : "Show Histogram", systemImage: isOn ? "chart.bar.fill" : "chart.bar") { settings.choices.cull.showsTones.toggle() }
            .tip("Histogram, and the color under the pointer", .histogram, in: .culling)
    }
}

struct GridLinesButton: View {
    @ObservedObject var settings: ScreenSettings
    @Environment(\.keys) private var keys

    var body: some View {
        let isOn = settings.choices.cull.showsGuides
        let shown: Set<Overlay.Kind> = isOn ? settings.choices.overlaySet.shown : []
        let unplaced: Set<Overlay.Kind> = settings.choices.lines.isEmpty ? [.lines] : []
        Menu {
            GridItems(settings: settings, isPhoto: true)
        } label: {
            Label(isOn ? "Hide Grid Lines" : "Show Grid Lines", systemImage: isOn ? "grid.circle.fill" : "grid.circle")
        } primaryAction: {
            settings.choices.cull.showsGuides.toggle()
        }
        .help(keys.tip("Grid lines on the photo", .overlays, in: .culling) + ". The arrow lists other designs.")
        // Without this, the list keeps the check marks it had when it was made.
        .id([shown, unplaced])
    }
}

/// In the toolbar, under the name and the symbol that the live view's assistants have.
struct AssistantsMenu: View {
    @ObservedObject var settings: ScreenSettings
    let desk: PhotoDesk
    @Environment(\.keys) private var keys

    /// "Histogram (H), highlights (E), shadows (J), grid lines (⇧G) and photo info (I)"
    private var tip: String {
        [keys.tip("Histogram", .histogram, in: .culling), keys.tip("highlights", .highlights, in: .culling), keys.tip("shadows", .shadows, in: .culling),
         keys.tip("grid lines", .overlays, in: .culling)].joined(separator: ", ") + " and " + keys.tip("photo info", .photoInfo, in: .culling)
    }

    var body: some View {
        Menu("Assistants", systemImage: "slider.horizontal.3") { PhotoAssistants(settings: settings, desk: desk) }
            .help(tip)
    }
}

/// The same choices in the toolbar, the menu bar and Settings.
struct CullOptions: View {
    @ObservedObject var settings: ScreenSettings
    var isMenu = true

    /// Menus write every word large, settings only the first.
    private func words(_ title: String) -> String { isMenu ? title : title.prefix(1) + title.dropFirst().lowercased() }

    var body: some View {
        Toggle(isOn: $settings.choices.cull.movesOn) {
            Text(words("Auto-Advance on Rating"))
            // Menus would show it as a second line.
            if !isMenu { Text("Shows the next photo after a flag, stars or a color") }
        }
        .help("Shows the next photo after a flag, stars or a color")
        Picker(words("Group Photos Taken Within"), selection: $settings.choices.cull.pause) {
            ForEach(PhotoGroups.pauses, id: \.self) { Text(CullChoices.title(ofPause: $0)).tag($0) }
        }
        Toggle(words("Suggest Closed Eyes and Missed Focus"), isOn: $settings.choices.cull.showsSuggestions)
            .help("Found on this Mac. Nothing is ever marked for you.")
        if isMenu { Divider() }
        Toggle(words("Show Focus Points"), isOn: $settings.choices.cull.showsFocusPoints)
        Toggle(words("Show Marking Bar"), isOn: $settings.choices.cull.showsBar)
        Picker(words("Write Over the Photo"), selection: $settings.choices.cull.info) {
            ForEach(CullChoices.Info.allCases, id: \.self) { Text($0.rawValue).tag($0) }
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
            if settings.isPlacingPoint { settings.isPlacingPoint = false } else if !desk.stepBack() { close() }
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

import AppKit
import Library
import LiveTools
import Shoots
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
                PhotoStage(desk: desk, marks: model.marks, settings: settings, place: .culling)
                HStack(spacing: 10) {
                    if !settings.choices.markSets(in: .culling).isEmpty {
                        MarkSwitches(desk: desk, settings: settings, place: .culling, height: Filmstrip.culling)
                    }
                    Filmstrip(desk: desk, settings: settings, place: .culling, height: Filmstrip.culling).equatable()
                }
                .frame(height: Filmstrip.culling)
            }
            if PhotoColumn.isShown(cull) { PhotoColumn(desk: desk, settings: settings, flaws: model.onSet.flaws).frame(width: PhotoColumn.width) }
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
        input.onKey = { keys.press($0, library, settings) }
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
                .help("Copy the picked photos, or this one if none is picked, to another folder (⇧⌘E)")
            Button(action: send) {
                Text(desk.tally.picked == 0 ? "Send Picks" : desk.tally.picked == 1 ? "Send 1 Pick" : "Send \(desk.tally.picked) Picks").toolbarWords()
            }
                .buttonStyle(.borderedProminent)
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
        .help("Faces and the focus point, large (F)")
    }
}

/// These two are used all the time, so they are not only in the menu beside them.
struct HistogramButton: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        let isOn = settings.choices.cull.showsTones
        Button(isOn ? "Hide Histogram" : "Show Histogram", systemImage: isOn ? "chart.bar.fill" : "chart.bar") { settings.choices.cull.showsTones.toggle() }
            .help("Histogram, and the color under the pointer (H)")
    }
}

struct GridLinesButton: View {
    @ObservedObject var settings: ScreenSettings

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
        .help("Grid lines on the photo (⇧G). The arrow lists other designs.")
        // Without this, the list keeps the check marks it had when it was made.
        .id([shown, unplaced])
    }
}

/// In the toolbar, under the name and the symbol that the live view's assistants have.
struct AssistantsMenu: View {
    @ObservedObject var settings: ScreenSettings
    let desk: PhotoDesk

    var body: some View {
        Menu("Assistants", systemImage: "slider.horizontal.3") { PhotoAssistants(settings: settings, desk: desk) }
            .help("Histogram (H), warnings (E, J), grid lines (⇧G) and photo info (I)")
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

/// The keys for judging photos, one hand on the arrows and the other on the marks.
@MainActor
final class CullKeys {
    private let zones = MarkKeys()

    func press(_ event: NSEvent, _ library: LibraryModel, _ settings: ScreenSettings) -> Bool {
        let desk = library.desk
        if zones.pressZone(event, desk, settings.choices) { return true }
        switch event.keyCode {
        case 123: desk.next(-1) // left
        case 124: desk.next(1) // right
        case 126: desk.nextGroup(-1) // up
        case 125: desk.nextGroup(1) // down
        case 115: desk.showEnd(isLast: false) // home
        case 119: desk.showEnd(isLast: true) // end
        case 49: if !event.isARepeat { desk.toggleZoom() } // space
        case 53: // escape
            if settings.isPlacingPoint { settings.isPlacingPoint = false } else if !desk.stepBack() { library.stopCulling() }
        case 51, 117: return false
        default:
            if zones.pressSwitch(event, desk, settings.choices, .culling) { return true }
            if Self.judge(event, desk) || Self.assist(event, desk, settings, .culling) { return true }
            switch MarkKeys.name(event) {
            case "N": desk.nextUnrated()
            case "G": library.stopCulling()
            case "F": if !event.isARepeat { settings.choices.cull.showsCloseUps.toggle() }
            default: return false
            }
        }
        return true
    }

    /// The keys that mark the photo or look at it closely, in the library and beside the live view.
    static func judge(_ event: NSEvent, _ desk: PhotoDesk) -> Bool {
        let isZone = desk.markSet != nil && MarkKeys.digit(event) != nil
        // Zones have the digits while they are up, and one without a zone does nothing.
        if isZone { return true }
        if let action = action(event) {
            if !event.isARepeat { desk.run(action) }
            return true
        }
        if event.keyCode == 48, desk.isComparing { // tab
            desk.nextCompared(event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        }
        switch MarkKeys.name(event) {
        case "Z": if !event.isARepeat { desk.toggleZoom() }
        case "C": if !event.isARepeat { desk.toggleCompare() }
        case "K": if !event.isARepeat { desk.keepOnly() }
        case "D" where event.modifierFlags.contains(.shift): if !event.isARepeat { Pen.toggleShown(desk) }
        case "D": if !event.isARepeat { desk.toggleDrawing() }
        default: return false
        }
        return true
    }

    func release(_ event: NSEvent, _ desk: PhotoDesk) -> Bool { zones.release(event, desk) }

    /// The keys Lightroom uses too, so that nothing has to be learned again.
    static func action(_ event: NSEvent) -> MarkAction? {
        if event.keyCode == 29 { return .stars(0) } // 0
        if let digit = MarkKeys.digit(event) { return digit <= 5 ? .stars(digit) : .color(PhotoMarks.Color.allCases[digit - 6]) }
        switch event.charactersIgnoringModifiers?.uppercased() {
        case "P": return .flag(.pick)
        case "X": return .flag(.reject)
        case "U": return .clear
        default: return nil
        }
    }
}

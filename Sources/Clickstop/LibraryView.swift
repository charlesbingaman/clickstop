import AppKit
import Combine
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// The two places of the app, which are at the same spot in both.
struct PlaceItem: CustomizableToolbarContent {
    let library: LibraryModel

    var body: some CustomizableToolbarContent {
        if #available(macOS 26, *) {
            // The picker brings its own glass. The toolbar's would be one piece with that of the buttons beside it.
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some CustomizableToolbarContent {
        ToolbarItem(id: "place", placement: .navigation) { PlacePicker(library: library) }.customizationBehavior(.disabled)
    }

    /// Runs when the glass has arrived at the place that was chosen last, or at once where none slides.
    @MainActor static func afterSlide(_ action: @escaping () -> Void) { PlacePicker.segments.afterSlide(holdsBar: true, action) }
}

private struct PlacePicker: View {
    /// Not watched. The switch follows it by itself.
    let library: LibraryModel
    @Environment(\.keys) private var keys

    static let segments = Segments("Place", [loc("Shoot"), loc("Library")], room: 20)

    var body: some View {
        let chosen = Binding<Int>(get: { library.isOpen ? 1 : 0 }, set: { library.isOpen = $0 == 1 })
        let _ = Self.segments.follow(library, library.shown.$isOpen.map { $0 ? 1 : 0 })
        KeptPicker(segments: Self.segments, chosen: chosen, tip: keys.tip(loc("Shoot"), .shoot) + " or " + keys.tip(loc("look through photos"), .library))
            .ownGlass()
    }
}

/// Every shoot on the Mac: a list on the left, photos in the middle, and what the camera wrote on the right.
struct LibraryView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var settings: ScreenSettings
    /// Not watched. Only how many photos are selected matters here, and drawing the window anew with each arrow key takes time.
    let choice: LibraryChoice
    let input: InputMonitor

    static let sizes = 120.0...340.0, usualSize = 190.0

    @AppStorage("showsPhotoInfo", store: Storage.defaults) private var showsInfo = false
    @AppStorage("gridSize", store: Storage.defaults) private var size = usualSize
    @ViewState private var columns = 1
    @ViewState private var newName = ""
    @ViewState private var reader = KeyReader()

    var body: some View {
        SidebarSplit(.library) {
            LibrarySidebar(library: library).walksByKeys()
        } content: {
            VStack(spacing: 0) {
                FilterBar(library: library, size: $size).walksByKeys()
                Divider()
                if library.isMissingWords { MissingWords(library: library, describer: library.describer).walksByKeys() }
                photos.premiumNote(model.purchases, loc("Every photo from your trial stays here, with all you can do with it. New ones need Premium.")).overlay(alignment: .bottom) {
                    VStack(spacing: -16) {
                        MoveStatus(mover: library.mover)
                        CopyStatus(copier: library.copier)
                    }
                }
            }
            .background(Theme.ground)
        }
        .inspector(isPresented: $showsInfo) {
            PhotoInfo(library: library, choice: choice, marks: model.marks, describe: model.describe).walksByKeys().matchedPane(Theme.panel).inspectorColumnWidth(min: 240, ideal: 280, max: 400)
        }
        .sheet(item: $library.toMove) { MoveFolderView(moves: $0, library: library).walksByKeys() }
        .onAppear {
            library.follow(settings.choices.cull)
            // It can be built before it is shown.
            // As in ShootingView.
            if library.isOpen, !model.importer.isOpen, settings.editedMarkSet == nil { listen() }
        }
        .onReceive(library.shown.$isOpen.dropFirst()) { if $0 { listen() } }
        .onChange(of: settings.choices.cull) { library.follow(settings.choices.cull) }
        .alert("Save This Search", isPresented: $library.isNamingSearch) {
            TextField("Name", text: $newName)
            Button("Save") {
                library.save(library.filter, as: newName.isEmpty ? loc("Search") : newName)
                newName = ""
            }
            Button("Cancel", role: .cancel) { newName = "" }
        } message: {
            Text("It stays in the sidebar and always shows the photos that fit.")
        }
    }

    // MARK: Photos

    @ViewBuilder private var photos: some View {
        if library.shelves.isEmpty {
            empty.walksByKeys().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            PhotoGrid(library: library, marks: model.marks, settings: settings, input: input, days: library.days, version: library.version, size: size, columns: $columns)
                .equatable()
        }
    }

    @ViewBuilder private var empty: some View {
        if !library.hasLooked {
            ProgressView("Looking for shoots")
        } else if library.isOpening {
            ProgressView("Opening the photos")
        } else if library.isFiltered {
            ContentUnavailableView {
                Label("No Photos Match", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(library.filter.onlyWithRemarks
                    ? loc("Soft photos and closed eyes are found while you cull. Photos you have not culled yet are missing here.")
                    : loc("Other photos may be hidden by the filters or the search."))
            } actions: {
                Button("Clear Filters") { library.filter = PhotoFilter() }
            }
        } else if library.counts.all == 0 {
            ContentUnavailableView {
                Label("No Photos Yet", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text(model.purchases.isBasic ? loc("The photos you take stay on the camera\u{2019}s card.") : loc("Photos you take or import appear here, by shoot. You can also add any folder of photos you have already."))
            } actions: {
                if !model.purchases.isBasic { Button("Add Folder…", action: library.addFolder) }
            }
        } else if let folder = library.shownFolder, !FileManager.default.fileExists(atPath: folder.path) {
            ContentUnavailableView {
                Label("Folder Not Found", systemImage: "questionmark.folder")
            } description: {
                Text(loc("\u{201C}\(folder.lastPathComponent)\u{201D} was moved, renamed or deleted, or its drive is not connected."))
            } actions: {
                Button("Look Again", action: library.refresh)
                if library.extraRoots.contains(folder) { Button("Stop Showing") { library.removeFolder(folder) } }
            }
        } else {
            let words = emptyWords
            ContentUnavailableView {
                Label(words.title, systemImage: words.symbol)
            } description: {
                Text(words.advice)
            } actions: {
                if library.source == .lastImport, !model.purchases.isBasic {
                    Button("Import from Camera…") { model.importer.isOpen = true }
                } else {
                    Button("Show All Photos") { library.source = .all }
                }
            }
        }
    }

    private var emptyWords: (title: String, symbol: String, advice: String) {
        switch library.source {
        case .picks: return (loc("No Picks"), "flag", settings.keys.advice(loc("on a photo to pick it."), .pick, else: loc("Photos that you pick appear here.")))
        case .rejected: return (loc("Nothing Rejected"), "xmark.circle", settings.keys.advice(loc("on a photo to reject it. Rejected photos stay on the Mac."), .reject, else: loc("Rejected photos appear here. They stay on the Mac.")))
        case .unrated: return (loc("Every Photo Is Rated"), "checkmark.circle", loc("Photos without a flag or stars appear here."))
        case .lastImport: return (loc("Nothing Imported Yet"), "square.and.arrow.down", loc("Photos from the last import appear here."))
        case .shoot(let folder) where library.extraRoots.contains(folder), .folder(let folder) where library.extraRoots.contains(folder):
            return (loc("No Photos in This Folder"), "photo.on.rectangle.angled", loc("Clickstop shows RAW, JPEG, HEIF, TIFF and PNG files, also in folders inside this one."))
        default: return (loc("No Photos"), "photo.on.rectangle.angled", loc("Photos you take or import for this shoot appear here."))
        }
    }

    // MARK: Keys

    private func listen() {
        input.wantsScroll = { _ in false }
        input.onKeyUp = { _ in false }
        input.onKey = press
        input.start()
    }

    private func press(_ event: NSEvent) -> Bool {
        let extends = event.modifierFlags.contains(.shift), key = event.plainKey
        // The sidebar has its own arrow keys while it is in use.
        if event.window?.firstResponder is NSTableView, let key, ["Left", "Right", "Up", "Down", "Home", "End", "Space", "Return"].contains(key) { return false }
        switch key {
        case "Left": library.move(.left, columns: columns, extends: extends)
        case "Right": library.move(.right, columns: columns, extends: extends)
        case "Up": library.move(.up, columns: columns, extends: extends)
        case "Down": library.move(.down, columns: columns, extends: extends)
        case "Home": library.move(.first, columns: columns, extends: extends)
        case "End": library.move(.last, columns: columns, extends: extends)
        case "Esc":
            guard !library.selection.isEmpty else { return false }
            library.select([])
        default:
            switch reader.read(event, in: .grid, nil, settings) {
            case .used: return true
            case .nothing: return false
            case .command(.openLarge): library.cull(from: library.selection.count > 1 ? nil : library.active)
            case .command(let command): return input.run(command)
            }
        }
        return true
    }
}

/// The library's title, search field and buttons.
struct LibraryBar: ViewModifier {
    let model: ShootingModel
    @ObservedObject var library: LibraryModel
    /// Not watched. Only how many photos are selected matters here.
    let choice: LibraryChoice
    let input: InputMonitor
    let box: BoxModel

    @ViewState private var chosen = 0

    func body(content: Content) -> some View {
        content
            .navigationTitle(library.title)
            .navigationSubtitle(subtitle)
            .modifier(LibraryTools(model: model, library: library, choice: choice, box: box))
            .searchable(text: $library.filter.text, placement: .toolbar, prompt: "Red dress, laughing, iso>800")
            // The arrow keys go to the photos that were found.
            .onSubmit(of: .search) { input.window?.makeFirstResponder(nil) }
            .onReceive(choice.$photos.map(\.count).removeDuplicates()) { chosen = $0 }
            .onChange(of: library.isSearching, initial: true) { if library.isSearching { search() } }
    }

    private var subtitle: String {
        if let reading = library.reading { return loc("Reading \(reading.done.formatted()) of \(reading.all.formatted()) new photos") }
        let all = library.count == 1 ? loc("1 photo") : loc("\(library.count.formatted()) photos")
        return chosen > 1 ? loc("\(chosen.formatted()) of \(all) selected") : all
    }

    /// Puts the cursor in the search field. If the library has only just opened, the field comes a moment later.
    private func search() {
        Task {
            defer { library.isSearching = false }
            for _ in 0..<20 {
                if let window = input.window, let item = window.toolbar?.items.lazy.compactMap({ $0 as? NSSearchToolbarItem }).first {
                    item.beginSearchInteraction()
                    if window.makeFirstResponder(item.searchField) { return }
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }
}

/// Watches nothing itself, only each button does, as in the toolbar for shooting.
private struct LibraryTools: ViewModifier {
    let model: ShootingModel
    let library: LibraryModel
    let choice: LibraryChoice
    let box: BoxModel

    func body(content: Content) -> some View { content.toolbar { toolbar } }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // The same places as while shooting, where the shoot's button is the second.
        MarkItem()
        ToolbarItem(placement: .navigation) { SidebarButton(.library) }
        PlaceItem(library: library)
        ToolbarItem(placement: .navigation) {
            PremiumGate(purchases: model.purchases, title: loc("Import Photos"), symbol: "square.and.arrow.down") { ImportButton(importer: model.importer) }
        }
        CommandBarItem(box: box, place: .library)
        ToolbarItem(placement: .primaryAction) { OrderMenu(library: library) }
        // Or it would share its glass with the next button.
        if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
        ToolbarItemGroup(placement: .primaryAction) {
            InfoButton()
            ExportButton(model: model, library: library, choice: choice)
            CullButton(library: library, choice: choice)
        }
    }
}

private struct OrderMenu: View {
    @ObservedObject var library: LibraryModel

    var body: some View {
        // As wide as the chosen order. A picker would be as wide as the longest one, with a gap before its arrows.
        Menu {
            Picker("Sort", selection: $library.order) {
                ForEach(LibraryModel.Order.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(loc(key: library.order.rawValue))
                Image(systemName: "chevron.up.chevron.down").font(Theme.text(8.5, .semibold))
            }
            .toolbarWords()
        }
        .menuIndicator(.hidden)
        .accessibilityLabel("Sort").accessibilityValue(loc(key: library.order.rawValue))
        .help("Order of the photos in the library")
    }
}

private struct InfoButton: View {
    @AppStorage("showsPhotoInfo", store: Storage.defaults) private var isShown = false

    var body: some View {
        Button(isShown ? loc("Hide Info") : loc("Show Info"), systemImage: isShown ? "info.circle.fill" : ToolSymbol.info) { isShown.toggle() }.tip(loc("What the camera wrote"), .photoInfo)
    }
}

private struct ExportButton: View {
    let model: ShootingModel
    let library: LibraryModel
    let choice: LibraryChoice
    @ViewState private var isEmpty = true

    var body: some View {
        Button("Export", systemImage: "square.and.arrow.up") { model.export(library.selectedItems) }
            .disabled(isEmpty)
            .tip(loc("Send the selected photos to AirDrop, Mail, a folder or Lightroom Classic"), .export)
            .onReceive(choice.$photos.map(\.isEmpty).removeDuplicates()) { isEmpty = $0 }
    }
}

private struct CullButton: View {
    @ObservedObject var library: LibraryModel
    let choice: LibraryChoice
    @ViewState private var chosen = 0

    var body: some View {
        Button { library.cull() } label: { Text(chosen > 1 ? loc("Cull \(chosen)") : loc("Cull")).toolbarWords() }
            .prominentInToolbar()
            .disabled(library.count == 0)
            .tip(loc("Look at these photos one by one, and mark them"), .openLarge)
            .onReceive(choice.$photos.map(\.count).removeDuplicates()) { chosen = $0 }
    }
}

// MARK: Sidebar

private struct LibrarySidebar: View {
    @Environment(\.keys) private var keys
    @ObservedObject var library: LibraryModel

    var body: some View {
        List(selection: Binding(get: { library.source }, set: { if let new = $0 { library.source = new } } as (LibraryModel.Source?) -> Void)) {
            Section("Photos") {
                row(.all, loc("All Photos"), "photo.on.rectangle.angled", library.counts.all)
                row(.lastImport, loc("Last Import"), "square.and.arrow.down", library.counts.lastImport)
                row(.picks, loc("Picks"), "flag", library.counts.picks)
                row(.unrated, loc("Unrated"), "circle.dashed", library.counts.unrated)
                row(.rejected, loc("Rejected"), "xmark.circle", library.counts.rejected)
            }
            if !library.saved.isEmpty {
                Section("Saved Searches") {
                    ForEach(library.saved) { saved in
                        Label { name(saved.name, .saved(saved.id)) } icon: { Image(systemName: "magnifyingglass") }
                            .tag(LibraryModel.Source.saved(saved.id))
                            .contextMenu { Button("Remove Search", systemImage: "minus.circle") { library.removeSaved(saved.id) } }
                    }
                }
            }
            if !folders.isEmpty {
                Section("Folders") {
                    ForEach(folders) { folder in
                        if library.extraRoots.contains(folder.folder), case .folder(let place) = library.source(of: folder.folder) {
                            DisclosureGroup {
                                ForEach(library.shoots(in: place).filter { $0.folder != place }) { row($0, .shoot($0.folder)) }
                            } label: {
                                row(folder, .folder(place))
                            }
                        } else {
                            row(folder, .shoot(folder.folder))
                        }
                    }
                }
            }
            ForEach(years, id: \.year) { year, shoots in
                Section(year) { ForEach(shoots) { row($0, .shoot($0.folder)) } }
            }
        }
        .listStyle(.sidebar)
        .disclosureGroupStyle(.automatic)
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            Button { library.addFolder() } label: {
                HStack(spacing: 6) {
                    Label("Add Folder…", systemImage: "plus")
                    if library.isBasic { PremiumLabel() }
                }
            }
                .buttonStyle(.keyed(.borderless))
                .padding(12)
                .help(keys.tip(loc("Look through, cull and rate any folder of photos"), .addFolder) + loc(". You can also drag one here."))
        }
        .dropDestination(for: URL.self) { files, _ in
            let folders = files.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            library.add(folders)
            return !folders.isEmpty
        }
    }

    /// A shoot, or a folder that was added with everything in it.
    private func row(_ shoot: ShootFolder, _ source: LibraryModel.Source) -> some View {
        let parts = source == .shoot(shoot.folder) ? [shoot] : library.shoots(in: shoot.folder)
        return Label {
            VStack(alignment: .leading, spacing: 1) {
                name(shoot.title, source).lineLimit(1)
                if let day = shoot.day { Text(LibraryModel.title(ofDay: day, hasYear: library.extraRoots.contains(shoot.folder) || library.isAdded(shoot))).font(.caption).fontWeight(.regular).foregroundStyle(.secondary) }
            }
        } icon: {
            Image(systemName: "folder")
        }
        .badge(parts.reduce(0) { $0 + (library.counts.shoots[$1.folder] ?? 0) })
        .tag(source)
        .contextMenu { menu(shoot, parts) }
        .help(Sandbox.short(shoot.folder))
    }

    private func row(_ source: LibraryModel.Source, _ name: String, _ symbol: String, _ count: Int) -> some View {
        Label { self.name(name, source) } icon: { Image(systemName: symbol) }.badge(count).tag(source)
    }

    /// The list makes the chosen row bold and leaves it so when another is chosen, unless the weight is given here.
    private func name(_ name: String, _ source: LibraryModel.Source) -> Text {
        Text(name).fontWeight(library.source == source ? .semibold : .regular)
    }

    @ViewBuilder private func menu(_ shoot: ShootFolder, _ parts: [ShootFolder]) -> some View {
        if parts == [shoot] {
            Button("Cull", systemImage: "rectangle.inset.filled") { library.open(shoot.folder) }
            Button("Paste Photos", systemImage: "doc.on.clipboard") { library.paste(into: shoot.folder) }.badge(library.isBasic ? Text("Premium") : nil)
        }
        Button("Show in Finder", systemImage: "finder") { NSWorkspace.shared.activateFileViewerSelecting([shoot.folder]) }
        if let root = library.extraRoots.first(where: { shoot.folder == $0 || shoot.folder.path.hasPrefix($0.path + "/") }) {
            if library.isElsewhere(shoot.folder) {
                Button("Move to Clickstop Folder…", systemImage: "folder.badge.gearshape") { Task { await library.askToMove(parts) } }.disabled(library.isMoving)
            }
            Divider()
            Button(loc("Stop Showing \u{201C}\(root.lastPathComponent)\u{201D}"), systemImage: "minus.circle") { library.removeFolder(root) }
        }
    }

    /// Those that were added, and shoots without a date in their name.
    private var folders: [ShootFolder] {
        (library.extraRoots.map(ShootFolder.init) + library.shoots.filter { $0.day == nil && !library.extraRoots.contains($0.folder) })
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Those in a folder that was added are listed with it, or they would seem to be in the folder for shoots.
    private var years: [(year: String, shoots: [ShootFolder])] {
        Dictionary(grouping: library.shoots.filter { $0.day != nil && !library.isAdded($0) }, by: \.year)
            .sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }
}

// MARK: Filters

private struct FilterBar: View {
    @ObservedObject var library: LibraryModel
    @Binding var size: Double
    @Environment(\.keys) private var keys

    var body: some View {
        // With both side columns open there is less room. The rest is in the menus then.
        ViewThatFits(in: .horizontal) {
            row(hasSize: true, hasWords: true)
            row(hasSize: false, hasWords: true)
            row(hasSize: false, hasWords: false)
            row(hasSize: false, hasWords: false, hasTitle: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .lineLimit(1)
    }

    private func row(hasSize: Bool, hasWords: Bool, hasTitle: Bool = true) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                flag(.pick, "flag.fill")
                flag(.unflagged, "flag")
                flag(.reject, "xmark")
            }
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { star in
                    Button { library.filter.minimumStars = library.filter.minimumStars == star ? 0 : star } label: {
                        Image(systemName: library.filter.minimumStars >= star ? "star.fill" : "star").frame(width: 28, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.keyed(.plain))
                    .help(star == 1 ? loc("1 star or more") : loc("\(star) stars or more"))
                    .accessibilityLabel(loc("At least \(MarkAction.stars(star).title)"))
                    .accessibilityAddTraits(library.filter.minimumStars == star ? .isSelected : [])
                }
            }
            HStack(spacing: 2) {
                ForEach(PhotoMarks.Color.allCases, id: \.self) { color in
                    let isOn = library.filter.colors.contains(color)
                    Button { library.filter.colors.formSymmetricDifference([color]) } label: {
                        Circle().fill(color.shade).frame(width: 14, height: 14)
                            .overlay { if isOn { Circle().strokeBorder(.primary, lineWidth: 2).padding(-3) } }
                            .frame(width: 28, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.keyed(.plain))
                    .help(loc(key: color.rawValue.capitalized))
                    .accessibilityLabel(loc(key: color.rawValue.capitalized))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Menu {
                Picker("File Type", selection: $library.filter.kind) { ForEach(PhotoFilter.Kind.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                if !library.sets.isEmpty { choice(loc("Set"), library.sets, $library.filter.set) }
                if library.cameras.count > 1 || library.filter.camera != nil { choice(loc("Camera"), library.cameras, $library.filter.camera) }
                if library.lenses.count > 1 || library.filter.lens != nil { choice(loc("Lens"), library.lenses, $library.filter.lens) }
                Divider()
                Toggle("Only Photos with Suggestions", isOn: $library.filter.onlyWithRemarks)
                Divider()
                Button("Clear Filters") { library.filter = PhotoFilter() }.disabled(!library.isFiltered)
                Button("Save Search…") { library.isNamingSearch = true }.disabled(!library.isFiltered)
            } label: {
                if hasTitle {
                    Label("More Filters", systemImage: "line.3.horizontal.decrease").labelStyle(.titleAndIcon)
                } else {
                    Label("More Filters", systemImage: "line.3.horizontal.decrease").labelStyle(.iconOnly)
                }
            }
            .help("Filter by file type, set, camera or lens")
            .fixedSize()
            if hasWords, library.isFiltered {
                Button("Clear") { library.filter = PhotoFilter() }.help("Show every photo again")
                Button("Save Search…") { library.isNamingSearch = true }
            }
            if hasSize {
                Spacer(minLength: 0)
                slider
            }
        }
    }

    private var slider: some View {
        Slider(value: $size, in: LibraryView.sizes) { Text("Size") } minimumValueLabel: {
            Image(systemName: "photo").imageScale(.small)
        } maximumValueLabel: {
            Image(systemName: "photo").imageScale(.large)
        }
        .labelsHidden()
        .frame(width: 150)
        .help(loc("Size of the photos\(keys.shortcut(for: .largerPhotos).flatMap { larger in keys.shortcut(for: .smallerPhotos).map { loc(" (\(larger.title) and \($0.title))") } } ?? "")"))
    }

    private func flag(_ flag: PhotoFilter.Flag, _ symbol: String) -> some View {
        Toggle(isOn: Binding(get: { library.filter.flags.contains(flag) }, set: { _ in library.filter.flags.formSymmetricDifference([flag]) })) {
            Label(loc(key: flag.rawValue), systemImage: symbol).labelStyle(.iconOnly).frame(width: 20, height: 22)
        }
        .toggleStyle(.button)
        .help(loc(key: flag.rawValue))
    }

    private func choice(_ title: String, _ names: [String], _ value: Binding<String?>) -> some View {
        Picker(title, selection: value) {
            Text("Any").tag(String?.none)
            ForEach(names, id: \.self) { Text($0).tag(String?.some($0)) }
        }
        .pickerStyle(.menu)
    }
}

/// Says that a search in plain words cannot find everything yet, and why.
private struct MissingWords: View {
    @ObservedObject var library: LibraryModel
    @ObservedObject var describer: Describer

    var body: some View {
        if describer.left > 0 {
            HStack(spacing: 10) {
                if describer.state == .working { ProgressView().controlSize(.small) }
                Text(words).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if describer.state != .working { Button("Describe Them Now", action: describer.startNow) }
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(height: 36)
            Divider()
        }
    }

    private var words: String {
        let left = describer.left == 1 ? loc("1 photo is") : loc("\(describer.left.formatted()) photos are")
        if case .waiting(let reason) = describer.state { return loc("\(left) not described yet and may be missing here. \(reason).") }
        return loc("\(left) not described yet and may be missing here.")
    }
}

// MARK: Grid

private struct PhotoGrid: View, Equatable {
    /// Not watched, because it changes with every step of an import.
    let library: LibraryModel
    let marks: MarkBook
    let settings: ScreenSettings
    let input: InputMonitor
    let days: [LibraryModel.Day]
    let version: Int
    let size: Double
    /// Only told, for the arrow keys. A change of it alone would not draw the grid anew.
    @Binding var columns: Int

    static let header: CGFloat = 36, dayHeader: CGFloat = 48, spacing: CGFloat = 8

    nonisolated static func == (a: PhotoGrid, b: PhotoGrid) -> Bool { a.version == b.version && a.size == b.size }

    @FocusState private var hasFocus: Bool

    var body: some View {
        let count = max(1, Int((width - 24 + 8) / (size + 8)))
        ScrollViewReader { scroller in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: count), spacing: Self.spacing, pinnedViews: .sectionHeaders) {
                    ForEach(days) { day in
                        // A section without photos, so that the day goes away and only the name of the shoot stays at the top.
                        if !day.id.isEmpty { Section {} header: { header(day) } }
                        ForEach(day.shelves) { shelf in
                            photos(of: shelf, isFirst: !day.id.isEmpty && shelf.id == day.shelves.first?.id, columns: count)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                hasFocus = true
                library.select([])
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onChange(of: count, initial: true) {
                columns = count
                // The photo at hand stays in sight, however the others move.
                if let id = library.active { scroller.scrollTo(id, anchor: .center) }
            }
            .onReceive(library.choice.$active) { id in
                guard let id else { return }
                // Asked for a photo by its name, SwiftUI goes through all of the library, which takes seconds with many thousand.
                going?.cancel()
                guard !inSight.show(id) else { return }
                going = Task {
                    // Where it must be is known well enough to go there. Then the grid makes it, and it is shown exactly.
                    // The next row is near enough for SwiftUI, which scrolls no further than it has to.
                    for _ in 0..<12 {
                        guard let place = library.place(of: id), let (known, view) = inSight.any, let from = library.place(of: known) else { break }
                        let way = top(of: place, count, view.bounds.height) - top(of: from, count, view.bounds.height)
                        guard abs(way) > 2 * view.pageHeight else { break }
                        view.scroll(by: way)
                        try? await Task.sleep(for: .milliseconds(16))
                        if Task.isCancelled || inSight.show(id) { return }
                    }
                    scroller.scrollTo(id)
                    try? await Task.sleep(for: .milliseconds(16))
                    if !Task.isCancelled { _ = inSight.show(id) }
                }
            }
        }
        // Lets Select All in the Edit menu find the photos. Copy and Paste are in PhotoClipboard.
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        // It comes up only once the shoots are listed. Someone may be typing in the search field by then.
        .background(WhenShown {
            guard library.isOpen, !library.isSearching, !(input.window?.firstResponder is NSText) else { return }
            // It can have been there the last time, and is asked for only when it changes.
            hasFocus = false
            Task { hasFocus = true }
        })
        .onCommand(#selector(NSResponder.selectAll(_:)), perform: library.selectAll)
    }

    @ViewState private var width: CGFloat = 800
    @ViewState private var inSight = InSight()
    /// On the way to a photo that is far from here.
    @ViewState private var going: Task<Void, Never>?

    /// How far down the photo at this place is.
    private func top(of place: Int, _ columns: Int, _ height: CGFloat) -> CGFloat {
        var top: CGFloat = 0
        for day in days {
            if !day.id.isEmpty { top += Self.dayHeader + Self.spacing }
            for shelf in day.shelves {
                top += Self.header + Self.spacing
                let count = shelf.items.count, isHere = place < shelf.start + count
                top += CGFloat(isHere ? (place - shelf.start) / columns : (count + columns - 1) / columns) * (height + Self.spacing)
                if isHere { return top }
            }
        }
        return top
    }

    /// The photos that the grid has made just now. Nothing is drawn anew when this changes.
    @MainActor
    final class InSight {
        private struct Seat {
            weak var view: PhotoHandleView?
            let roomAbove: CGFloat
        }

        var photos: Set<URL> = []
        private var seats: [URL: Seat] = [:]

        func keep(_ view: PhotoHandleView, of photo: URL, roomAbove: CGFloat) { seats[photo] = Seat(view: view, roomAbove: roomAbove) }
        /// One that is there, to find the way to the others from.
        var any: (photo: URL, view: PhotoHandleView)? {
            for photo in photos { if let view = seats[photo]?.view, view.window != nil, view.bounds.height > 0 { return (photo, view) } }
            return nil
        }
        /// - Returns: whether the photo was there to be shown.
        func show(_ photo: URL) -> Bool {
            guard photos.contains(photo), let seat = seats[photo] else { return false }
            return seat.view?.bringIntoSight(roomAbove: seat.roomAbove) ?? false
        }
    }

    /// - Parameter isFirst: whether the day stands above it.
    private func photos(of shelf: LibraryModel.Shelf, isFirst: Bool, columns: Int) -> some View {
        Section {
            ForEach(Array(shelf.items.enumerated()), id: \.element.id) { index, item in
                let group = shelf.groups.group(of: index) ?? index..<index + 1
                GridCell(library: library, marks: marks, settings: settings, inSight: inSight, item: item,
                         groupCount: index == group.lowerBound ? group.count : 1,
                         roomAbove: Self.header + (isFirst && index < columns ? Self.dayHeader + 2 * Self.spacing : 0)) { hasFocus = true }
            }
        } header: {
            header(shelf)
        }
    }

    private func header(_ day: LibraryModel.Day) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(LibraryModel.title(ofDay: day.id, isLong: true)).font(.title2.weight(.semibold))
            Spacer()
            if day.shelves.count > 1 { Text(loc("\(day.count.formatted()) photos")).font(.subheadline).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .padding(.horizontal, 7)
        .frame(height: Self.dayHeader, alignment: .bottom)
        .accessibilityAddTraits(.isHeader)
    }

    private func header(_ shelf: LibraryModel.Shelf) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(shelf.title).font(.headline)
            Text(shelf.detail).foregroundStyle(.secondary)
            Spacer()
            Text(shelf.items.count == 1 ? loc("1 photo") : loc("\(shelf.items.count.formatted()) photos")).foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .lineLimit(1)
        .padding(.horizontal, 7)
        .frame(height: Self.header)
        .background(Theme.ground)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One photo in the grid. It draws anew only when its own marks or selection change, because after some scrolling
/// there are hundreds of them.
private struct GridCell: View {
    let library: LibraryModel
    let marks: MarkBook
    let settings: ScreenSettings
    let inSight: PhotoGrid.InSight
    let item: CullItem
    let groupCount: Int
    /// For the headings above it, which stay at the top and would cover it.
    let roomAbove: CGFloat
    /// A click also takes the focus from the list of shoots, or Select All would go there.
    let takeFocus: () -> Void

    private struct Look: Equatable {
        var marks = PhotoMarks()
        var isSelected = false
        var isDrawnOn = false
        var turn = LiveTurn.none
        var adjustment = PhotoAdjustment()
    }

    @ViewState private var look = Look()

    private func update() {
        let new = Look(marks: marks[item.id], isSelected: library.selection.contains(item.id), isDrawnOn: !marks.sketch(on: item.id).isEmpty,
                       turn: marks.turn(of: item.id), adjustment: marks.adjustment(of: item.id))
        if new != look { look = new }
    }

    var body: some View {
        let marks = look.marks, isSelected = look.isSelected
        VStack(spacing: 5) {
            // A box of the same shape for every photo keeps the rows and the names in line.
            Color.clear
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    PhotoThumb(item: item, loader: library.loader, turn: look.turn, adjustment: look.adjustment)
                        .overlay(alignment: .topTrailing) {
                            if groupCount > 1 {
                                Label("\(groupCount)", systemImage: "square.stack.3d.down.right").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                    .padding(.horizontal, 7).frame(height: 20)
                                    .captionGround(in: Capsule())
                                    .padding(4)
                                    .help(loc("\(groupCount) photos taken in one go"))
                            }
                        }
                        .opacity(marks.flag == .reject ? 0.38 : 1)
                }
            HStack(spacing: 6) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 4)
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.foreground))
                    .background { if isSelected { RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .selectedContentBackgroundColor)) } }
                    .padding(.horizontal, -4)
                Spacer(minLength: 0)
                MarkBadge(marks: marks, hasGround: false, isDrawnOn: look.isDrawnOn)
            }
            .font(Theme.text(11))
            .frame(height: 16)
        }
        .padding(7)
        // As in the Finder: gray around the picture, because a color there changes how the photo looks.
        .background { if isSelected { RoundedRectangle(cornerRadius: 10).fill(Theme.ink.opacity(0.18)) } }
        .overlay {
            PhotoHandle(files: { files.flatMap(\.record.files) }, picture: { library.loader.thumbnail(item.id, look.adjustment) }) { keys, count in
                takeFocus()
                if count == 2 { library.cull(from: item.id) } else { library.click(item.id, keys) }
            } seat: {
                inSight.keep($0, of: item.id, roomAbove: roomAbove)
            } menu: {
                PhotoItems(library: library, marks: self.marks, settings: settings, item: item)
            }
        }
        .accessibilityElement()
        .accessibilityLabel([item.name, marks.spoken].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? [.isImage, .isSelected] : .isImage)
        .accessibilityAction { library.click(item.id, []) }
        .accessibilityAction(named: "Open") { library.cull(from: item.id) }
        .modifier(Follow(photo: item.id, choice: library.choice, marks: self.marks, inSight: inSight, update: update))
        .id(item.id)
    }

    private struct Follow: ViewModifier {
        let photo: URL
        let choice: LibraryChoice
        let marks: MarkBook
        let inSight: PhotoGrid.InSight
        let update: () -> Void

        func body(content: Content) -> some View {
            content
                .onAppear {
                    inSight.photos.insert(photo)
                    update()
                }
                .onDisappear { inSight.photos.remove(photo) }
                .onReceive(choice.changed) { if $0.contains(photo) { update() } }
                .onReceive(marks.changed) { if $0.contains(photo) { update() } }
        }
    }

    /// Dragging one of several selected photos takes them all along.
    private var files: [CullItem] { library.selection.contains(item.id) ? library.selectedItems : [item] }
}

/// The menu of a photo in the grid. It works on the whole selection if the photo is part of it, as in the Finder.
private struct PhotoItems: View {
    let library: LibraryModel
    let marks: MarkBook
    let settings: ScreenSettings
    let item: CullItem

    var body: some View {
        let marks = marks[item.id]
        Button("Open", systemImage: "photo") { library.cull(from: item.id) }
        Divider()
        Button("Pick", systemImage: "flag.fill") { run(.flag(.pick)) }
        Button("Reject", systemImage: "xmark") { run(.flag(.reject)) }
        Menu("Rating") {
            ForEach(0...5, id: \.self) { stars in
                Toggle(stars == 0 ? loc("None") : String(repeating: "★", count: stars), isOn: Binding(get: { marks.stars == stars }, set: { _ in run(.stars(stars)) }))
            }
        }
        Menu("Color Label") {
            ForEach(PhotoMarks.Color.allCases, id: \.self) { color in
                Toggle(loc(key: color.rawValue.capitalized), isOn: Binding(get: { marks.color == color }, set: { _ in run(.color(color)) }))
            }
        }
        Button("Clear Marks", systemImage: "eraser") { run(.clear) }
        Divider()
        Button("Rotate Left", systemImage: "rotate.left") { turn(by: -90) }
        Button("Rotate Right", systemImage: "rotate.right") { turn(by: 90) }
        Divider()
        Button("Copy", systemImage: "doc.on.doc") {
            choose()
            library.putOnClipboard(library.selectedItems)
        }
        Button("Export…", systemImage: "square.and.arrow.up") {
            choose()
            library.export(library.selectedItems)
        }
        Button("Send to Lightroom Classic", systemImage: "photo.stack") { run(.lightroom) }
        Button("Make Client Preview…", systemImage: "person.and.background.dotted") { library.makePreview(item) }
        OpenWithMenu(records: (library.selection.contains(item.id) ? library.selectedItems : [item]).map(\.record))
        Button("Copy to Folder…", systemImage: "folder.badge.plus") {
            choose()
            library.copyPhotos()
        }
        Button("Show in Finder", systemImage: "finder") { run(.finder) }
    }

    private func run(_ action: MarkAction) {
        choose()
        library.run(action)
    }

    private func turn(by degrees: Int) {
        choose()
        library.turn(by: degrees)
    }

    private func choose() { if !library.selection.contains(item.id) { library.click(item.id, []) } }
}

// MARK: Inspector

private struct PhotoInfo: View {
    @ObservedObject var library: LibraryModel
    @ObservedObject var choice: LibraryChoice
    @ObservedObject var marks: MarkBook
    /// Sends captions and keywords to Lightroom, and says for how many photos there were some.
    let describe: ([PhotoRecord]) -> Int

    @ViewState private var notes: CameraNotes?

    var body: some View {
        let chosen = library.selectedItems
        if chosen.count > 1 {
            Form {
                Section(loc("\(chosen.count.formatted()) Photos")) {
                    LabeledContent("Size", value: chosen.reduce(0) { $0 + $1.record.size }.formatted(.byteCount(style: .file)))
                    LabeledContent("Picked", value: chosen.count { marks[$0.id].flag == .pick }.formatted())
                    LabeledContent("Rejected", value: chosen.count { marks[$0.id].flag == .reject }.formatted())
                }
                MarkPickers(marks: common(chosen), change: library.mark)
            }
            .formStyle(.grouped)
        } else if let item = chosen.first {
            single(item)
        } else {
            ContentUnavailableView("No Photo Selected", systemImage: "info.circle")
        }
    }

    /// What all of them have in common.
    private func common(_ items: [CullItem]) -> PhotoMarks {
        var all = marks[items[0].id]
        for item in items.dropFirst() {
            let marks = marks[item.id]
            if marks.flag != all.flag { all.flag = nil }
            if marks.stars != all.stars { all.stars = 0 }
            if marks.color != all.color { all.color = nil }
        }
        return all
    }

    private func single(_ item: CullItem) -> some View {
        let record = item.record
        return Form {
            Section {
                PhotoThumb(item: item, loader: library.loader, turn: marks.turn(of: item.id)).id(item.id).frame(maxWidth: .infinity).frame(height: 160)
                LabeledContent("Name", value: record.name)
                if let day = record.facts?.taken { LabeledContent("Taken", value: day.formatted(PhotoRecord.time)) }
                LabeledContent("Files", value: "\(record.kind), \(record.size.formatted(.byteCount(style: .file)))")
                if let size = record.pictureSize { LabeledContent("Dimensions", value: "\(Int(size.width)) × \(Int(size.height))") }
            }
            MarkPickers(marks: marks[item.id], change: library.mark)
            if let shoot = library.shoot(of: item.id) { PhotoWords(describer: library.describer, record: record, shoot: shoot, send: describe).id(item.id) }
            ForEach(notes?.groups ?? []) { group in
                Section(group.name) { ForEach(group.lines) { LabeledContent($0.name, value: $0.value).textSelection(.enabled) } }
            }
            Section("Where") {
                Text(record.files.map(\.lastPathComponent).joined(separator: "\n")).textSelection(.enabled)
                Button("Show in Finder") { library.run(.finder) }
            }
        }
        .formStyle(.grouped)
        .task(id: record.files) {
            let new = await CameraNotes.read(item)
            if !Task.isCancelled { notes = new }
        }
    }
}

/// The caption and keywords of a photo. The Mac writes them, and they can be corrected here.
private struct PhotoWords: View {
    @ObservedObject var describer: Describer
    let record: PhotoRecord
    let shoot: ShootFolder
    let send: ([PhotoRecord]) -> Int

    @ViewState private var caption = ""
    @ViewState private var keywords = ""
    @ViewState private var isSent = false
    @ViewState private var isReplacing = false
    /// As it was last read, to tell whether someone is writing.
    @ViewState private var kept = ["", ""]

    var body: some View {
        let known = describer[record.id], isAsked = describer.isAsked(for: record.id)
        Section {
            field(loc("Caption"), TextField("Caption", text: $caption, prompt: Text(known == nil ? loc("Not described yet") : loc("None")), axis: .vertical).lineLimit(2...6))
            field(loc("Keywords"), TextField("Keywords", text: $keywords, prompt: Text("Separated by commas"), axis: .vertical).lineLimit(1...6))
            // The column can be too narrow for both in a row.
            ViewThatFits(in: .horizontal) {
                HStack {
                    sendButton
                    Spacer()
                    describeButton(known, isAsked: isAsked)
                }
                VStack(alignment: .leading, spacing: 8) {
                    describeButton(known, isAsked: isAsked)
                    sendButton
                }
            }
            .confirmationDialog("Replace what you wrote?", isPresented: $isReplacing) {
                Button("Replace") { describer.again(record, of: shoot) }
            } message: {
                Text(loc("This Mac describes \(record.name) again. Your caption and keywords stay until the new ones are there."))
            }
            .task(id: [caption, keywords]) {
                guard [caption, keywords] != kept else { return }
                isSent = false
                // Kept when the keys rest, so that nothing is lost if the app quits.
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { keep() }
            }
        } header: {
            Text("Description")
        } footer: {
            Text(footer(known, isAsked: isAsked)).formFooter()
        }
        .onAppear(perform: read)
        .onReceive(describer.changed.filter { [id = record.id] in $0.contains(id) }) { _ in if [caption, keywords] == kept { read() } }
        .onSubmit(keep)
        .onDisappear(perform: keep)
    }

    private var sendButton: some View {
        Button(isSent ? loc("Sent") : loc("Send to Lightroom")) {
            keep()
            isSent = send([record]) > 0
        }
        .fixedSize()
        .disabled(isSent || (caption.isEmpty && keywords.isEmpty))
    }

    private func describeButton(_ known: PhotoDescription?, isAsked: Bool) -> some View {
        HStack {
            if isAsked { ProgressView().controlSize(.small).accessibilityLabel("Describing") }
            Button(known == nil ? loc("Describe Now") : loc("Describe Again")) {
                keep()
                if describer[record.id]?.isEdited == true { isReplacing = true } else { describer.again(record, of: shoot) }
            }
            .fixedSize()
            .disabled(isAsked)
        }
    }

    /// The name above, as a filled caption and filled keywords look the same.
    private func field(_ name: String, _ field: some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            field.labelsHidden()
        }
    }

    private func footer(_ known: PhotoDescription?, isAsked: Bool) -> String {
        if isAsked {
            if case .waiting(let reason) = describer.state { return "\(reason)." }
            return loc("This Mac is looking at the photo.")
        }
        if describer.hasFailed(on: record.id) { return loc("This Mac could not describe the photo.") }
        guard let known else { return "" }
        return known.isEdited ? loc("Written by you.") : loc("Written by this Mac, so read it before you use it.")
    }

    private func read() {
        let known = describer[record.id]
        caption = known?.caption ?? ""
        keywords = known?.keywords.joined(separator: ", ") ?? ""
        kept = [caption, keywords]
        isSent = false
    }

    private func keep() {
        // Nothing was written, and nothing should be: the Mac has not looked yet.
        guard describer[record.id] != nil || !caption.isEmpty || !keywords.isEmpty else { return }
        let words = keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        describer.write(caption: caption.trimmingCharacters(in: .whitespacesAndNewlines), keywords: words, for: record.id, of: shoot)
        kept = [caption, keywords]
    }
}

/// Flag, rating and color as menus, for the inspector and the menu bar.
struct MarkPickers: View {
    let marks: PhotoMarks
    let change: (String, (inout PhotoMarks) -> Void) -> Void

    var body: some View {
        Section("Marks") {
            Picker("Flag", selection: Binding(get: { marks.flag }, set: { flag in change(MarkAction.flag(flag).title) { $0.flag = flag } })) {
                Text("None").tag(PhotoMarks.Flag?.none)
                Text("Pick").tag(PhotoMarks.Flag?.some(.pick))
                Text("Reject").tag(PhotoMarks.Flag?.some(.reject))
            }
            Picker("Rating", selection: Binding(get: { marks.stars }, set: { stars in change(MarkAction.stars(stars).title) { $0.stars = stars } })) {
                Text("None").tag(0)
                ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
            }
            Picker("Color Label", selection: Binding(get: { marks.color }, set: { color in change(MarkAction.color(color).title) { $0.color = color } })) {
                Text("None").tag(PhotoMarks.Color?.none)
                ForEach(PhotoMarks.Color.allCases, id: \.self) { Text(loc(key: $0.rawValue.capitalized)).tag(PhotoMarks.Color?.some($0)) }
            }
        }
    }
}

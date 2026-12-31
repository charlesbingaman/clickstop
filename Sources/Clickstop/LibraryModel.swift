import AppKit
import Assist
import Cameras
import Combine
import Ingest
import Library
import Shoots
import Words

/// Which photos of the grid are selected. Apart from the library, so that selecting one draws only the photos in view again.
@MainActor
final class LibraryChoice: ObservableObject {
    @Published fileprivate(set) var photos: Set<URL> = [] {
        didSet {
            let new = photos.symmetricDifference(oldValue)
            if !new.isEmpty { changed.send(new) }
        }
    }
    /// The photos that were just selected or no longer are, for views that show only one of them.
    let changed = PassthroughSubject<Set<URL>, Never>()
    /// The photo that the arrow keys go on from.
    @Published fileprivate(set) var active: URL?
}

/// Whether the window shows the library, and whether photos are judged there. Apart from the library itself, because all of its
/// views would be drawn anew each time it opens and closes.
@MainActor
final class ShownPlace: ObservableObject {
    @Published fileprivate(set) var isOpen = false
    @Published fileprivate(set) var isCulling = false
}

/// Every shoot on the Mac: finds them, reads what the camera wrote, and picks out what is asked for.
/// It only ever reads photos and folders, except to move a folder when someone asks for that.
@MainActor
final class LibraryModel: ObservableObject {
    enum Source: Hashable {
        case all, lastImport, picks, unrated, rejected
        case shoot(URL), saved(UUID)
        /// A folder that was added, with all shoots in it.
        case folder(URL)
    }

    enum Order: String, CaseIterable, Codable, Sendable {
        case newest = "Newest First", oldest = "Oldest First", name = "Name", stars = "Most Stars First", taste = "Suggested First"
    }

    /// A search that is kept in the sidebar.
    struct Saved: Identifiable, Codable, Equatable {
        var id = UUID()
        var name: String
        var filter: PhotoFilter
    }

    /// The photos of one shoot on one day, or of one set if a single shoot shows.
    struct Shelf: Identifiable {
        let id: String
        /// As 2026-12-24. Empty if a single shoot shows.
        let day: String
        let title: String
        let detail: String
        let items: [CullItem]
        let groups: PhotoGroups
        /// The place of its first photo among all that show.
        let start: Int
    }

    /// A heading over all shoots of a day.
    struct Day: Identifiable {
        let id: String
        var shelves: [Shelf]
        var count: Int { shelves.reduce(0) { $0 + $1.items.count } }
    }

    struct Counts: Equatable {
        var all = 0, lastImport = 0, picks = 0, unrated = 0, rejected = 0
        var shoots: [URL: Int] = [:]
    }

    let shown = ShownPlace()
    var isOpen: Bool {
        get { shown.isOpen }
        set {
            guard newValue != shown.isOpen else { return }
            shown.isOpen = newValue
            if newValue { refresh() } else { stopCulling() }
            onOpen()
        }
    }
    /// Newest first.
    @Published private(set) var shoots: [ShootFolder] = []
    @Published var source = Source.all {
        didSet {
            guard source != oldValue else { return }
            feed = nil
            select([])
            arrange()
            // It may have been moved or renamed since the last look.
            if let shownFolder, !FileManager.default.fileExists(atPath: shownFolder.path) { refresh() }
        }
    }
    @Published var filter = PhotoFilter() { didSet { if filter != oldValue { arrange(after: filter.text != oldValue.text ? 0.12 : 0) } } }
    @Published var order: Order { didSet { if order != oldValue { keep(order.rawValue, "photoOrder"); arrange() } } }
    @Published private(set) var shelves: [Shelf] = []
    /// Goes up when other photos show.
    private(set) var version = 0
    private var parts: [Part] = []
    @Published private(set) var counts = Counts()
    /// Photos whose notes are still to be read, out of all.
    @Published private(set) var reading: (done: Int, all: Int)?
    @Published private(set) var hasLooked = false
    private var hasRead = false
    let choice = LibraryChoice()
    private(set) var selection: Set<URL> {
        get { choice.photos }
        set { if newValue != choice.photos { choice.photos = newValue } }
    }
    private(set) var active: URL? {
        get { choice.active }
        set { if newValue != choice.active { choice.active = newValue } }
    }
    private(set) var isCulling: Bool {
        get { shown.isCulling }
        set { shown.isCulling = newValue }
    }
    /// The photos to judge are on their way.
    @Published private(set) var isOpening = false
    @Published var isNamingSearch = false
    /// Asks for the cursor in the search field. Off again once it is there.
    @Published var isSearching = false
    let copier = PhotoCopier()
    /// What can be seen in the photos.
    let describer: Describer
    /// What the photographer has picked before.
    let taste: TasteKeeper
    @Published private(set) var saved: [Saved]
    /// Folders that wait for a yes to being moved into the folder for shoots.
    @Published var toMove: FolderMoves?
    let mover = MoveProgress()
    @Published private(set) var isMoving = false
    /// Folders the user has added beside the photo folder.
    @Published private(set) var extraRoots: [URL]
    @Published private(set) var sets: [String] = []
    @Published private(set) var cameras: [String] = []
    @Published private(set) var lenses: [String] = []

    let desk: PhotoDesk
    let marks: MarkBook
    let loader: PhotoLoader
    var onOpen: () -> Void = {}
    var sendToLightroom: ([PhotoRecord]) -> Void = { _ in }
    /// Opens the maker of rough copies for the client.
    var makePreview: (CullItem) -> Void = { _ in }
    /// Opens the export for these photos.
    var export: ([CullItem]) -> Void = { _ in }

    private let book: ShootBook
    private let onlyRoot: URL?
    private let cache: FactsCache
    private var records: [URL: [PhotoRecord]] = [:]
    private(set) var checks: [URL: PhotoCheck] = [:]
    private var lastImport: Set<URL> = []
    private var lastImportTime = Date.distantPast
    /// Files that an import has saved and that are not in the list yet.
    private var arrivals: [(file: URL, folder: URL)] = []
    private var taking: Task<Void, Never>?
    /// Where the photos being judged come from, if more can still join them.
    private enum Feed { case folder(URL), lastImport }
    private var feed: Feed?
    private var places: [URL: Int] = [:]
    private var items: [CullItem] = []
    private var anchor: URL?
    private var arranging: Task<Void, Never>?
    private var looking: Task<Void, Never>?
    private var checksToKeep: Set<URL> = []
    private var keepingChecks: Task<Void, Never>?
    private var pauses: Double? = 1
    private var links: Set<AnyCancellable> = []

    /// - Parameter only: a folder to use in place of the user's own.
    init(shoots book: ShootBook, marks: MarkBook, loader: PhotoLoader, only: URL? = nil) {
        self.book = book
        self.marks = marks
        self.loader = loader
        desk = PhotoDesk(marks: marks, loader: loader)
        let defaults = Storage.defaults, caches = only == nil ? Storage.caches : FileManager.default.temporaryDirectory
        onlyRoot = only
        cache = FactsCache(place: caches.appendingPathComponent("Library", isDirectory: true))
        // Not "libraryOrder", which older versions kept: since the library goes by day, everyone starts with the newest.
        order = defaults.string(forKey: "photoOrder").flatMap(Order.init) ?? .newest
        saved = defaults.data(forKey: "savedSearches").flatMap { try? JSONDecoder().decode([Saved].self, from: $0) } ?? []
        extraRoots = (defaults.stringArray(forKey: "libraryFolders") ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
        lastImport = Set((defaults.stringArray(forKey: "lastImport") ?? []).map { URL(fileURLWithPath: $0) })
        describer = Describer(place: (only == nil ? Storage.folder : caches).appendingPathComponent("Descriptions", isDirectory: true), isKept: only == nil)
        taste = TasteKeeper(file: only == nil ? Storage.folder.appendingPathComponent("Taste.json") : nil)
        desk.onCheck = { [weak self] item, check in self?.learned(check, of: item) }
        // Photos that are found while the Mac still describes others join those on screen, but not at every single one.
        describer.changed.collect(.byTime(RunLoop.main, .seconds(1))).sink { [weak self] _ in
            guard let self, isOpen, !isCulling, SearchText(filter.text).needsWords || isSourceInWords else { return }
            arrange()
        }.store(in: &links)
        // Folders may have changed in the Finder.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak self] _ in
            guard let self, isOpen, hasLooked, !isCulling, !isOpening, !isMoving else { return }
            refresh()
        }.store(in: &links)
        taste.$taste.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in if self?.order == .taste, self?.isOpen == true { self?.arrange() } }.store(in: &links)
    }

    /// A saved search can ask for what is in the picture too.
    private var isSourceInWords: Bool {
        if case .saved(let id) = source, let search = saved.first(where: { $0.id == id }) { SearchText(search.filter.text).needsWords } else { false }
    }
    /// Whether photos may be missing from a search because the Mac has not looked at them yet.
    var isMissingWords: Bool { describer.left > 0 && (SearchText(filter.text).needsWords || isSourceInWords) }

    private func keep(_ value: Any, _ key: String) { if onlyRoot == nil { Storage.defaults.set(value, forKey: key) } }

    // MARK: Finding photos

    private var root: URL { onlyRoot ?? book.root }
    private var picked: [URL] { onlyRoot == nil ? extraRoots.filter { !Self.isSame($0, book.root) } : [] }

    /// The one that was chosen in the sidebar.
    var shownFolder: URL? {
        switch source {
        case .shoot(let folder), .folder(let folder): folder
        default: nil
        }
    }

    private func isChosen(_ shoot: ShootFolder) -> Bool {
        switch source {
        case .shoot(let folder): shoot.folder == folder
        case .folder(let folder): Self.isPart(shoot, of: folder)
        default: false
        }
    }

    nonisolated private static func isPart(_ shoot: ShootFolder, of folder: URL) -> Bool { shoot.folder == folder || shoot.folder.path.hasPrefix(folder.path + "/") }

    /// Whether a shoot came with a folder that was added, and is not among those in the folder for shoots.
    func isAdded(_ shoot: ShootFolder) -> Bool { isElsewhere(shoot.folder) && extraRoots.contains { Self.isPart(shoot, of: $0) } }

    /// Everything that a folder which was added holds.
    func shoots(in folder: URL) -> [ShootFolder] { shoots.filter { Self.isPart($0, of: folder) } }

    /// Such a folder is one shoot, or shows all shoots in it.
    func source(of folder: URL) -> Source { shoots(in: folder).contains { $0.folder != folder } ? .folder(folder) : .shoot(folder) }

    /// Lists the shoots before the library is opened for the first time, without opening a single photo.
    func lookAhead() { if !hasLooked, looking == nil { refresh(onlyLists: true) } }

    /// Looks for new shoots and photos. What was found before stays on screen in the meantime.
    func refresh() { refresh(onlyLists: false) }

    private func refresh(onlyLists: Bool) {
        looking?.cancel()
        looking = Task(priority: .userInitiated) {
            var found = await Self.shoots(in: root, and: picked)
            guard !Task.isCancelled else { return }
            if shoots != found { shoots = found }
            records = records.filter { folder, _ in found.contains { $0.folder == folder } }
            if case .shoot(let folder) = source, extraRoots.contains(folder) { source = self.source(of: folder) }
            if case .folder(let folder) = source { source = self.source(of: folder) }
            // What was asked for does not wait for all others.
            let chosen = found.filter(isChosen), hasNew = chosen.contains { records[$0.folder] == nil }
            found = chosen + found.filter { !chosen.contains($0) }
            // Names and marks first, for every shoot. That takes a moment even for many thousand photos.
            for (index, shoot) in found.enumerated() {
                let listed = await Self.list(shoot, shoot.inside(found), cache, records[shoot.folder] ?? [])
                guard !Task.isCancelled else { return }
                records[shoot.folder] = listed.records
                checks.merge(listed.checks) { now, _ in now }
                if hasNew, index + 1 == chosen.count {
                    desk.know(checks)
                    if !hasLooked { hasLooked = true }
                    if feed == nil, isOpening { isOpening = false }
                    arrange()
                }
            }
            desk.know(checks)
            if !hasLooked { hasLooked = true }
            if feed == nil, isOpening { isOpening = false }
            arrange()
            guard !onlyLists else { return }
            hasRead = true
            // Then what the camera wrote, which means opening each new photo once.
            let all = records.values.reduce(0) { $0 + $1.count { $0.facts == nil } }
            var done = 0
            for shoot in found where records[shoot.folder]?.contains(where: { $0.facts == nil }) == true {
                if all > 50 { reading = (done, all) }
                done += records[shoot.folder]?.count { $0.facts == nil } ?? 0
                await readFacts(of: shoot)
                guard !Task.isCancelled else { return }
                arrange()
            }
            if reading != nil { reading = nil }
            for shoot in found { await describer.know(records[shoot.folder] ?? [], of: shoot) }
        }
    }

    /// Reads the shoots a while after the start, so that the Mac can describe new photos without the library ever being opened.
    func lookQuietly() {
        Task {
            try? await Task.sleep(for: .seconds(30))
            if !hasRead, !isOpen, describer.choices.isOn { refresh() }
        }
    }

    /// The last photo of the newest shoot, also before the library was opened for the first time.
    func newest() async -> CullItem? {
        for shoot in shoots.isEmpty ? await Self.shoots(in: root, and: picked) : shoots {
            if let last = await Self.list(shoot, shoot.inside(shoots), cache, records[shoot.folder] ?? []).records.last { return CullItem(last) }
        }
        return nil
    }

    /// The photos of one shoot, in the order they were taken.
    func photos(in folder: URL) async -> [PhotoRecord] {
        let shoot = ShootFolder(folder: folder)
        let listed = await Self.list(shoot, shoot.inside(shoots), cache, records[folder] ?? [])
        records[folder] = listed.records
        checks.merge(listed.checks) { now, _ in now }
        await readFacts(of: shoot)
        return records[folder] ?? []
    }

    private func readFacts(of shoot: ShootFolder) async {
        let missing = (records[shoot.folder] ?? []).filter { $0.facts == nil }
        guard !missing.isEmpty else { return }
        let facts = await Self.facts(of: missing)
        guard !facts.isEmpty, var now = records[shoot.folder] else { return }
        for index in now.indices { now[index].facts = now[index].facts ?? facts[now[index].id] }
        now.sort { ($0.date, $0.id.path) < ($1.date, $1.id.path) }
        records[shoot.folder] = now
        save(shoot)
    }

    private func save(_ shoot: ShootFolder) {
        let entries = (records[shoot.folder] ?? []).compactMap { record in
            record.facts.map { (record.id, FactsCache.Entry(size: record.size, modified: record.modified, facts: $0, check: checks[record.id])) }
        }
        let cache = cache
        Task.detached(priority: .utility) { try? cache.save(Dictionary(entries) { $1 }, of: shoot) }
    }

    nonisolated private static func shoots(in root: URL, and picked: [URL]) async -> [ShootFolder] {
        // One list, however many folders it comes from.
        var seen: Set<String> = []
        return (ShootFolder.list(in: root) + picked.flatMap(ShootFolder.picked)).filter { seen.insert($0.folder.resolvingSymlinksInPath().path).inserted }
            .sorted { ($0.day ?? "", $1.name) > ($1.day ?? "", $0.name) }
    }

    nonisolated private static func list(_ shoot: ShootFolder, _ inner: [ShootFolder], _ cache: FactsCache, _ known: [PhotoRecord]) async
        -> (records: [PhotoRecord], checks: [URL: PhotoCheck]) {
        var records = shoot.photos(outside: inner)
        let old = Dictionary(known.map { ($0.id, $0) }) { $1 }
        let entries = records.allSatisfy { old[$0.id]?.facts != nil && old[$0.id]?.size == $0.size } ? [:] : cache.entries(of: shoot)
        var checks: [URL: PhotoCheck] = [:]
        for index in records.indices {
            let record = records[index]
            if let entry = entries[record.id], entry.size == record.size, abs(entry.modified.timeIntervalSince(record.modified)) < 1 {
                records[index].facts = entry.facts
                checks[record.id] = entry.check
            } else if let before = old[record.id], before.size == record.size {
                records[index].facts = before.facts
            }
        }
        records.sort { ($0.date, $0.id.path) < ($1.date, $1.id.path) }
        return (records, checks)
    }

    /// Reads the start of each photo, several at once: about half a millisecond each on an internal drive.
    nonisolated static func facts(of records: [PhotoRecord]) async -> [URL: PhotoFacts] {
        let workers = 6
        return await withTaskGroup(of: [(URL, PhotoFacts)].self) { group in
            for worker in 0..<workers {
                group.addTask(priority: .utility) {
                    stride(from: worker, to: records.count, by: workers).compactMap { index in
                        guard !Task.isCancelled else { return nil }
                        // A RAW says more than its JPEG. A photo nothing can be read from is not tried again and again.
                        let record = records[index], file = record.files.first(where: PhotoKinds.isRaw) ?? record.files[0]
                        return (record.id, PhotoFile(file)?.facts ?? PhotoFacts())
                    }
                }
            }
            return await group.reduce(into: [:]) { all, some in for (id, facts) in some { all[id] = facts } }
        }
    }

    /// A photo that has just come from the camera.
    func arrived(_ record: PhotoRecord) {
        guard let shoot = shoot(of: record.id) else {
            // The first photo of a new shoot makes its folder.
            if hasLooked { refresh() }
            return
        }
        var list = records[shoot.folder] ?? []
        if let index = list.firstIndex(where: { $0.id == record.id }) { list[index] = record } else { list.append(record) }
        records[shoot.folder] = list
        // What is kept holds the whole shoot, so writing it for each photo would take ever longer.
        saveSoon(shoot.folder)
        Task { await describer.know([record], of: shoot) }
        if isOpen { arrange(after: 0.2) }
    }

    // MARK: Imports

    /// An import has saved this file. What has come is taken in once a second, so that culling can begin while the rest is copied.
    func saved(_ file: URL, into shoot: Shoot) {
        if Date().timeIntervalSince(lastImportTime) > 300 { lastImport = [] }
        lastImportTime = Date()
        arrivals.append((file, shoot.folder))
        // An import can go to another place than the shoots of the camera.
        if onlyRoot == nil, !isShown(shoot.root) {
            extraRoots.append(shoot.root)
            keep(extraRoots.map(\.path), "libraryFolders")
        }
        guard taking == nil else { return }
        taking = Task {
            while !arrivals.isEmpty {
                try? await Task.sleep(for: .seconds(1))
                let new = Dictionary(grouping: arrivals, by: \.folder)
                arrivals = []
                for (folder, files) in new { await take(files.map(\.file), from: folder) }
                if feed == nil { if isOpen { arrange() } } else { feedDesk() }
            }
            keep(lastImport.map(\.path), "lastImport")
            taking = nil
        }
    }

    private func isShown(_ folder: URL) -> Bool { ([root] + extraRoots).contains { Self.isSame($0, folder) } }

    private static func isSame(_ a: URL, _ b: URL) -> Bool { a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path }

    private func take(_ files: [URL], from folder: URL) async {
        func listed() -> URL? { shoots.first { $0.folder.lastPathComponent == folder.lastPathComponent && Self.isSame($0.folder, folder) }?.folder }
        if listed() == nil { shoots = await Self.shoots(in: root, and: picked) }
        // The same folder can be written in two ways, so only the part inside it is compared.
        let home = listed() ?? folder, names = Set(files.map { $0.path.dropFirst(folder.path.count) })
        for photo in await photos(in: home) where photo.files.contains(where: { names.contains($0.path.dropFirst(home.path.count)) }) {
            lastImport.insert(photo.id)
        }
    }

    func record(_ photo: URL) -> PhotoRecord? {
        shoot(of: photo).flatMap { records[$0.folder]?.first { $0.id == photo } }
    }

    /// The innermost one, as a folder that was added can have shoots inside.
    func shoot(of photo: URL) -> ShootFolder? {
        shoots.filter { photo.path.hasPrefix($0.folder.path + "/") }.max { $0.folder.path.count < $1.folder.path.count }
    }

    /// Names what is shown, in the grid and while culling.
    var title: String {
        switch source {
        case .all: return loc("All Photos")
        case .lastImport: return loc("Last Import")
        case .picks: return loc("Picks")
        case .unrated: return loc("Unrated")
        case .rejected: return loc("Rejected")
        case .shoot(let folder), .folder(let folder): return ShootFolder(folder: folder).title
        case .saved(let id): return saved.first { $0.id == id }?.name ?? loc("Search")
        }
    }

    /// The shoot of a photo, where the title does not name it already.
    func shootTitle(of photo: URL) -> String? {
        if case .shoot = source { return nil }
        return shoot(of: photo)?.title
    }

    /// For Lightroom Classic, which keeps a collection for each shoot and set.
    func shoot(for photo: URL) -> Shoot {
        let folder = shoot(of: photo) ?? ShootFolder(folder: photo.deletingLastPathComponent())
        return Shoot(name: folder.title, set: folder.set(of: photo), day: folder.day ?? Shoot.day(of: record(photo)?.date ?? Date()),
                     root: folder.folder.deletingLastPathComponent(), sendsToLightroom: true)
    }

    // MARK: Folders

    /// Keeps the shoots of a folder in the list after new ones go to another place.
    func stillShow(_ folder: URL) {
        guard onlyRoot == nil, !isShown(folder), ShootFolder.picked(folder).contains(where: { $0.day != nil || $0.hasPhotos() }) else { return }
        extraRoots.append(folder)
        keep(extraRoots.map(\.path), "libraryFolders")
        if hasLooked { refresh() }
    }

    /// The free version keeps the photos that are here, and gets no new ones.
    @Published var isBasic = false
    /// Opens the window that sells Premium.
    var offer: () -> Void = {}

    func addFolder() {
        guard !isBasic else { return offer() }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Add")
        panel.message = loc("Choose a folder of photos to look through, cull and rate in the library.")
        // Never remembered: photos only leave their place if that is asked for each time.
        let moves = NSButton(checkboxWithTitle: loc("Move the folder into your Clickstop folder"), target: nil, action: nil)
        let hint = NSTextField(labelWithString: loc("It goes to \(rootName). Otherwise the photos stay where they are."))
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        // Under the words, not under the box.
        let lower = NSStackView(views: [hint])
        lower.edgeInsets.left = 20
        let options = NSStackView(views: [moves, lower])
        options.orientation = .vertical
        options.alignment = .leading
        options.spacing = 4
        options.edgeInsets = NSEdgeInsets(top: 14, left: 20, bottom: 14, right: 20)
        options.frame.size = options.fittingSize
        if onlyRoot == nil {
            panel.accessoryView = options
            panel.isAccessoryViewDisclosed = true
        }
        guard panel.runModal() == .OK else { return }
        add(panel.urls, moves: moves.state == .on)
    }

    /// "~/Pictures/OpenTether"
    var rootName: String { Sandbox.short(root) }

    /// Shows folders of photos where they are, and opens the first one.
    /// - Parameter moves: whether to ask right away under which name each should move into the folder for shoots.
    func add(_ folders: [URL], moves: Bool = false) {
        guard onlyRoot == nil, !folders.isEmpty else { return }
        guard !isBasic else { return offer() }
        FolderAccess.shared.keep(folders)
        stopCulling()
        filter = PhotoFilter()
        isOpen = true
        isOpening = true
        Task {
            let shown = await Self.shoots(in: root, and: picked)
            var opened: [Source] = [], added: [ShootFolder] = []
            for folder in folders.map(ShootFolder.written) {
                let path = folder.resolvingSymlinksInPath().path + "/"
                if Self.isSame(folder, root) { continue }
                // One that is here already is only opened, and so is the shoot that a set belongs to.
                if !extraRoots.contains(where: { Self.isSame($0, folder) }), let same = shown.first(where: { Self.isSame($0.folder, folder) || $0.day != nil && path.hasPrefix($0.folder.resolvingSymlinksInPath().path + "/") }) {
                    opened.append(.shoot(same.folder))
                    added.append(same)
                    continue
                }
                if !isShown(folder) { extraRoots.append(folder) }
                let found = await Self.shoots(pickedIn: folder)
                opened.append(found.map(\.folder) == [folder] ? .shoot(folder) : .folder(folder))
                added += found
            }
            keep(extraRoots.map(\.path), "libraryFolders")
            source = opened.first ?? .all
            refresh()
            if moves { await askToMove(added) }
        }
    }

    nonisolated private static func shoots(pickedIn folder: URL) async -> [ShootFolder] { ShootFolder.picked(folder) }

    /// Takes a folder off the list. The folder itself stays as it is, and its marks are there when it comes back.
    func removeFolder(_ folder: URL) {
        if let shownFolder, Self.isPart(ShootFolder(folder: shownFolder), of: folder) { source = .all }
        extraRoots.removeAll { $0 == folder }
        keep(extraRoots.map(\.path), "libraryFolders")
        refresh()
    }

    // MARK: Moving a folder

    /// Whether a folder is outside the one for shoots, so that it could move there.
    func isElsewhere(_ folder: URL) -> Bool { onlyRoot == nil && !(folder.path + "/").hasPrefix(root.path + "/") }

    /// Asks under which names folders should move into the folder for shoots. Nothing happens before the answer.
    func askToMove(_ shoots: [ShootFolder]) async {
        guard onlyRoot == nil, !isMoving else { return }
        var moves = FolderMoves(root: root), known = self.shoots
        if known.isEmpty { known = await Self.shoots(in: root, and: picked) }
        // What is inside another folder goes first.
        for shoot in shoots.sorted(by: { $0.folder.path.count > $1.folder.path.count }) where isElsewhere(shoot.folder) {
            let left = shoot.inside(known).filter { inner in !shoots.contains(inner) }
            if let reason = FolderMoves.reasonToStay(shoot.folder, root: root, current: book.current?.folder) ?? (left.isEmpty ? nil : loc("It holds \u{201C}\(left[0].title)\u{201D}, which the library shows by itself. Move that one first.")) {
                moves.staying.append(.init(name: shoot.folder.lastPathComponent, reason: reason))
                continue
            }
            let photos = await photos(in: shoot.folder)
            moves.add(shoot, day: shoot.day ?? photos.map(\.day).min(), photos: photos.count)
        }
        if !moves.items.isEmpty || !moves.staying.isEmpty { toMove = moves }
    }

    /// Moves folders, one after another. Marks, drawings, captions and all else in them go along.
    func move(_ moves: FolderMoves) {
        toMove = nil
        run(moves.items.map { ($0.folder, moves.place(of: $0)) }, roots: nil)
    }

    /// A move that was made, for Undo and Redo.
    private struct Moved {
        var steps: [(old: URL, new: URL)]
        /// Folders that left the list with it.
        var roots: [URL]
    }

    /// Puts a step into the Edit menu that takes a move back, or makes it again.
    private func offer(_ moved: Moved, isBack: Bool) {
        guard !moved.steps.isEmpty else { return }
        marks.undo?.registerUndo(withTarget: mover) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if isBack { self.run(moved.steps.reversed().map { ($0.new, $0.old) }, roots: moved.roots, again: moved) } else { self.run(moved.steps, roots: nil, again: moved) }
                // Now, as only what comes while a step is taken back counts as its opposite.
                self.offer(moved, isBack: !isBack)
            }
        }
        marks.undo?.setActionName(moved.steps.count == 1 ? loc("Move Folder") : loc("Move \(moved.steps.count) Folders"))
    }

    /// - Parameters:
    ///   - roots: for taking a move back, the folders that left the list with it.
    ///   - again: the move that is taken back or made again.
    private func run(_ steps: [(old: URL, new: URL)], roots: [URL]?, again: Moved? = nil) {
        guard !isMoving else { return }
        isMoving = true
        let before = extraRoots
        mover.run { [self] in
            var done: [(old: URL, new: URL)] = [], report = MoveProgress.Report(isUndo: roots != nil)
            for (index, step) in steps.enumerated() {
                // A folder never takes along what was to move by itself and could not.
                if steps[..<index].contains(where: { inner in !done.contains { $0.old == inner.old } && inner.old.path.hasPrefix(step.old.path + "/") }) { continue }
                mover.begin(step.old.lastPathComponent, index, of: steps.count)
                do {
                    let (place, isAlsoThere) = try await relocate(step.old, to: step.new)
                    done.append((step.old, place))
                    report.places.append(place)
                    if isAlsoThere { report.leftovers.append(step.old.lastPathComponent) }
                } catch is CancellationError {
                    report.isStopped = true
                    break
                } catch {
                    report.problems.append(loc("\u{201C}\(step.old.lastPathComponent)\u{201D} is still where it was. \(error.localizedDescription)"))
                }
            }
            if !done.isEmpty {
                if let roots { extraRoots += roots.filter { !isShown($0) } } else {
                    extraRoots = await Self.stillNeeded(extraRoots, without: done.map(\.old))
                }
                keep(extraRoots.map(\.path), "libraryFolders")
                shoots = await Self.shoots(in: root, and: picked)
                if case .folder(let shown) = source, !extraRoots.contains(shown) { source = done.count == 1 ? .shoot(done[0].new) : .all }
                refresh()
            }
            if let again {
                if done.count < steps.count {
                    // What could not be taken back can be tried again. A move that was not made again needs no step.
                    marks.undo?.removeAllActions(withTarget: mover)
                    let isBack = roots != nil
                    func isDone(_ step: (old: URL, new: URL)) -> Bool { done.contains { $0.old == (isBack ? step.new : step.old) } }
                    offer(Moved(steps: again.steps.filter(isDone), roots: again.roots), isBack: !isBack)
                    if isBack { offer(Moved(steps: again.steps.filter { !isDone($0) }, roots: again.roots), isBack: true) }
                }
            } else {
                offer(Moved(steps: done, roots: before.filter { !extraRoots.contains($0) }), isBack: true)
            }
            isMoving = false
            return report
        }
    }

    /// Folders that are gone, or have nothing left to show once their shoots have moved, leave the list.
    nonisolated private static func stillNeeded(_ roots: [URL], without moved: [URL]) async -> [URL] {
        roots.filter { root in
            guard moved.contains(where: { $0 == root || $0.path.hasPrefix(root.path + "/") }) else { return true }
            return !moved.contains(root) && ShootFolder(folder: root).hasPhotos()
        }
    }

    /// - Returns: the folder's new place, and whether the original is still at the old one too.
    private func relocate(_ old: URL, to new: URL) async throws -> (place: URL, isAlsoThere: Bool) {
        let move = FolderMove(from: old, to: new)
        // Before anything else, as marks of the shoot that has this name must not be touched.
        try move.check()
        let copy = move.staysOnDrive ? nil : try await Self.copy(move, mover)
        // The marks are kept for both places until the folder has arrived, so that they survive whatever happens now.
        try marks.copy(from: old, to: new)
        do { try move.place(copy ?? old) } catch {
            if !FolderMove.isTaken(new) { marks.forget(new) }
            if let copy { PhotoStore.discard(copy) }
            throw error
        }
        // As the list writes it.
        let place = ShootFolder.list(in: new.deletingLastPathComponent()).first { Self.isSame($0.folder, new) }?.folder ?? new
        if place.path != new.path { marks.forget(new) }
        if place.path != new.path || copy != nil { try marks.copy(from: old, to: place) }
        stopCulling()
        take(old, to: place)
        describer.move(ShootFolder(folder: old), to: ShootFolder(folder: place))
        let isGone = copy == nil || move.trashOriginal()
        if isGone {
            marks.forget(old)
            describer.forget(ShootFolder(folder: old))
        }
        book.forget(old)
        return (place, !isGone)
    }

    nonisolated private static func copy(_ move: FolderMove, _ mover: MoveProgress) async throws -> URL {
        // What a copy left behind that was cut off by a power cut or a forced end.
        PhotoStore.clearLeftovers(in: move.new.deletingLastPathComponent())
        return try move.copy { part in Task { @MainActor in mover.reach(part) } }
    }

    /// What was read from the photos holds at their new place too.
    private func take(_ old: URL, to new: URL) {
        let start = old.path + "/"
        func moved(_ file: URL) -> URL { file.path.hasPrefix(start) ? URL(fileURLWithPath: new.path + "/" + file.path.dropFirst(start.count)) : file }
        records[new] = records.removeValue(forKey: old)?.map { PhotoRecord(id: moved($0.id), files: $0.files.map(moved), size: $0.size, modified: $0.modified, facts: $0.facts) }
        for (photo, check) in checks where photo.path.hasPrefix(start) {
            checks[moved(photo)] = check
            checks[photo] = nil
        }
        checksToKeep.remove(old)
        lastImport = Set(lastImport.map(moved))
        keep(lastImport.map(\.path), "lastImport")
        if records[new] != nil { save(ShootFolder(folder: new)) }
        // At once, or the folder would look empty until everything is read again.
        counts.shoots[new] = counts.shoots[old]
        if let index = shoots.firstIndex(where: { $0.folder == old }) { shoots[index] = ShootFolder(folder: new) }
        if source == .shoot(old) { source = .shoot(new) }
    }

    // MARK: Choosing what to show

    /// Everything that decides what shows, taken along to the background.
    private struct Question: Sendable {
        var shoots: [ShootFolder]
        var records: [URL: [PhotoRecord]]
        var marks: [String: PhotoMarks]
        var checks: [URL: PhotoCheck]
        var words: [URL: SearchWords]
        var taste: Taste
        var lastImport: Set<URL>
        var isLastImport = false
        /// Only this shoot, shown by its sets.
        var folder: URL?
        /// Only the shoots in this folder.
        var within: URL?
        var filters: [PhotoFilter]
        var order: Order
        var pause: Double?
        var before: [Part]
    }

    private struct Part: Equatable, Sendable {
        var id: String, day: String, title: String, detail: String
        var records: [PhotoRecord]
        var groups: PhotoGroups
    }

    private struct Answer: Sendable {
        /// Nil if nothing else shows than before.
        var parts: [Part]? = []
        var counts = Counts()
        var sets: [String] = []
        var cameras: [String] = [], lenses: [String] = []
    }

    func arrange(after delay: Double = 0) {
        arranging?.cancel()
        arranging = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            var question = Question(shoots: shoots, records: records, marks: marks.all, checks: checks, words: describer.words, taste: taste.current, lastImport: lastImport,
                                    filters: [filter], order: order, pause: pauses, before: parts)
            var own = PhotoFilter()
            switch source {
            case .all: break
            case .lastImport: question.isLastImport = true
            case .picks: own.flags = [.pick]
            case .unrated: own.onlyUnrated = true
            case .rejected: own.flags = [.reject]
            case .shoot(let folder): question.folder = folder
            case .folder(let folder): question.within = folder
            case .saved(let id): own = saved.first { $0.id == id }?.filter ?? own
            }
            question.filters.append(own)
            let answer = await Self.answer(question)
            guard !Task.isCancelled else { return }
            show(answer)
        }
    }

    private func show(_ answer: Answer) {
        if let parts = answer.parts {
            var start = 0
            var shelves: [Shelf] = []
            for part in parts {
                shelves.append(Shelf(id: part.id, day: part.day, title: part.title, detail: part.detail, items: part.records.map { CullItem($0) }, groups: part.groups, start: start))
                start += part.records.count
            }
            self.parts = parts
            version += 1
            items = shelves.flatMap(\.items)
            places = Dictionary(items.enumerated().map { ($1.id, $0) }) { first, _ in first }
            self.shelves = shelves
        }
        if counts != answer.counts { counts = answer.counts }
        if sets != answer.sets { sets = answer.sets }
        if cameras != answer.cameras { cameras = answer.cameras }
        if lenses != answer.lenses { lenses = answer.lenses }
        let left = selection.filter { places[$0] != nil }
        if left != selection { selection = left }
        if let active, places[active] == nil { self.active = nil }
    }

    nonisolated private static func answer(_ question: Question) async -> Answer {
        var answer = Answer()
        var found: [Part] = [], days: [DayPart] = []
        let isTimed = question.order == .oldest || question.order == .newest
        func add(_ records: [PhotoRecord], of shoot: ShootFolder, day: String, set: String) {
            found.append(Part(id: "\(shoot.folder.path)/\(set) \(day)", day: day, title: set.isEmpty ? shoot.title : set,
                              detail: Self.detail(day: shoot.day ?? day, records), records: records,
                              groups: PhotoGroups(records, pause: isTimed ? question.pause : nil)))
        }
        var cameras: Set<String> = [], lenses: Set<String> = []
        // What was typed is read once and not for every photo.
        let filters = question.filters.filter { !$0.isEmpty }.map { (filter: $0, text: SearchText($0.text)) }
        for shoot in question.shoots {
            let records = question.records[shoot.folder] ?? []
            answer.counts.shoots[shoot.folder] = records.count
            answer.counts.all += records.count
            let isWithin = question.within.map { isPart(shoot, of: $0) } ?? true
            var fitting: [PhotoRecord] = []
            for record in records {
                if Task.isCancelled { return answer }
                let marks = question.marks[record.id.path] ?? PhotoMarks()
                switch marks.flag {
                case .pick: answer.counts.picks += 1
                case .reject: answer.counts.rejected += 1
                case nil: if marks.stars == 0 { answer.counts.unrated += 1 }
                }
                let isLast = question.lastImport.contains(record.id)
                if isLast { answer.counts.lastImport += 1 }
                guard question.folder == nil || question.folder == shoot.folder, isWithin, !question.isLastImport || isLast else { continue }
                if let camera = record.facts?.camera { cameras.insert(camera) }
                if let lens = record.facts?.lens { lenses.insert(lens) }
                let remarks = filters.contains(where: \.filter.onlyWithRemarks) ? question.checks[record.id]?.remarks() ?? [] : []
                if filters.allSatisfy({ $0.filter.matches(record, marks: marks, in: shoot, remarks: remarks, words: question.words[record.id], text: $0.text) }) { fitting.append(record) }
            }
            if question.folder == shoot.folder { answer.sets = Array(Set(records.map { shoot.set(of: $0.id) })).filter { !$0.isEmpty }.sorted() }
            guard !fitting.isEmpty else { continue }
            switch question.order {
            case .oldest, .taste: break
            case .newest: fitting.reverse()
            case .name: fitting.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            case .stars:
                let stars = Dictionary(fitting.map { ($0.id, question.marks[$0.id.path]?.stars ?? 0) }) { $1 }
                fitting.sort { (stars[$1.id] ?? 0, $0.date, $0.id.path) < (stars[$0.id] ?? 0, $1.date, $1.id.path) }
            }
            if question.order == .taste {
                // Photos nobody has looked at closely yet come last.
                let known = fitting.filter { question.checks[$0.id] != nil }, traits = known.map { Traits(question.checks[$0.id]!, order: nil) }
                let scores = Dictionary(zip(known.map(\.id), question.taste.scores(of: traits))) { $1 }
                fitting.sort { (scores[$1.id] ?? -.infinity, $0.date, $0.id.path) < (scores[$0.id] ?? -.infinity, $1.date, $1.id.path) }
            }
            // One shoot is shown by its sets, everything else by day and then by shoot.
            if question.folder != nil {
                let sets: [String: [PhotoRecord]] = Dictionary(grouping: fitting) { shoot.set(of: $0.id) }
                for set in sets.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                    add(sets[set] ?? [], of: shoot, day: "", set: set)
                }
            } else {
                days += DayPart.parts(fitting, of: shoot)
            }
        }
        for part in DayPart.sorted(days, question.order == .oldest ? .oldest : question.order == .newest ? .newest : .asListed) {
            add(part.photos, of: part.shoot, day: part.day, set: "")
        }
        answer.parts = found == question.before ? nil : found
        answer.cameras = cameras.sorted()
        answer.lenses = lenses.sorted()
        return answer
    }

    /// "December 24, 16:41 to 17:30"
    nonisolated private static func detail(day: String, _ photos: [PhotoRecord]) -> String {
        guard !day.isEmpty else { return "" }
        // The camera's clock is read as UTC. A file's own date says when it was copied, not when it was taken.
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = TimeZone(identifier: "UTC")!
        let taken = photos.compactMap(\.facts?.taken)
        guard let first = taken.min()?.formatted(style), let last = taken.max()?.formatted(style) else { return title(ofDay: day) }
        return "\(title(ofDay: day)), \(first == last ? first : loc("\(first) to \(last)"))"
    }

    /// "December 24" or "Thursday, December 24, 2026", in the Mac's own way of writing.
    nonisolated static func title(ofDay day: String, isLong: Bool = false, hasYear: Bool = false) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return day }
        if hasYear { return date.formatted(.dateTime.day().month(.wide).year()) }
        return date.formatted(isLong ? .dateTime.weekday(.wide).day().month(.wide).year() : .dateTime.day().month(.wide))
    }

    /// What shows, under one heading for each day.
    var days: [Day] {
        shelves.reduce(into: []) { days, shelf in
            if days.last?.id == shelf.day { days[days.count - 1].shelves.append(shelf) } else { days.append(Day(id: shelf.day, shelves: [shelf])) }
        }
    }

    /// The longest pause inside a group.
    func follow(_ choices: CullChoices) {
        desk.follow(choices)
        guard pauses != choices.pause else { return }
        pauses = choices.pause
        arrange()
    }

    /// Call when marks have changed.
    func marksChanged() {
        // A photo must not leave the screen under the hand that marks it.
        if isOpen, !isCulling { arrange(after: 0.05) }
    }

    var count: Int { items.count }
    var isFiltered: Bool { !filter.isEmpty }

    func save(_ filter: PhotoFilter, as name: String) {
        let new = Saved(name: name, filter: filter)
        saved.append(new)
        keepSaved()
        self.filter = PhotoFilter()
        source = .saved(new.id)
    }

    func removeSaved(_ id: UUID) {
        guard let place = saved.firstIndex(where: { $0.id == id }) else { return }
        if source == .saved(id) { source = .all }
        let search = saved.remove(at: place)
        keepSaved()
        marks.undo?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated { library.bringBack(search, at: place) }
        }
        marks.undo?.setActionName(loc("Remove Search"))
    }

    private func bringBack(_ search: Saved, at place: Int) {
        saved.insert(search, at: min(place, saved.count))
        keepSaved()
        marks.undo?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated { library.removeSaved(search.id) }
        }
        marks.undo?.setActionName(loc("Remove Search"))
    }

    private func keepSaved() { if let data = try? JSONEncoder().encode(saved) { keep(data, "savedSearches") } }

    // MARK: Selecting

    var selectedItems: [CullItem] { selection.compactMap { places[$0] }.sorted().map { items[$0] } }
    func place(of photo: URL) -> Int? { places[photo] }
    var activeItem: CullItem? { (active ?? selection.first).flatMap { places[$0] }.map { items[$0] } }

    func select(_ photos: Set<URL>) {
        selection = photos
        active = photos.first
        anchor = active
    }

    func selectAll() {
        selection = Set(items.map(\.id))
        active = active ?? items.first?.id
    }

    /// As in the Finder: Command adds or takes away one, Shift goes as far as here.
    func click(_ photo: URL, _ keys: NSEvent.ModifierFlags) {
        if keys.contains(.shift), let from = (anchor ?? active).flatMap({ places[$0] }), let to = places[photo] {
            let run = Set(items[min(from, to)...max(from, to)].map(\.id))
            selection = keys.contains(.command) ? selection.union(run) : run
        } else if keys.contains(.command) {
            if selection.remove(photo) == nil { selection.insert(photo) }
            anchor = photo
        } else {
            selection = [photo]
            anchor = photo
        }
        active = photo
    }

    /// - Parameter columns: how many photos are beside each other.
    func move(_ direction: Direction, columns: Int, extends: Bool) {
        guard let place = active.flatMap({ places[$0] }) else {
            if let first = items.first { select([first.id]) }
            return
        }
        guard let target = target(from: place, direction, columns) else { return }
        let photo = items[target].id
        if extends { click(photo, .shift) } else { click(photo, []) }
    }

    enum Direction { case left, right, up, down, first, last }

    /// Up and down stay in the same column, also from one shoot to the next.
    private func target(from place: Int, _ direction: Direction, _ columns: Int) -> Int? {
        switch direction {
        case .first: return 0
        case .last: return items.count - 1
        case .left: return place > 0 ? place - 1 : nil
        case .right: return place + 1 < items.count ? place + 1 : nil
        case .up, .down:
            guard let index = shelves.firstIndex(where: { $0.start + $0.items.count > place }) else { return nil }
            let shelf = shelves[index], inside = place - shelf.start, column = inside % columns
            if direction == .down {
                if inside + columns < shelf.items.count { return place + columns }
                // The last row may be shorter.
                if inside / columns < (shelf.items.count - 1) / columns { return shelf.start + shelf.items.count - 1 }
                guard shelves.indices.contains(index + 1) else { return nil }
                return shelves[index + 1].start + min(column, shelves[index + 1].items.count - 1)
            }
            if inside >= columns { return place - columns }
            guard index > 0 else { return nil }
            let above = shelves[index - 1], rows = (above.items.count - 1) / columns
            return above.start + min(rows * columns + column, above.items.count - 1)
        }
    }

    // MARK: Marking

    /// Runs one action on every selected photo, as a single step to undo.
    /// - Parameter isExact: whether a mark stays that is there already.
    func run(_ action: MarkAction, isExact: Bool = false) {
        let photos = selectedItems
        guard !photos.isEmpty else { return }
        if action == .lightroom { return sendToLightroom(photos.map(\.record)) }
        if action == .finder { return NSWorkspace.shared.activateFileViewerSelecting(photos.flatMap(\.record.files)) }
        guard action.marks else { return }
        let button = MarkButton(action)
        // If all have it already, it is taken away, as with one photo.
        let takesAway = !isExact && photos.allSatisfy { button.press(on: marks[$0.id]).marks != MarkButton.run([action], on: marks[$0.id]).marks }
        let new = photos.map { ($0.id, MarkButton.run([action], on: marks[$0.id], takesAway: takesAway).marks) }
        marks.set(Dictionary(new) { $1 }, name: photos.count == 1 ? action.title : loc("\(action.title), \(photos.count) Photos"))
    }

    /// Turns the selected photos on screen. Their files stay as they are.
    func turn(by degrees: Int) { marks.turn(selectedItems.map(\.id), by: degrees) }

    func mark(_ name: String, _ change: (inout PhotoMarks) -> Void) {
        var new: [URL: PhotoMarks] = [:]
        for photo in selection {
            var marks = marks[photo]
            change(&marks)
            new[photo] = marks
        }
        marks.set(new, name: new.count == 1 ? name : loc("\(name), \(new.count) Photos"))
    }

    // MARK: Culling

    /// Opens photos large: the selected ones if there are several, or else all that show, beginning with this one.
    func cull(from photo: URL? = nil) {
        let chosen = photo == nil && selection.count > 1 ? selectedItems : items
        guard let start = photo ?? active ?? chosen.first?.id, !chosen.isEmpty else { return }
        feed = nil
        desk.fill(chosen)
        desk.know(checks)
        isCulling = true
        desk.show(chosen.contains { $0.id == start } ? start : chosen[0].id)
    }

    /// Opens the selected photos large, as one picture.
    func combine() {
        let chosen = selectedItems
        guard chosen.count > 1 else { return }
        cull()
        let values = chosen.compactMap { PhotoSeries.exposure(of: $0.record) }
        desk.combine(chosen, as: (values.max() ?? 0) - (values.min() ?? 0) > 0.9 ? .bracket : .stack)
    }

    /// Opens the library at a shoot and starts.
    func open(_ folder: URL) { cull(.folder(folder), showing: .shoot(folder)) }

    /// Starts with the photos of the last import. Those still being copied join them.
    func cullLastImport() { cull(.lastImport, showing: .lastImport) }

    private func cull(_ new: Feed, showing source: Source) {
        if isCulling { stopCulling() }
        filter = PhotoFilter()
        self.source = source
        isOpen = true
        feed = new
        isOpening = true
        Task {
            if case .folder(let folder) = new { _ = await photos(in: folder) }
            if isOpen, self.source == source, feed != nil { feedDesk() }
            // The first photo of an import may still be on its way.
            if isOpening { try? await Task.sleep(for: .seconds(3)) }
            isOpening = false
        }
    }

    private func feedDesk() {
        let photos: [PhotoRecord]
        switch feed {
        case .folder(let folder): photos = records[folder] ?? []
        case .lastImport:
            photos = records.values.flatMap { $0 }.filter { lastImport.contains($0.id) }.sorted { ($0.date, $0.id.path) < ($1.date, $1.id.path) }
        case nil: return
        }
        guard !photos.isEmpty else { return }
        desk.know(checks)
        desk.fill(photos.map { CullItem($0) })
        isCulling = true
        isOpening = false
        if desk.current == nil { desk.show(at: 0) }
    }

    func stopCulling() {
        guard isCulling else { return }
        let last = desk.current?.id
        feed = nil
        isCulling = false
        desk.close()
        desk.fill([])
        arrange()
        if let last { click(last, []) }
    }

    /// Every picked photo of those being judged.
    var picks: [CullItem] { (isCulling ? desk.items : items).filter { marks[$0.id].flag == .pick } }

    /// Where photos go that are sent to someone.
    let sharing = ShareDesk()

    /// Copies the selected photos to another folder. While culling, the picks go, or the photo on show if there are none.
    func copyPhotos() {
        copy(isCulling ? (picks.isEmpty ? [desk.current].compactMap { $0 } : picks) : selectedItems)
    }

    /// - Returns: false if no folder was chosen.
    @discardableResult
    func copy(_ photos: [CullItem]) -> Bool {
        copier.copy(photos, marks: marks, words: { describer[$0] }) { [weak self] in self?.shoot(of: $0)?.folder.lastPathComponent ?? "" }
    }

    // MARK: Copy and paste

    /// Puts photos on the clipboard as files, which any app can take: a RAW together with its JPEG.
    func putOnClipboard(_ photos: [CullItem], _ board: NSPasteboard = .general) {
        let files = photos.flatMap(\.record.files)
        guard !files.isEmpty else { return }
        board.clearContents()
        board.writeObjects(files as [NSURL])
        copier.say(photos.count == 1 ? loc("1 photo ready to paste") : loc("\(photos.count) photos ready to paste"))
    }

    static func holdsFiles(_ board: NSPasteboard = .general) -> Bool { board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) }

    /// Copies what is on the clipboard into a shoot. The originals stay where they are, and no photo there is replaced.
    /// - Parameter folder: nil for the shoot that shows.
    func paste(into folder: URL? = nil, from board: NSPasteboard = .general) {
        guard !isBasic else { return offer() }
        guard copier.progress == nil, !isMoving else { return NSSound.beep() }
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        var target = folder
        if target == nil, case .shoot(let shown) = source { target = shown }
        guard let target else { return copier.say(loc("Choose a shoot in the sidebar, then paste")) }
        Task {
            let photos = await Self.photos(from: files)
            guard !photos.isEmpty else { return copier.say(loc("There are no photos on the clipboard")) }
            copier.paste(photos, into: target) { [weak self] in await self?.took($0, into: target) }
        }
    }

    nonisolated private static func photos(from files: [URL]) async -> [PhotoRecord] { PhotoRecord.photos(from: files) }

    private func took(_ result: PhotoCopies.Result, into folder: URL) async {
        guard !result.files.isEmpty else { return }
        marks.share(result.arrived)
        await describer.share(result.arrived, in: ShootFolder(folder: folder))
        marks.undo?.registerUndo(withTarget: copier) { [weak self] _ in MainActor.assumeIsolated { self?.takeBack(result) } }
        marks.undo?.setActionName(result.copied == 1 ? loc("Paste Photo") : loc("Paste \(result.copied) Photos"))
        refresh(onlyLists: true)
        await looking?.value
        await arranging?.value
        let new = Set(result.arrived.values.map(\.path))
        if source == .shoot(folder), !isCulling { select(Set(items.map(\.id).filter { new.contains($0.path) })) }
        // Then what the camera wrote, which can take longer.
        refresh()
    }

    /// Only the copies go, and to the Trash.
    private func takeBack(_ result: PhotoCopies.Result) {
        var left: [URL] = []
        for file in result.files where FileManager.default.fileExists(atPath: file.path) {
            do { try FileManager.default.trashItem(at: file, resultingItemURL: nil) } catch { left.append(file.deletingPathExtension()) }
        }
        marks.forget(copies: result.arrived.values.filter { copy in !left.contains { $0.path == copy.path } })
        copier.say(left.isEmpty ? loc("The copies are in the Trash") : loc("Some copies could not be moved to the Trash"))
        refresh()
    }

    // MARK: Suggestions

    /// Learns from the marks of every shoot in the library.
    func studyPastShoots() {
        Task { [self] in
            if !hasLooked {
                refresh()
                await looking?.value
            }
            taste.study(shoots.map { records[$0.folder] ?? [] }, pause: pauses, checks: checks, marks: marks) { [weak self] in self?.learned($0, of: $1) }
        }
    }

    func learned(_ check: PhotoCheck, of item: CullItem) {
        checks[item.id] = check
        if let shoot = shoot(of: item.id) { saveSoon(shoot.folder) }
    }

    /// Many come in a row, and are written together.
    private func saveSoon(_ folder: URL) {
        checksToKeep.insert(folder)
        guard keepingChecks == nil else { return }
        keepingChecks = Task {
            try? await Task.sleep(for: .seconds(5))
            let folders = checksToKeep
            (checksToKeep, keepingChecks) = ([], nil)
            for folder in folders { save(ShootFolder(folder: folder)) }
        }
    }
}

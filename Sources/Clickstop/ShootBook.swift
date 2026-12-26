import Foundation
import Shoots

/// Which shoot photos are filed under, and the ones before it.
@MainActor
final class ShootBook: ObservableObject {
    private struct Saved: Codable {
        var shoots: [Shoot] = []
        var lastUsed = Date.distantPast
        var root: URL?
        var naming: Naming?
        var nextCount: Int?
        var nextCounts: [String: Int]?
        /// The photographer and copyright for every shoot. Empty once they were taken out.
        var credit: PhotoNotes?
    }

    static let key = "shoots"

    /// Nil until a shoot is started. Photos then go to a folder for the day.
    @Published private(set) var current: Shoot?
    /// Newest first. The current shoot is the first one.
    @Published private(set) var recent: [Shoot]
    /// Whether the New shoot screen covers the shooting screen.
    @Published var isChoosing = false { didSet { if isChoosing { isDue = false } } }
    /// Whether to ask for a name as soon as there is a camera to shoot with. Before that, nobody knows what to answer.
    @Published var isDue = false

    /// The folder that was chosen for new shoots. Going on with an older shoot does not change it.
    @Published private var chosenRoot: URL?
    /// Not published: an import names thousands of photos, and each would draw the screen again.
    private var names = PhotoNames()
    private var saved: Saved
    /// The photographer and copyright that every shoot and import begins with.
    @Published private(set) var credit: PhotoNotes?

    /// Tests that run at the same time share what is kept, so one with a folder of its own keeps nothing.
    var keepsNothing = false

    init() {
        saved = Storage.defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        // What was tried out with another folder does not belong to this one.
        recent = Storage.isTryout ? saved.shoots.filter { $0.root.path == Storage.photos.path } : saved.shoots
        chosenRoot = Storage.isTryout ? nil : saved.root
        names = PhotoNames(naming: saved.naming ?? .standard, next: saved.nextCount, nextInShoot: saved.nextCounts ?? [:])
        // Before these were kept, they went from one shoot to the next.
        credit = (saved.credit ?? recent.lazy.compactMap { $0.notes?.credit }.first)?.credit
        // After a restart in the middle of a shoot, carry on. On another day, ask.
        if let last = recent.first, Date().timeIntervalSince(saved.lastUsed) < 12 * 3600 {
            current = credited(last)
        } else {
            isDue = true
        }
    }

    /// Where new shoots are kept.
    var root: URL { chosenRoot ?? recent.first?.root ?? Storage.photos }

    /// Changes where new shoots are kept. The current one goes on in its own folder.
    func keepShoots(in folder: URL) {
        chosenRoot = folder
        save()
    }

    /// How folders and files are named, for new photos and for imported ones.
    var naming: Naming {
        get { names.naming }
        set {
            guard newValue != names.naming else { return }
            objectWillChange.send()
            names.naming = newValue
            save()
        }
    }

    /// Changes the names in a way that can be undone.
    func use(_ naming: Naming, _ name: String, undo: UndoManager?) {
        let before = self.naming
        guard before != naming else { return }
        self.naming = naming
        undo?.registerUndo(withTarget: self) { book in
            MainActor.assumeIsolated { book.use(before, name, undo: undo) }
        }
        undo?.setActionName(name)
    }

    /// The number the counter gives next in the current shoot.
    var nextCount: Int { names.upcoming(in: mainFolder) }
    func restartCounter() {
        objectWillChange.send()
        names.restartCounter()
        save()
    }

    /// A new shoot that keeps the choices of the last one.
    func draft(sendsToLightroom: Bool) -> Shoot {
        guard let last = recent.first else { return credited(Shoot(name: "", root: root, sendsToLightroom: sendsToLightroom)) }
        var shoot = Shoot(name: "", root: root, separatesRaw: last.separatesRaw,
                          sendsToLightroom: last.sendsToLightroom)
        shoot.preset = last.preset
        // The photographer stays the same. A caption and keywords belong to one shoot.
        return credited(shoot)
    }

    /// The shoot with the saved photographer and copyright, unless it has its own.
    func credited(_ shoot: Shoot) -> Shoot {
        guard let credit, shoot.notes?.credit == nil else { return shoot }
        var shoot = shoot
        shoot.notes = (shoot.notes ?? PhotoNotes()).credited(to: credit)
        return shoot
    }

    /// Keeps the photographer and copyright for every shoot from now on. Only for what was typed.
    func keepCredit(of notes: PhotoNotes?) {
        guard notes?.credit != credit else { return }
        credit = notes?.credit
        save()
    }

    func start(_ shoot: Shoot) {
        let shoot = credited(shoot)
        if !recent.contains(where: { $0.folder == shoot.folder }) { chosenRoot = shoot.root }
        recent.removeAll { $0.folder == shoot.folder }
        recent.insert(shoot, at: 0)
        recent = Array(recent.prefix(8))
        current = shoot
        (isChoosing, isDue) = (false, false)
        save()
    }

    /// A shoot whose folder went elsewhere cannot be gone on with at its old place.
    func forget(_ folder: URL) {
        guard recent.contains(where: { $0.folder.path == folder.path && $0.folder != current?.folder }) else { return }
        recent.removeAll { $0.folder.path == folder.path }
        save()
    }

    /// Changes how the photos from now on are named and described.
    func change(_ body: (inout Shoot) -> Void) {
        guard var shoot = current else { return }
        body(&shoot)
        start(shoot)
    }

    /// Changes what is written into the photos from now on. The photographer and copyright then stay for every shoot.
    func describe(_ notes: PhotoNotes?) {
        keepCredit(of: notes)
        change { $0.notes = notes }
    }

    func start(set: String) {
        guard var shoot = current else { return }
        shoot.set = set
        start(shoot)
    }

    func place(for fileName: String, camera: String?, group: String? = nil) -> Place {
        objectWillChange.send()
        defer { save() }
        guard let current else {
            return names.place(for: fileName, day: Shoot.day(of: Date()), in: dayFolder, source: camera ?? "Camera", group: group)
        }
        return names.place(for: fileName, in: current, source: camera ?? "Camera", group: group)
    }

    /// Before an import, because files may have been deleted in Finder.
    func rereadNames() { names.reread() }

    /// Where photos go without a shoot.
    private var dayFolder: URL { root.appendingPathComponent(Shoot.folderDate(Shoot.day(of: Date())), isDirectory: true) }
    /// The folder of the shoot with all its sets, or the one of today.
    var mainFolder: URL { current?.folder ?? dayFolder }
    /// Where the next photo goes.
    var folder: URL { current?.setFolder ?? dayFolder }

    /// For photos that are already on the card. They share their names with new ones, so these never clash.
    /// - Parameter photo: tells the photos on the card apart, because file names come back after 9999 photos.
    func place(importing fileName: String, in shoot: Shoot, source: String, photo: String) -> Place {
        defer { if naming.file.contains(.counter) { save() } }
        return names.place(for: fileName, in: shoot, source: source, photo: photo)
    }

    /// The name of a photo that has arrived, for a pattern that says something only the photo can tell.
    func name(of place: Place, _ details: NameDetails) -> String { names.name(of: place, details) }

    /// What the next photo will be called.
    func nextName(in shoot: Shoot?, camera: String?, newest: String?, details: NameDetails) -> String {
        names.preview(in: shoot, day: Shoot.day(of: Date()), folder: dayFolder, source: camera ?? "Camera", newest: newest, details: details)
    }

    /// The sets that already have a folder in the current shoot.
    func sets() -> [String] {
        guard let current else { return [] }
        let items = (try? FileManager.default.contentsOfDirectory(at: current.folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                                  options: .skipsHiddenFiles)) ?? []
        var sets = items
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .map(\.lastPathComponent)
            .filter { !["RAW", "JPEG"].contains($0) && !SeriesFolders.isSeries($0) }
        if !current.setTitle.isEmpty, !sets.contains(current.setTitle) { sets.append(current.setTitle) }
        return sets.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func save() {
        guard !keepsNothing else { return }
        // The counts of shoots that are long over are not worth keeping, but one can be gone on with from the list.
        let counts = names.nextInShoot.filter { count in recent.contains { $0.folder.path == count.key } || count.key == mainFolder.path }
        saved = Saved(shoots: recent, lastUsed: current == nil ? saved.lastUsed : Date(), root: chosenRoot, naming: naming == .standard ? nil : naming, nextCount: names.next, nextCounts: counts,
                      credit: credit ?? PhotoNotes())
        if let data = try? JSONEncoder().encode(saved) { Storage.defaults.set(data, forKey: Self.key) }
    }
}

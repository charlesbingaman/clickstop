import Foundation
import Shoots

/// Which shoot photos are filed under, and the ones before it.
@MainActor
final class ShootBook: ObservableObject {
    private struct Saved: Codable {
        var shoots: [Shoot] = []
        var lastUsed = Date.distantPast
        var root: URL?
    }

    private static let key = "shoots"

    /// Nil until a shoot is started. Photos then go to a folder for the day.
    @Published private(set) var current: Shoot?
    /// Newest first. The current shoot is the first one.
    @Published private(set) var recent: [Shoot]
    /// Whether the New shoot screen covers the shooting screen.
    @Published var isChoosing = false

    /// The folder that was chosen for new shoots. Going on with an older shoot does not change it.
    @Published private var chosenRoot: URL?
    private var names = PhotoNames()
    private var saved: Saved

    init() {
        saved = Storage.defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        // What was tried out with another folder does not belong to this one.
        recent = Storage.isTryout ? saved.shoots.filter { $0.root.path == Storage.photos.path } : saved.shoots
        chosenRoot = Storage.isTryout ? nil : saved.root
        // After a restart in the middle of a shoot, carry on. On another day, ask first.
        if let last = recent.first, Date().timeIntervalSince(saved.lastUsed) < 12 * 3600 {
            current = last
        } else {
            isChoosing = true
        }
    }

    /// Where new shoots are kept.
    var root: URL { chosenRoot ?? recent.first?.root ?? Storage.photos }

    /// Changes where new shoots are kept. The current one goes on in its own folder.
    func keepShoots(in folder: URL) {
        chosenRoot = folder
        save()
    }

    /// A new shoot that keeps the choices of the last one.
    func draft(sendsToLightroom: Bool) -> Shoot {
        guard let last = recent.first else { return Shoot(name: "", root: root, sendsToLightroom: sendsToLightroom) }
        var shoot = Shoot(name: "", root: root, separatesRaw: last.separatesRaw,
                          sendsToLightroom: last.sendsToLightroom)
        shoot.preset = last.preset
        // The photographer stays the same, and the rest belongs to one shoot.
        if let notes = last.notes { shoot.notes = PhotoNotes(creator: notes.creator, copyright: notes.copyright) }
        return shoot
    }

    func start(_ shoot: Shoot) {
        if !recent.contains(where: { $0.folder == shoot.folder }) { chosenRoot = shoot.root }
        recent.removeAll { $0.folder == shoot.folder }
        recent.insert(shoot, at: 0)
        recent = Array(recent.prefix(8))
        current = shoot
        isChoosing = false
        save()
    }

    /// Changes how the photos from now on are named and described.
    func change(_ body: (inout Shoot) -> Void) {
        guard var shoot = current else { return }
        body(&shoot)
        start(shoot)
    }

    func start(set: String) {
        guard var shoot = current else { return }
        shoot.set = set
        start(shoot)
    }

    func place(for fileName: String, camera: String?, group: String? = nil) -> Place {
        guard let current else {
            return names.place(for: fileName, day: Shoot.day(of: Date()), in: dayFolder, source: camera ?? "Camera", group: group)
        }
        save()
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
        names.place(for: fileName, in: shoot, source: source, photo: photo)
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
        saved = Saved(shoots: recent, lastUsed: Date(), root: chosenRoot)
        if let data = try? JSONEncoder().encode(saved) { Storage.defaults.set(data, forKey: Self.key) }
    }
}

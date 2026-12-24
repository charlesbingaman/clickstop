import Foundation
import Shoots

/// Which shoot photos are filed under, and the ones before it.
@MainActor
final class ShootBook: ObservableObject {
    private struct Saved: Codable {
        var shoots: [Shoot] = []
        var lastUsed = Date.distantPast
    }

    private static let key = "shoots"
    private static let defaultRoot: URL = {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        // The app's first name. Photos that are already there stay together with new ones.
        let older = pictures.appendingPathComponent("OpenTether", isDirectory: true)
        return FileManager.default.fileExists(atPath: older.path) ? older : pictures.appendingPathComponent("Detent", isDirectory: true)
    }()

    /// Nil until a shoot is started. Photos then go to a folder for the day.
    @Published private(set) var current: Shoot?
    /// Newest first. The current shoot is the first one.
    @Published private(set) var recent: [Shoot]
    /// Whether the New shoot screen covers the shooting screen.
    @Published var isChoosing = false

    private var numbers = PhotoNumbers()
    private var saved: Saved

    init() {
        saved = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        recent = saved.shoots
        // After a restart in the middle of a shoot, carry on. On another day, ask first.
        if let last = saved.shoots.first, Date().timeIntervalSince(saved.lastUsed) < 12 * 3600 {
            current = last
        } else {
            isChoosing = true
        }
    }

    /// Where new shoots are kept.
    var root: URL { recent.first?.root ?? Self.defaultRoot }

    /// A new shoot that keeps the choices of the last one.
    func draft(sendsToLightroom: Bool) -> Shoot {
        guard let last = recent.first else { return Shoot(name: "", root: root, sendsToLightroom: sendsToLightroom) }
        var shoot = Shoot(name: "", root: root, nameParts: last.nameParts, separatesRaw: last.separatesRaw,
                          sendsToLightroom: last.sendsToLightroom)
        // The photographer stays the same, and the rest belongs to one shoot.
        if let notes = last.notes { shoot.notes = PhotoNotes(creator: notes.creator, copyright: notes.copyright) }
        return shoot
    }

    func start(_ shoot: Shoot) {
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

    func nextName(in shoot: Shoot, camera: String?) -> String {
        numbers.nextName(in: shoot, camera: camera ?? "Camera")
    }

    func place(for fileName: String, camera: String?, group: String? = nil) -> Place {
        guard let current else {
            let day = dayFolder
            return Place(folder: group.map { day.appendingPathComponent($0, isDirectory: true) } ?? day, fileName: fileName, shoot: nil)
        }
        save()
        return numbers.place(for: fileName, in: current, camera: camera ?? "Camera", group: group)
    }

    /// Where photos go without a shoot.
    private var dayFolder: URL { root.appendingPathComponent(Shoot.folderDate(Shoot.day(of: Date())), isDirectory: true) }
    /// Where the next photo goes.
    var folder: URL { current?.setFolder ?? dayFolder }

    /// For photos that are already on the card. They share the count with new ones, so numbers never clash.
    func place(importing fileName: String, in shoot: Shoot, camera: String?) -> Place {
        numbers.place(for: fileName, in: shoot, camera: camera ?? "Camera")
    }

    /// The sets that already have a folder in the current shoot.
    func sets() -> [String] {
        guard let current else { return [] }
        let items = (try? FileManager.default.contentsOfDirectory(at: current.folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                                  options: .skipsHiddenFiles)) ?? []
        var names = items
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .map(\.lastPathComponent)
            .filter { !["RAW", "JPEG"].contains($0) && !SeriesFolders.isSeries($0) }
        if !current.setTitle.isEmpty, !names.contains(current.setTitle) { names.append(current.setTitle) }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func save() {
        saved = Saved(shoots: recent, lastUsed: Date())
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

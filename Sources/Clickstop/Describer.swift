import Combine
import Foundation
import IOKit.ps
import Library
import Shoots
import Words

/// Writes down what can be seen in every photo of the library, so that it can be found in plain words. It works when
/// nothing else does: not while photos are being taken, not on battery, and never on more than one photo at a time.
@MainActor
final class Describer: ObservableObject {
    struct Choices: Codable, Equatable {
        var isOn = true
        /// Whether captions and keywords go to Lightroom Classic by themselves.
        var sends = false
    }

    enum State: Equatable {
        case resting
        case working
        case waiting(String)
    }

    @Published var choices: Choices {
        didSet {
            guard choices != oldValue else { return }
            if let data = try? JSONEncoder().encode(choices), isKept { Storage.defaults.set(data, forKey: "describer") }
            if choices.isOn { work() } else { stop() }
        }
    }
    @Published private(set) var state = State.resting
    /// Photos that are still to be described.
    @Published private(set) var left = 0
    private(set) var descriptions: [URL: PhotoDescription] = [:]
    /// The same, ready to be searched.
    private(set) var words: [URL: SearchWords] = [:]
    /// The photos with new words.
    let changed = PassthroughSubject<[URL], Never>()
    /// Told about each photo the Mac has described by itself.
    var onDescribed: (PhotoRecord, PhotoDescription) -> Void = { _, _ in }
    /// Why it should wait, such as a shoot that is going on.
    var reasonToWait: () -> String? = { nil }

    private let book: DescriptionBook
    private let isKept: Bool
    private var queue: [(record: PhotoRecord, shoot: ShootFolder)] = []
    private var queued: Set<URL> = []
    private var opened: Set<URL> = []
    private var working: Task<Void, Never>?
    private var saving: Task<Void, Never>?
    private var toSave: Set<ShootFolder> = []
    /// Files are written one after another and away from the screen, so that the newest words are the last.
    private let disk = DispatchQueue(label: "descriptions", qos: .utility)
    /// Photos that could not be opened. They are not tried again before the next launch.
    private var failed: Set<URL> = []
    /// Photos that someone asked for one by one. What was known of them stays until there is something new.
    @Published private var asked: Set<URL> = []
    /// Someone wants all of them now, also on battery.
    private var isUrgent = false

    init(place: URL, isKept: Bool) {
        book = DescriptionBook(place: place)
        self.isKept = isKept
        choices = Storage.defaults.data(forKey: "describer").flatMap { try? JSONDecoder().decode(Choices.self, from: $0) } ?? Choices()
        // A library that is only looked at for a moment needs no words.
        if !isKept { choices.isOn = false }
    }

    subscript(photo: URL) -> PhotoDescription? { descriptions[photo] }
    func isAsked(for photo: URL) -> Bool { asked.contains(photo) }
    func hasFailed(on photo: URL) -> Bool { failed.contains(photo) }

    /// Call with the photos of a shoot whenever they are read. What is known already is read from disk once.
    func know(_ records: [PhotoRecord], of shoot: ShootFolder) async {
        if !opened.contains(shoot.folder) {
            opened.insert(shoot.folder)
            let book = book
            let known = await Task.detached(priority: .utility) { () -> [URL: (PhotoDescription, SearchWords)] in
                book.read(shoot).mapValues { ($0, SearchWords($0)) }
            }.value
            open(known)
        }
        let new = records.filter { descriptions[$0.id] == nil && !queued.contains($0.id) && !failed.contains($0.id) && !$0.files.isEmpty }
        guard !new.isEmpty else { return }
        queue += new.map { ($0, shoot) }
        queued.formUnion(new.map(\.id))
        // The newest first, as those are looked for the soonest.
        queue.sort { $0.record.date < $1.record.date }
        left = queue.count
        work()
    }

    private func open(_ known: [URL: (PhotoDescription, SearchWords)]) {
        for (photo, (description, words)) in known where descriptions[photo] == nil { (descriptions[photo], self.words[photo]) = (description, words) }
        if !known.isEmpty { changed.send(Array(known.keys)) }
    }

    func startNow() {
        isUrgent = true
        choices.isOn = true
        work()
    }

    private func stop() {
        working?.cancel()
        working = nil
        asked = []
        isUrgent = false
        state = .resting
    }

    /// One that was asked for goes first, also when nothing else is to be described.
    private var next: (record: PhotoRecord, shoot: ShootFolder)? {
        (asked.isEmpty ? nil : queue.last { asked.contains($0.record.id) }) ?? (choices.isOn ? queue.last : nil)
    }

    private func work() {
        guard working == nil, next != nil else { return }
        working = Task(priority: .background) {
            while !Task.isCancelled, let next {
                if let reason = obstacle(isAsked: asked.contains(next.record.id)) {
                    if state != .waiting(reason) { state = .waiting(reason) }
                    try? await Task.sleep(for: .seconds(5))
                    continue
                }
                if state != .working { state = .working }
                // Other photos may have joined in the meantime, so it is taken off by its name.
                @MainActor func done() {
                    queue.removeAll { $0.record.id == next.record.id }
                    queued.remove(next.record.id)
                    left = queue.count
                }
                do {
                    let new = try await Task.detached(priority: .background) { try await PhotoTeller.describe(next.record) }.value
                    guard !Task.isCancelled else { return }
                    done()
                    let isAsked = asked.remove(next.record.id) != nil, old = descriptions[next.record.id]
                    // Someone may have written one while the Mac was at it.
                    guard isAsked || old?.isEdited != true else { continue }
                    // Keywords alone are no reason to throw a sentence away.
                    if new.caption.isEmpty, old?.caption.isEmpty == false {
                        failed.insert(next.record.id)
                        continue
                    }
                    keep(new, for: next.record.id, of: next.shoot)
                    onDescribed(next.record, new)
                } catch PhotoTeller.Fault.notReady {
                    state = .waiting(loc("Turn on Apple Intelligence in System Settings to describe photos"))
                    try? await Task.sleep(for: .seconds(60))
                } catch {
                    guard !Task.isCancelled else { return }
                    failed.insert(next.record.id)
                    asked.remove(next.record.id)
                    done()
                }
            }
            guard !Task.isCancelled else { return }
            working = nil
            isUrgent = false
            state = .resting
        }
    }

    private func obstacle(isAsked: Bool) -> String? {
        if let reason = reasonToWait() { return reason }
        let now = ProcessInfo.processInfo
        if now.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { return loc("Waiting until the Mac has cooled down") }
        if !isUrgent, !isAsked, now.isLowPowerModeEnabled || Self.isOnBattery { return loc("Waiting for the power adapter") }
        return nil
    }

    private static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == kIOPMBatteryPowerKey
    }

    // MARK: Changing by hand

    /// Written or corrected by someone. The Mac leaves it alone from then on.
    func write(caption: String, keywords: [String], for photo: URL, of shoot: ShootFolder) {
        // The file is written as a whole, so what is in it has to be known first.
        if opened.insert(shoot.folder).inserted { open(book.read(shoot).mapValues { ($0, SearchWords($0)) }) }
        var new = descriptions[photo] ?? PhotoDescription(caption: "", keywords: [])
        guard new.caption != caption || new.keywords != keywords else { return }
        (new.caption, new.keywords, new.isEdited) = (caption, keywords, true)
        asked.remove(photo)
        keep(new, for: photo, of: shoot)
        // Someone's own words do not wait for others.
        saving?.cancel()
        saving = nil
        disk.async(execute: unsaved())
    }

    /// Lets the Mac look again, also at a photo with words of one's own. Those stay until there are new ones.
    func again(_ record: PhotoRecord, of shoot: ShootFolder) {
        failed.remove(record.id)
        asked.insert(record.id)
        queue.removeAll { $0.record.id == record.id }
        queue.append((record, shoot))
        queued.insert(record.id)
        left = queue.count
        work()
    }

    private func keep(_ new: PhotoDescription, for photo: URL, of shoot: ShootFolder) {
        descriptions[photo] = new
        words[photo] = SearchWords(new)
        changed.send([photo])
        toSave.insert(shoot)
        guard saving == nil else { return }
        // Many come in a row, and are written together.
        saving = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            saving = nil
            disk.async(execute: unsaved())
        }
    }

    /// Captions and keywords count for copies of photos too.
    /// - Parameter shoot: where the copies are.
    func share(_ copies: [URL: URL], in shoot: ShootFolder) async {
        // What is known of the others there must be in memory, or it would be written over.
        await know([], of: shoot)
        for (photo, copy) in copies where descriptions[copy] == nil {
            if let known = descriptions[photo] { keep(known, for: copy, of: shoot) }
        }
    }

    /// Captions and keywords go along with a folder that has moved.
    func move(_ old: ShootFolder, to new: ShootFolder) {
        if opened.insert(old.folder).inserted { open(book.read(old).mapValues { ($0, SearchWords($0)) }) }
        save()
        let start = old.folder.path + "/"
        for (photo, description) in descriptions where photo.path.hasPrefix(start) {
            let place = URL(fileURLWithPath: new.folder.path + "/" + photo.path.dropFirst(start.count))
            (descriptions[place], words[place]) = (description, words[photo])
            (descriptions[photo], words[photo]) = (nil, nil)
        }
        queue.removeAll { $0.record.id.path.hasPrefix(start) }
        queued = queued.filter { !$0.path.hasPrefix(start) }
        left = queue.count
        opened.remove(old.folder)
        opened.insert(new.folder)
        toSave.insert(new)
        save()
    }

    /// After a move, once the photos are no longer at the old place.
    func forget(_ shoot: ShootFolder) {
        let book = book
        disk.async { book.remove(shoot) }
    }

    /// Call before the app quits.
    func save() {
        saving?.cancel()
        saving = nil
        disk.sync(execute: unsaved())
    }

    private func unsaved() -> @Sendable () -> Void {
        let book = book, descriptions = descriptions
        // The words of a shoot inside another folder are kept once, with that shoot.
        let shoots = toSave.map { shoot in (shoot, shoot.inside(opened.map(ShootFolder.init)).map { $0.folder.path + "/" }) }
        toSave = []
        return {
            for (shoot, inner) in shoots {
                try? book.write(inner.isEmpty ? descriptions : descriptions.filter { photo in !inner.contains { photo.key.path.hasPrefix($0) } }, of: shoot)
            }
        }
    }
}

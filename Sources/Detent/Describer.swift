import Combine
import Foundation
import IOKit.ps
import Library
import Shoots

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
    /// Photos that could not be opened. They are not tried again before the next launch.
    private var failed: Set<URL> = []
    /// Someone wants it now, also on battery.
    private var isUrgent = false

    init(place: URL, isKept: Bool) {
        book = DescriptionBook(place: place)
        self.isKept = isKept
        choices = Storage.defaults.data(forKey: "describer").flatMap { try? JSONDecoder().decode(Choices.self, from: $0) } ?? Choices()
        // A library that is only looked at for a moment needs no words.
        if !isKept { choices.isOn = false }
    }

    subscript(photo: URL) -> PhotoDescription? { descriptions[photo] }

    /// Call with the photos of a shoot whenever they are read. What is known already is read from disk once.
    func know(_ records: [PhotoRecord], of shoot: ShootFolder) async {
        if !opened.contains(shoot.folder) {
            opened.insert(shoot.folder)
            let book = book
            let known = await Task.detached(priority: .utility) { () -> [URL: (PhotoDescription, SearchWords)] in
                book.read(shoot).mapValues { ($0, SearchWords($0)) }
            }.value
            for (photo, (description, words)) in known where descriptions[photo] == nil { (descriptions[photo], self.words[photo]) = (description, words) }
            if !known.isEmpty { changed.send(Array(known.keys)) }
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

    func startNow() {
        isUrgent = true
        choices.isOn = true
        work()
    }

    private func stop() {
        working?.cancel()
        working = nil
        isUrgent = false
        state = .resting
    }

    private func work() {
        guard choices.isOn, working == nil, !queue.isEmpty else { return }
        working = Task(priority: .background) {
            while !Task.isCancelled, let next = queue.last {
                if let reason = obstacle {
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
                    // Someone may have written one while the Mac was at it.
                    guard descriptions[next.record.id]?.isEdited != true else { continue }
                    keep(new, for: next.record.id, of: next.shoot)
                    onDescribed(next.record, new)
                } catch PhotoTeller.Fault.notReady {
                    state = .waiting("Turn on Apple Intelligence in System Settings to describe photos")
                    try? await Task.sleep(for: .seconds(60))
                } catch {
                    guard !Task.isCancelled else { return }
                    failed.insert(next.record.id)
                    done()
                }
            }
            guard !Task.isCancelled else { return }
            working = nil
            isUrgent = false
            state = .resting
        }
    }

    private var obstacle: String? {
        if let reason = reasonToWait() { return reason }
        let now = ProcessInfo.processInfo
        if now.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { return "Waiting until the Mac has cooled down" }
        if !isUrgent, now.isLowPowerModeEnabled || Self.isOnBattery { return "Waiting for the power adapter" }
        return nil
    }

    private static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == kIOPMBatteryPowerKey
    }

    // MARK: Changing by hand

    /// Written or corrected by someone. The Mac leaves it alone from then on.
    func write(caption: String, keywords: [String], for photo: URL, of shoot: ShootFolder) {
        var new = descriptions[photo] ?? PhotoDescription(caption: "", keywords: [])
        guard new.caption != caption || new.keywords != keywords else { return }
        (new.caption, new.keywords, new.isEdited) = (caption, keywords, true)
        keep(new, for: photo, of: shoot)
    }

    /// Lets the Mac look again, also at a photo with words of one's own.
    func again(_ record: PhotoRecord, of shoot: ShootFolder) {
        descriptions[record.id] = nil
        words[record.id] = nil
        failed.remove(record.id)
        changed.send([record.id])
        isUrgent = true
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
            save()
        }
    }

    /// Call before the app quits.
    func save() {
        saving?.cancel()
        saving = nil
        for shoot in toSave { try? book.write(descriptions, of: shoot) }
        toSave = []
    }
}

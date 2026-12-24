import AppKit
import Assist
import AVFoundation
import Combine
import Library
import LiveTools
import Shoots

/// Looks at each new photo while the shoot goes on: whether the set is still as approved, whether something is dirty,
/// and whether everyone in a group shot has a good frame. It tells, and never marks, moves or changes a photo.
@MainActor
final class OnSet: ObservableObject {
    struct Choices: Codable, Equatable {
        enum Signal: String, Codable, CaseIterable { case none = "Silent", sound = "Sound", voice = "Spoken Aloud" }

        var watchesSet = false
        var watching = Set(SetCheck.Change.allCases)
        var care = SetCheck.Care.normal
        var findsFlaws = false
        var followsGroups = false
        var signal = Signal.sound

        init() {}

        /// Choices saved by an older version lack the newer ones, which then keep their defaults.
        init(from decoder: Decoder) throws {
            let saved = try decoder.container(keyedBy: CodingKeys.self)
            func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value { (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard }
            watchesSet = read(.watchesSet, watchesSet)
            watching = read(.watching, watching)
            care = read(.care, care)
            findsFlaws = read(.findsFlaws, findsFlaws)
            followsGroups = read(.followsGroups, followsGroups)
            signal = read(.signal, signal)
        }

        var isOn: Bool { watchesSet || findsFlaws || followsGroups }
    }

    /// One thing worth knowing about the newest photo.
    struct Note: Identifiable, Equatable {
        enum Kind: Int { case set, group, flaws }

        var kind: Kind
        var symbol: String
        var words: String
        /// Whether something should be done about it.
        var isAlert = false
        var areas: [PhotoFacts.Area] = []
        var photo: URL

        var id: Int { kind.rawValue }
    }

    @Published var choices: Choices {
        didSet {
            guard choices != oldValue else { return }
            if let data = try? JSONEncoder().encode(choices) { Storage.defaults.set(data, forKey: Self.key) }
            follow(oldValue)
        }
    }
    @Published private(set) var notes: [Note] = [] {
        didSet { desk?.alerts = Dictionary(notes.filter(\.isAlert).map { ($0.photo, $0.words) }, uniquingKeysWith: { first, _ in first }) }
    }
    /// The place in the list of flaws that is being looked at.
    @Published private(set) var stop: Int?
    private var toured: URL?
    /// Chosen by hand. Without one, the newest pick of the set is what the others are compared with.
    @Published private(set) var chosen: URL?
    @Published private(set) var isLooking = false
    @Published var isOpen = false

    let flaws = FlawFinder()
    weak var model: ShootingModel? { didSet { connect() } }

    private static let key = "onSet"
    private var watch = SetWatch()
    /// What the watch has been following.
    private var watched: URL?
    private var waiting: CullItem?, unsearched: CullItem?
    private var looking: Task<Void, Never>?, searching: Task<Void, Never>?
    private var links: Set<AnyCancellable> = []
    private var isWarm = false
    private let speaker = AVSpeechSynthesizer()
    /// The words that were said last, so that nothing is said twice in a row.
    private var spoken = ""
    /// The small copies of the reference, by file.
    private var plates: [URL: (plate: Plate, people: [PhotoFacts.Area])] = [:]

    init() {
        choices = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Choices.self, from: $0) } ?? Choices()
        flaws.reference = { [weak self] in self?.reference(for: $0) }
    }

    private var desk: PhotoDesk? { model?.desk }

    private func connect() {
        links = []
        guard let desk else { return }
        desk.looksForFaces = choices.followsGroups
        warmUp()
        // The faces of a photo are known a moment after it has arrived.
        desk.$checks.dropFirst().debounce(for: .milliseconds(60), scheduler: RunLoop.main).sink { [weak self] _ in self?.updateGroup() }.store(in: &links)
        desk.$current.map { $0?.id }.removeDuplicates().sink { [weak self] photo in self?.moved(to: photo) }.store(in: &links)
        // What was said about photos of another shoot has no meaning in this one.
        desk.$items.debounce(for: .milliseconds(100), scheduler: RunLoop.main).sink { [weak self] items in
            guard let self, notes.contains(where: { note in !items.contains { $0.id == note.photo } }) else { return }
            notes.removeAll { note in !items.contains { $0.id == note.photo } }
            cast = nil
        }.store(in: &links)
    }

    private func follow(_ old: Choices) {
        desk?.looksForFaces = choices.followsGroups
        if !choices.watchesSet { notes.removeAll { $0.kind == .set } }
        if !choices.findsFlaws { notes.removeAll { $0.kind == .flaws } }
        if choices.followsGroups { updateGroup() } else { notes.removeAll { $0.kind == .group } }
        let isNew = choices.watchesSet != old.watchesSet || choices.watching != old.watching || choices.care != old.care || choices.findsFlaws != old.findsFlaws
        warmUp()
        if isNew, choices.watchesSet || choices.findsFlaws, let newest = desk?.items.first { look(at: newest, isNews: false) }
    }

    /// The first time after an update, macOS takes half a minute to get its models ready. That is better over before the first photo.
    private func warmUp() {
        guard !isWarm, choices.isOn else { return }
        isWarm = true
        Task.detached(priority: .utility) { Seeing.warmUp() }
    }

    // MARK: The reference

    /// The approved photo that a photo of the same set is compared with.
    func reference(for photo: URL?) -> CullItem? {
        guard let model else { return nil }
        if let chosen, let item = model.desk.items.first(where: { $0.id == chosen }) { return item }
        guard let photo else { return nil }
        let folder = photo.deletingLastPathComponent()
        return model.desk.items.first { $0.id != photo && $0.id.deletingLastPathComponent() == folder && model.marks[$0.id].flag == .pick }
    }

    var reference: CullItem? { reference(for: desk?.items.first?.id) }

    /// - Parameter photo: nil goes back to the newest pick.
    func use(_ photo: URL?) {
        chosen = photo
        watch = SetWatch()
        if let photo, let newest = desk?.items.first, choices.watchesSet {
            if newest.id == photo { notes.removeAll { $0.kind == .set } } else { look(at: newest, isNews: false) }
        }
    }

    /// The photo on show, or else the newest. False if there is none yet.
    @discardableResult
    func useShown() -> Bool {
        guard let photo = desk?.current ?? desk?.items.first else { return false }
        use(photo.id)
        if !choices.watchesSet { choices.watchesSet = true }
        return true
    }

    // MARK: New photos

    /// Call with every photo that comes from the camera.
    func arrived(_ item: CullItem) {
        if let chosen, chosen.deletingLastPathComponent() != item.id.deletingLastPathComponent() {
            // Another set has another approved photo.
            self.chosen = nil
            watch = SetWatch()
        }
        if choices.watchesSet || choices.findsFlaws { look(at: item, isNews: true) }
    }

    /// In a burst only the newest matters. The others are skipped until there is time again. The set and the flaws do not
    /// wait for each other, as the flaws take longer.
    private func look(at item: CullItem, isNews: Bool) {
        if choices.watchesSet {
            waiting = item
            if looking == nil {
                looking = Task {
                    while let next = waiting {
                        waiting = nil
                        await compare(next, isNews: isNews)
                    }
                    looking = nil
                    isLooking = searching != nil
                }
            }
        }
        if choices.findsFlaws {
            unsearched = item
            if searching == nil {
                searching = Task {
                    while let next = unsearched, let loader = desk?.loader {
                        unsearched = nil
                        let found = await flaws.look(at: next, loader)
                        if unsearched == nil, choices.findsFlaws { put(flawNote(found, next.id), .flaws) }
                    }
                    searching = nil
                    isLooking = looking != nil
                }
            }
        }
        isLooking = looking != nil || searching != nil
    }

    private func compare(_ item: CullItem, isNews: Bool) async {
        guard let file = item.record.shown else { return }
        guard let reference = reference(for: item.id), reference.id != item.id, let other = Self.file(of: reference.record, like: file) else {
            // Without a reference, the panel says how to get one.
            return put(chosen == item.id ? Note(kind: .set, symbol: "scope", words: "This is the reference", photo: item.id) : nil, .set)
        }
        if watched != reference.id { (watched, watch) = (reference.id, SetWatch()) }
        let choices = choices, known = plates[other]
        let stops = Self.stops(from: reference.record.facts, to: item.record.facts)
        let result = await Task.detached(priority: .userInitiated) { () -> (check: SetCheck, reference: (plate: Plate, people: [PhotoFacts.Area]))? in
            async let second = Task.detached(priority: .userInitiated) { Seeing.plate(of: file) }.value
            guard let old = known ?? Seeing.plate(of: other), let new = await second else { return nil }
            func check(_ expected: Double) -> SetCheck {
                SetCheck.compare(new.plate, to: old.plate, moving: old.people + new.people, expected: expected, watching: choices.watching, care: choices.care)
            }
            var best = check(stops.first ?? 0)
            // With flash the shutter speed changes nothing, so both ways of counting are right.
            for other in stops.dropFirst() where best.findings.contains(where: { $0.change == .light }) {
                let again = check(other)
                if !again.findings.contains(where: { $0.change == .light }) { best = again }
            }
            return (best, old)
        }.value
        guard let result, self.choices.watchesSet else { return }
        plates = [other: result.reference]
        tell(result.check, about: item, from: reference, isNews: isNews)
    }

    private func tell(_ check: SetCheck, about item: CullItem, from reference: CullItem, isNews: Bool) {
        let news = watch.add(check), name = Self.number(reference.name)
        var note = Note(kind: .set, symbol: "checkmark.circle", words: "Set as in \(name)", photo: item.id)
        if !check.isSameSet {
            note = Note(kind: .set, symbol: "scope", words: "Another view than \(name), so nothing was compared", photo: item.id)
        } else if !news.all.isEmpty {
            note.symbol = "exclamationmark.triangle"
            note.words = news.all.prefix(2).map(\.words).joined(separator: ". ")
            note.isAlert = true
            note.areas = news.all.flatMap(\.areas)
        } else if !check.isSameSubject {
            note.words = "Camera and light as in \(name)"
        } else if watch.isHandheld {
            note.words = "Set as in \(name), camera held by hand"
        }
        put(note, .set)
        if isNews, !news.new.isEmpty {
            let words = news.new.map(\.words).joined(separator: ". ")
            model?.log.add(.event, "\(item.name) differs from \(reference.name): \(words)")
            signal(words)
        }
    }

    /// The RAW is compared with the RAW, and the JPEG with the JPEG.
    private static func file(of record: PhotoRecord, like file: URL) -> URL? {
        record.files.first { $0.pathExtension.lowercased() == file.pathExtension.lowercased() } ?? record.shown
    }

    /// How many stops lighter the camera's settings make the second photo, with and without the shutter speed.
    static func stops(from old: PhotoFacts?, to new: PhotoFacts?) -> [Double] {
        func gap(_ a: Double?, _ b: Double?, _ factor: Double) -> Double { if let a, let b, a > 0, b > 0 { log2(b / a) * factor } else { 0 } }
        let shutter = gap(old?.shutter, new?.shutter, 1)
        let others = gap(old?.aperture, new?.aperture, -2) + gap(old?.iso.map(Double.init), new?.iso.map(Double.init), 1)
        return abs(shutter) < 0.01 ? [others] : [others + shutter, others]
    }

    /// "0156" of "2026.12.24_Pears_0156", which is all that differs from its neighbors.
    static func number(_ name: String) -> String { name.split(separator: "_").last.map(String.init) ?? name }

    // MARK: Groups

    /// The photos of the same people up to the newest, which can be many seconds apart.
    private func run(of desk: PhotoDesk) -> [CullItem] {
        var run: [CullItem] = []
        for item in desk.items.prefix(24) {
            if let last = run.last {
                guard last.id.deletingLastPathComponent() == item.id.deletingLastPathComponent(), last.record.date.timeIntervalSince(item.record.date) < 60 else { break }
                // Other people came in front of the camera.
                if let now = desk.checks[run[0].id]?.faces.count, let before = desk.checks[item.id]?.faces.count, abs(now - before) > max(1, now / 3) { break }
            }
            run.append(item)
        }
        return run.reversed()
    }

    /// Everyone's faces in the photos of a group, oldest first.
    @Published private(set) var cast: (people: GroupCast, photos: [CullItem])?

    private func updateGroup() {
        guard choices.followsGroups, let desk, let newest = desk.items.first, let check = desk.checks[newest.id] else { return }
        guard check.faces.count > 1 else {
            cast = nil
            return notes.removeAll { $0.kind == .group }
        }
        let run = run(of: desk), people = GroupCast(run.map { item in desk.checks[item.id].map { $0.faces.map(GroupCast.Face.init) } })
        guard let words = people.words(name: { Self.number(run[$0].name) }) else {
            cast = nil
            return notes.removeAll { $0.kind == .group }
        }
        cast = (people, run)
        let old = notes.first { $0.kind == .group }
        let note = Note(kind: .group, symbol: people.isDone ? "person.2.badge.checkmark" : "person.2", words: words, isAlert: !people.isDone, photo: run[people.best ?? run.count - 1].id)
        put(note, .group)
        if note.words != old?.words, people.photos > 1 { signal(words) }
    }

    // MARK: Flaws

    private func flawNote(_ found: [Flaw], _ photo: URL) -> Note {
        guard !found.isEmpty else { return Note(kind: .flaws, symbol: "sparkle.magnifyingglass", words: flaws.nothing(in: photo), photo: photo) }
        let isNew = flaws.isCompared(photo), first = found[0].words
        // Without an approved photo, many places are the product itself: small lights, seams, print.
        let words: String
        switch (found.count, isNew) {
        case (1, true): words = "New: \(first.lowercased())"
        case (1, false): words = first
        case (6..., false): words = "\(found.count) small places to check. Pick a clean photo, and only new ones are shown."
        default: words = "\(found.count) \(isNew ? "new " : "")places to check, such as \(first.lowercased())"
        }
        // Orange is for what needs a hand now.
        let isAlert = isNew || found.contains { $0.kind == .label || $0.kind == .lens }
        return Note(kind: .flaws, symbol: "sparkle.magnifyingglass", words: words, isAlert: isAlert, areas: found.compactMap(\.area), photo: photo)
    }

    /// Looks at the photo on show, or else at the newest.
    func findFlaws() {
        guard let desk, let item = desk.current ?? desk.items.first else { return }
        if desk.current != nil { desk.say("Looking for dust and hair", canUndo: false) }
        Task {
            isLooking = true
            let found = await flaws.look(at: item, desk.loader)
            isLooking = false
            put(flawNote(found, item.id), .flaws)
            if !found.isEmpty {
                desk.hushed()
                show(.flaws)
            } else if desk.current != nil {
                desk.say(flaws.nothing(in: item.id), canUndo: false)
            }
        }
    }

    // MARK: Showing

    /// Opens the photo a note is about, and outlines the places.
    func show(_ kind: Note.Kind) {
        guard let desk, let note = notes.first(where: { $0.kind == kind }) else { return }
        if desk.current?.id != note.photo { desk.show(note.photo) }
        if kind == .flaws {
            go(to: 0)
        } else {
            stop = nil
            desk.zoom.zoom(to: nil)
            desk.outlined = note.areas
        }
    }

    /// What needs a look in this photo. The change also stays beside the reference while that is shown in its place.
    func alerts(on photo: URL) -> [Note] { notes.filter { $0.isAlert && ($0.photo == photo || ($0.kind == .set && isFlipped)) } }

    /// The flaws of the photo on show.
    var stops: [Flaw] { desk?.current.flatMap { flaws.found[$0.id] } ?? [] }

    func go(to place: Int) {
        guard let desk, !stops.isEmpty else { return endTour() }
        let place = (place + stops.count) % stops.count, flaw = stops[place], turn = desk.current.map { desk.marks.turn(of: $0.id) } ?? .none
        (stop, toured) = (place, desk.current?.id)
        desk.outlined = [flaw.area].compactMap { $0 }
        // A label is seen as a whole, a speck only up close.
        if let area = flaw.area, max(area.width, area.height) < 0.2 {
            desk.zoom.zoom(to: 1, at: turn.shown(CGPoint(x: area.centerX, y: area.centerY)))
        } else {
            desk.zoom.zoom(to: nil)
        }
    }

    /// It belongs there. On to the next.
    func dismissStop() {
        guard let desk, let photo = desk.current?.id, let stop, stops.indices.contains(stop) else { return }
        flaws.dismiss(stops[stop], on: photo)
        put(flawNote(flaws.found[photo] ?? [], photo), .flaws)
        if stops.isEmpty { endTour() } else { go(to: min(stop, stops.count - 1)) }
    }

    func endTour() {
        stop = nil
        desk?.outlined = []
        desk?.zoom.zoom(to: nil)
    }

    /// Goes back and forth between the photo and the reference, which shows a change better than two photos side by side.
    func flip() {
        guard let desk, let note = notes.first(where: { $0.kind == .set }), let reference = reference(for: note.photo) else { return }
        let areas = note.areas
        desk.show(desk.current?.id == reference.id ? note.photo : reference.id)
        desk.outlined = areas
    }

    var isFlipped: Bool { notes.first { $0.kind == .set }.flatMap { reference(for: $0.photo) }.map { $0.id == desk?.current?.id } ?? false }

    /// Escape. False if nothing was shown.
    func stepBack() -> Bool {
        guard stop != nil || desk?.outlined.isEmpty == false else { return false }
        endTour()
        return true
    }

    /// Keys that mean something only while a place is being looked at or a photo is compared. False for all others.
    func press(_ event: NSEvent) -> Bool {
        if stop != nil, desk?.current != nil {
            switch event.keyCode {
            case 123, 126: go(to: (stop ?? 0) - 1) // left, up
            case 124, 125: go(to: (stop ?? 0) + 1) // right, down
            case 51, 117: if !event.isARepeat { dismissStop() } // backspace, delete
            case 36, 53, 76: endTour() // return, escape, enter
            default: return false
            }
            return true
        }
        return event.keyCode == 53 && stepBack() // escape
    }

    /// Whether the set has changed, so that there is something to compare.
    var canFlip: Bool { notes.contains { $0.kind == .set && $0.isAlert } }

    func dismiss(_ kind: Note.Kind) {
        notes.removeAll { $0.kind == kind }
        if kind == .flaws, stop != nil { endTour() } else { desk?.outlined = [] }
    }

    /// The way from flaw to flaw belongs to one photo.
    private func moved(to photo: URL?) { if stop != nil, photo != toured { stop = nil } }

    private func put(_ note: Note?, _ kind: Note.Kind) {
        let new = (notes.filter { $0.kind != kind } + (note.map { [$0] } ?? [])).sorted { $0.kind.rawValue < $1.kind.rawValue }
        if new != notes { notes = new }
    }

    // MARK: Telling

    /// The photographer looks at the set and not at the screen, so a change is also heard.
    private func signal(_ words: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        switch choices.signal {
        case .none: break
        case .sound: NSSound(named: "Glass")?.play()
        case .voice: say(words)
        }
    }

    func say(_ words: String) {
        speaker.stopSpeaking(at: .immediate)
        // "⅓ stop" is read out as a sign otherwise.
        let text = words.replacingOccurrences(of: "⅓", with: " a third of a").replacingOccurrences(of: "⅔", with: " two thirds of a").replacingOccurrences(of: "°", with: " degrees")
        speaker.speak(AVSpeechUtterance(string: text))
    }

    /// While the Mac speaks, it must not listen to itself.
    var isSpeaking: Bool { speaker.isSpeaking }
}

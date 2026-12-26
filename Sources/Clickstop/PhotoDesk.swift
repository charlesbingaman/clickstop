import AppKit
import Assist
import Combine
import Library
import LiveTools
import Shoots

/// A row of photos being looked at and judged: which one is on show, its marks, its group,
/// and the pictures around it, ready before they are asked for.
@MainActor
final class PhotoDesk: ObservableObject {
    /// A short message about what was just done.
    struct Said: Equatable {
        let id = UUID()
        let text: String
        var canUndo = true
    }

    @Published private(set) var items: [CullItem] = []
    /// Goes up when the row or its groups change, and stays when only another photo is shown.
    private(set) var version = 0
    /// The photo on show. A second display can follow it too.
    @Published private(set) var current: CullItem? {
        didSet { if oldValue?.id != current?.id { touched.send([oldValue, current].compactMap { $0?.id }) } }
    }
    /// As sharp as the screen can show the whole photo.
    @Published private(set) var picture: Picture?
    /// Every pixel.
    @Published private(set) var fullPicture: Picture?
    @Published private(set) var groups = PhotoGroups()
    /// Photos side by side. The one on show is always among them.
    @Published private(set) var compared: [CullItem] = [] { didSet { touched.send((oldValue + compared).map(\.id)) } }
    /// Which set of marking buttons is on the photo in the filmstrip.
    @Published private(set) var markSet: Int?
    /// Whether the pointer draws on the photo.
    @Published private(set) var isDrawing = false
    @Published private(set) var said: Said?
    /// Places on the photo on show that someone asked to see. They go with the photo.
    @Published var outlined: [PhotoFacts.Area] = []
    @Published private(set) var checks: [URL: PhotoCheck] = [:]
    /// What changed on the set, in words, by the photo that shows it.
    var alerts: [URL: String] = [:] {
        didSet { if alerts != oldValue { touched.send(Array(Set(oldValue.keys).union(alerts.keys))) } }
    }
    /// How far the work is.
    @Published private(set) var tally = (marked: 0, picked: 0)

    /// The photos that look different in the row now. Nil for all of them.
    /// A row keeps each photo that was in view once, so those must not all watch the whole desk.
    let touched = PassthroughSubject<[URL]?, Never>()

    /// The longest pause inside a group, in seconds.
    var pause: Double? = 1 { didSet { if pause != oldValue { regroup() } } }
    /// Whether P, X and the digits also go to the next photo.
    var movesOn = false
    /// Whether the Mac looks for closed eyes and missed focus.
    var looksForProblems = false {
        didSet {
            guard looksForProblems != oldValue else { return }
            check()
            touched.send(nil)
        }
    }
    /// Whether faces are wanted for close-ups.
    var looksForFaces = false { didSet { if looksForFaces != oldValue { check() } } }

    /// Photos on a card go to Lightroom only as copies.
    var isOnCard = false
    /// Opens the export for these photos.
    var export: ([CullItem]) -> Void = { _ in }

    let marks: MarkBook
    let loader: PhotoLoader
    let zoom = ZoomState()
    /// The histogram and the warnings of the photo on show, and the color under the pointer.
    let meter = PhotoMeter()
    let pointed = PointedColor()

    var onProblem: (String) -> Void = { _ in }
    var sendToLightroom: ([CullItem]) -> Void = { _ in }
    /// Keeps what was found out about a photo.
    var onCheck: (CullItem, PhotoCheck) -> Void = { _, _ in }

    private var places: [URL: Int] = [:]
    /// Which way the photographer is going, so that the right photos are got ready.
    private var direction = 1
    private var opening: Task<Void, Never>?
    private var hush: Task<Void, Never>?
    private var counting: Task<Void, Never>?

    init(marks: MarkBook, loader: PhotoLoader) {
        self.marks = marks
        self.loader = loader
    }

    // MARK: The row

    func place(of photo: URL) -> Int? { places[photo] }
    var currentPlace: Int? { current.flatMap { places[$0.id] } }

    /// Shows other photos. The one on show stays if it is among them.
    func fill(_ new: [CullItem]) {
        let old = currentPlace
        for item in new { if let place = places[item.id] { _ = noticeChange(from: items[place], to: item) } }
        items = new
        index()
        compared = compared.compactMap { places[$0.id].map { new[$0] } }
        if compared.count < 2 { compared = [] }
        if let current {
            if let place = places[current.id] {
                replaceCurrent(with: new[place])
            } else if new.isEmpty {
                close()
            } else {
                show(at: min(old ?? 0, new.count - 1))
            }
        }
        check()
    }

    /// A photo that has just arrived, or the other half of one.
    func add(_ item: CullItem, at place: Int) {
        if let known = places[item.id] {
            let isChanged = noticeChange(from: items[known], to: item)
            items[known] = item
            if let index = compared.firstIndex(where: { $0.id == item.id }) { compared[index] = item }
            if current?.id == item.id { replaceCurrent(with: item) }
            if isChanged { check() }
            return
        }
        items.insert(item, at: min(place, items.count))
        index()
        if looksForProblems || looksForFaces { check() }
    }

    /// The RAW of a pair takes the place of the JPEG that came before it. What was found in the JPEG,
    /// which can be much smaller, must not be compared with the RAWs around it.
    private func noticeChange(from old: CullItem, to new: CullItem) -> Bool {
        guard old.record.shown != new.record.shown else { return false }
        checks[new.id] = nil
        return true
    }

    /// The picture stays until the one of the RAW is open.
    private func replaceCurrent(with item: CullItem) {
        let isNewPicture = current?.record.shown != item.record.shown
        current = item
        guard isNewPicture else { return }
        opening?.cancel()
        opening = Task { await open(item, hasPicture: picture != nil) }
    }

    /// New notes about photos that are already in the row.
    func update(_ records: [PhotoRecord]) {
        var isChanged = false
        for record in records {
            guard let place = places[record.id], items[place].record != record else { continue }
            items[place].record = record
            if current?.id == record.id { current = items[place] }
            isChanged = true
        }
        if isChanged { regroup() }
    }

    private func index() {
        places = Dictionary(items.enumerated().map { ($1.id, $0) }) { first, _ in first }
        regroup()
        count()
    }

    /// Call when marks have changed. Counting thousands of photos can wait until the keys rest.
    func count() {
        counting?.cancel()
        counting = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let all = items.map { marks[$0.id] }
            let new = (marked: all.count { !$0.isEmpty }, picked: all.count { $0.flag == .pick })
            if new != tally { tally = new }
        }
    }

    private func regroup() {
        let new = PhotoGroups(items.map(\.record), pause: pause)
        if new != groups { groups = new }
        version += 1
        touched.send(nil)
    }

    /// The photos taken in one go with this one, itself among them.
    func group(of photo: URL) -> [CullItem] {
        guard let place = places[photo], let range = groups.group(of: place) else { return [] }
        return Array(items[range])
    }

    // MARK: Looking

    func show(_ photo: URL) {
        if let place = places[photo] { show(at: place) }
    }

    func show(at place: Int) {
        guard items.indices.contains(place) else { return }
        let item = items[place]
        if let old = currentPlace, old != place { direction = place > old ? 1 : -1 }
        if current?.id != item.id, !outlined.isEmpty { outlined = [] }
        current = item
        picture = loader.best(item) ?? loader.thumbnail(item.id).flatMap(Picture.init)
        fullPicture = loader.ready(item, .full)
        if !compared.isEmpty, !compared.contains(where: { $0.id == item.id }) { compare(around: place) }
        opening?.cancel()
        opening = Task { await open(item, hasPicture: false) }
        prepare()
    }

    private func open(_ item: CullItem, hasPicture: Bool) async {
        if !hasPicture, loader.best(item) == nil {
            let preview = await loader.load(item, .preview)
            guard current?.id == item.id else { return }
            if let preview, loader.ready(item, .screen) == nil { picture = preview }
        }
        // The photo at every pixel comes with it, so zooming in never waits.
        let sharp = await loader.load(item, .screen)
        guard current?.id == item.id, !Task.isCancelled else { return }
        if let sharp { picture = sharp } else if picture == nil { onProblem("\(item.name) could not be opened. It may have been moved.") }
        let full = await loader.load(item, .full)
        if current?.id == item.id { fullPicture = full }
    }

    /// The next photos in the direction of travel come first, then the last ones, then where the group keys would go.
    private func prepare() {
        guard let place = currentPlace else { return }
        func item(_ offset: Int) -> CullItem? { items.indices.contains(place + offset * direction) ? items[place + offset * direction] : nil }
        var wishes: [(item: CullItem, size: PhotoLoader.Size)] = compared.map { ($0, .screen) }
        func wish(_ offsets: [Int], _ size: PhotoLoader.Size) { wishes += offsets.compactMap(item).map { ($0, size) } }
        wish([1, 2, -1, 3], .screen)
        for target in [groups.jump(from: place, direction), groups.jump(from: place, -direction)].compactMap({ $0 }) { wishes.append((items[target], .screen)) }
        wish([4, 5, -2, 6, 7, 8, -3], .screen)
        loader.prepare(wishes)
    }

    func toggleZoom(at spot: CGPoint? = nil) { zoom.toggle(at: spot ?? focusSpot) }

    /// Where looking closely starts: the first face, or where the camera focused. In parts of the photo as it is turned on screen.
    var focusSpot: CGPoint? {
        guard let current else { return nil }
        let face = checks[current.id]?.faces.first.map { CGPoint(x: $0.area.centerX, y: $0.area.centerY) }
        let spot = face ?? current.record.facts?.focusPoint.map { CGPoint(x: $0.x, y: $0.y) }
        return spot.map(marks.turn(of: current.id).shown)
    }

    /// Turns the photo on screen. Its file stays as it is.
    func turn(by degrees: Int) {
        guard let current else { return }
        guard !isOnCard else { return say("Import the photo first, then you can rotate it", canUndo: false) }
        guard marks.turn([current.id], by: degrees) else { return }
        // Up close, the same spot stays in the middle.
        if zoom.isZoomed { zoom.look(at: LiveTurn.none.turned(by: degrees).shown(zoom.center)) }
        say(degrees < 0 ? "Rotated left" : "Rotated right")
    }

    func next(_ offset: Int) {
        guard let place = currentPlace else { return }
        show(at: place + offset)
    }

    /// The first or the last photo.
    func showEnd(isLast: Bool) { show(at: isLast ? items.count - 1 : 0) }

    func nextGroup(_ offset: Int) {
        guard let place = currentPlace, let target = groups.jump(from: place, offset) else { return }
        show(at: target)
        if !compared.isEmpty { compare(around: target) }
    }

    func nextUnrated() {
        guard let place = currentPlace else { return }
        // On from here, and then from the start again.
        let order = Array(items.indices.dropFirst(place + 1)) + Array(items.indices.prefix(place))
        guard let target = order.first(where: { marks[items[$0].id].flag == nil && marks[items[$0].id].stars == 0 }) else {
            say("Every photo has a flag or stars", canUndo: false)
            return
        }
        show(at: target)
    }

    func close() {
        opening?.cancel()
        current = nil
        picture = nil
        fullPicture = nil
        compared = []
        markSet = nil
        isDrawing = false
        said = nil
        outlined = []
        zoom.zoom(to: nil)
        loader.prepare([])
        loader.forget()
    }

    // MARK: Comparing

    var isComparing: Bool { !compared.isEmpty }

    /// Escape leaves the drawing, the marking buttons, the photos side by side and the zoom one after the other. False when nothing was left.
    func stepBack() -> Bool {
        guard current != nil else { return false }
        if isDrawing { toggleDrawing() } else if let markSet { toggleMarking(markSet) } else if isComparing { toggleCompare() } else if zoom.isZoomed { toggleZoom() } else { return false }
        return true
    }

    /// Puts the photo beside the others of its group, or beside the next one if it stands alone.
    func toggleCompare() {
        if isComparing { compared = [] } else if let place = currentPlace { compare(around: place) }
        prepare()
    }

    func compare(_ photos: some Sequence<URL>) {
        let chosen = photos.compactMap { places[$0] }.sorted().prefix(4).map { items[$0] }
        guard chosen.count > 1 else { return }
        isDrawing = false
        compared = chosen
        if !chosen.contains(where: { $0.id == current?.id }) { show(chosen[0].id) } else { prepare() }
    }

    /// Adds a photo to those side by side, or takes it away.
    func toggleCompared(_ photo: URL) {
        guard photo != current?.id || isComparing else { return show(photo) }
        var chosen = compared.isEmpty ? [current?.id].compactMap { $0 } : compared.map(\.id)
        if let index = chosen.firstIndex(of: photo) { chosen.remove(at: index) } else { chosen.append(photo) }
        if chosen.count > 1 {
            // The newest choice counts if there are more than fit.
            compare(chosen.suffix(4))
        } else {
            compared = []
            chosen.first.map(show)
        }
    }

    private func compare(around place: Int) {
        var range = groups.group(of: place) ?? place..<place + 1
        if range.count == 1 { range = place + 1 < items.count ? place..<place + 2 : max(0, place - 1)..<place + 1 }
        if range.count > 4 {
            let start = min(max(place - 1, range.lowerBound), range.upperBound - 4)
            range = start..<start + 4
        }
        isDrawing = false
        compared = range.count > 1 ? Array(items[range]) : []
    }

    /// Goes round the photos that are side by side.
    func nextCompared(_ offset: Int) {
        guard let current, let index = compared.firstIndex(where: { $0.id == current.id }) else { return }
        show(compared[(index + offset + compared.count) % compared.count].id)
    }

    // MARK: Marking

    func toggleMarking(_ set: Int) {
        if markSet == set { return markSet = nil }
        guard current != nil || !items.isEmpty else { return }
        markSet = set
        if current == nil { show(at: 0) }
    }

    func stopMarking() { markSet = nil }

    /// Drawing needs the pointer and the whole photo, so it takes the place of comparing.
    func toggleDrawing() {
        guard current != nil else { return }
        guard !isOnCard else { return say("Import the photo first, then you can draw on it", canUndo: false) }
        if !isDrawing { compared = [] }
        isDrawing.toggle()
    }

    func press(_ button: MarkButton, isHeld: Bool = false) {
        guard let current else { return }
        if isHeld, !button.hold.isEmpty {
            run(MarkButton.run(button.hold, on: marks[current.id]), named: button.hold.first?.title ?? "")
        } else {
            let result = button.press(on: marks[current.id])
            run(result, named: button.title(for: result.marks), takesAway: button.takesAway(from: marks[current.id]))
        }
    }

    /// Runs one action from a key or a menu, and then goes on if the photographer wants that.
    /// - Parameter isExact: Whether the photo keeps a mark that it has already. Otherwise giving the same again takes it away, as with a marking button.
    func run(_ action: MarkAction, isExact: Bool = false) {
        guard let current else { return }
        let takesAway = !isExact && MarkButton(action).takesAway(from: marks[current.id])
        var result = MarkButton.run([action], on: marks[current.id], takesAway: takesAway)
        // The photo stays when a mark is gone, or that would go unseen.
        if action.marks, movesOn, !takesAway, !result.marks.isEmpty, !isComparing { result.then = [.next] }
        run(result, named: action.title, takesAway: takesAway)
    }

    private func run(_ result: (marks: PhotoMarks, then: [MarkAction]), named title: String, takesAway: Bool = false) {
        guard let current else { return }
        var changes = [current.id: result.marks]
        var name = takesAway ? "Remove \(title)" : title
        if result.then.contains(.keepOnly) {
            let group = group(of: current.id)
            for item in group {
                var marks = item.id == current.id ? result.marks : marks[item.id]
                marks.flag = item.id == current.id ? .pick : .reject
                changes[item.id] = marks
            }
            name = group.count > 1 ? "Keep One of \(group.count)" : "Pick"
        }
        let isMarked = changes.contains { marks[$0.key] != $0.value }
        guard marks.set(changes, name: name) else { return }
        if isMarked {
            say(takesAway ? "\(title) removed" : result.marks.isEmpty && !result.then.contains(.keepOnly) ? "Marks removed" : name)
        }
        for action in result.then {
            switch action {
            case .next: next(1)
            case .previous: next(-1)
            case .nextUnrated: nextUnrated()
            case .nextGroup: nextGroup(1)
            case .previousGroup: nextGroup(-1)
            case .zoom: toggleZoom()
            case .compare: toggleCompare()
            case .lightroom where isOnCard: say("Import the photo first, then it can go to Lightroom", canUndo: false)
            case .lightroom:
                sendToLightroom([current])
                say("Sent to Lightroom", canUndo: false)
            case .finder: NSWorkspace.shared.activateFileViewerSelecting(current.record.files)
            default: break
            }
        }
    }

    /// Picks this photo, rejects the rest of its group, and goes to the next group.
    func keepOnly() {
        guard let current else { return }
        run((marks[current.id], [.keepOnly, .nextGroup]), named: "")
    }

    /// Gives the photo exactly these marks, from a menu.
    func mark(_ name: String, _ change: (inout PhotoMarks) -> Void) {
        guard let current else { return }
        var new = marks[current.id]
        change(&new)
        if marks.set([current.id: new], name: name) { say(name) }
    }

    func say(_ text: String, canUndo: Bool = true) {
        said = Said(text: text, canUndo: canUndo)
        hush?.cancel()
        hush = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { said = nil }
        }
    }

    /// What was said is over, as there is something to see now.
    func hushed() {
        hush?.cancel()
        said = nil
    }

    /// Goes back to the photo that an undo or redo changed.
    func returnTo(_ photos: [URL], saying text: String) {
        guard current != nil, let first = photos.compactMap({ places[$0] }).min() else { return }
        if !photos.contains(where: { $0 == current?.id }) { show(at: first) }
        say(text, canUndo: false)
    }

    // MARK: Suggestions

    /// What the Mac noticed about a photo, compared with the rest of its group.
    func remarks(on photo: URL) -> [PhotoCheck.Remark] {
        guard looksForProblems, let check = checks[photo] else { return [] }
        let others = group(of: photo).filter { $0.id != photo }.compactMap { checks[$0.id]?.sharpness }
        return check.remarks(comparedTo: others.max())
    }

    /// What the photographer has liked before, once there is enough to go by. Nil goes by focus and open eyes.
    var taste: Taste? { didSet { if taste != oldValue { touched.send(nil) } } }

    /// The one of a group to look at first, if one stands out.
    func suggestedBest(of photo: URL) -> URL? {
        guard looksForProblems else { return nil }
        let group = group(of: photo), known = group.compactMap { checks[$0.id] }
        guard let taste else { return PhotoCheck.best(of: group.map { checks[$0.id] }).map { group[$0].id } }
        guard known.count == group.count, known.count > 1 else { return nil }
        // Nobody picks a blink while there is a photo without one.
        func blinks(_ check: PhotoCheck) -> Bool { check.faces.contains(where: \.hasClosedEyes) }
        let open = known.indices.filter { !blinks(known[$0]) }, traits = Traits.of(group, checks)
        guard !open.isEmpty, open.count < known.count else { return taste.best(of: traits).map { group[$0].id } }
        let scores = taste.scores(of: traits)
        return open.max { scores[$0] < scores[$1] }.map { group[$0].id }
    }

    /// Why it is suggested: "sharper, eyes wide open".
    func reasons(for photo: URL) -> [String] {
        let group = group(of: photo)
        guard let place = group.firstIndex(where: { $0.id == photo }) else { return [] }
        return (taste ?? .usual).reasons(for: place, of: Traits.of(group, checks))
    }

    func know(_ known: [URL: PhotoCheck]) {
        guard !known.isEmpty else { return }
        checks.merge(known) { $1 }
        touched.send(nil)
    }

    /// What a small photo in the row shows besides the picture.
    struct Look: Equatable {
        var marks = PhotoMarks()
        var isCurrent = false
        var isCompared = false
        var isBest = false
        var remarks: [PhotoCheck.Remark] = []
        var isDrawnOn = false
        var turn = LiveTurn.none
        /// What to look at in it, in words.
        var alert: String?
    }

    func look(of photo: URL) -> Look {
        Look(marks: marks[photo], isCurrent: current?.id == photo, isCompared: compared.contains { $0.id == photo },
             isBest: suggestedBest(of: photo) == photo, remarks: remarks(on: photo), isDrawnOn: !marks.sketch(on: photo).isEmpty,
             turn: marks.turn(of: photo), alert: alerts[photo])
    }

    /// Looks at the photos nearest to the one on show first, a few at a time and only when nothing else is waiting.
    /// A look that has begun cannot be stopped, so those at work go on with the photos that came in the meantime. New
    /// ones for every photo of a fast series once took all threads, and Vision then waited forever.
    private func check() {
        for worker in 0..<2 where (looksForProblems || looksForFaces) && !workers.contains(worker) {
            workers.insert(worker)
            Task(priority: .background) {
                while looksForProblems || looksForFaces, let item = nextToCheck(worker) {
                    let check = await PhotoChecker.check(item, loader.ready(item, .full))
                    // It may be gone by now, or its RAW has come, which is looked at instead.
                    guard let place = places[item.id], items[place].record.shown == item.record.shown else { continue }
                    checks[item.id] = check ?? PhotoCheck(sharpness: nil, sharpest: nil)
                    touched.send(group(of: item.id).map(\.id))
                    if let check { onCheck(item, check) }
                }
                beingChecked[worker] = nil
                workers.remove(worker)
            }
        }
    }

    private var workers: Set<Int> = []
    private var beingChecked: [Int: URL] = [:]

    private func nextToCheck(_ worker: Int) -> CullItem? {
        let here = currentPlace ?? 0
        beingChecked[worker] = nil
        let taken = Set(beingChecked.values)
        let next = items.indices.filter { checks[items[$0].id] == nil && !taken.contains(items[$0].id) }.min { abs($0 - here) < abs($1 - here) }
        beingChecked[worker] = next.map { items[$0].id }
        return next.map { items[$0] }
    }
}

import AppKit
import Assist
import Combine
import CommandBox
import Library
import LiveTools
import Shoots
import Words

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
    /// Whether the page around the photo is arranged for an upright one. While someone runs through the photos it stays as it is, and
    /// follows the one they stop at.
    @Published private(set) var isUpright = false
    private var lastStep: ContinuousClock.Instant?, arranging: Task<Void, Never>?
    /// Steps that come sooner after each other than this are a run, and this long after the last one it is over.
    static let rest = Duration.milliseconds(350)
    /// As sharp as the screen can show the whole photo.
    @Published private(set) var picture: Picture?
    /// Every pixel.
    @Published private(set) var fullPicture: Picture?
    /// The same two as the camera made them.
    private var plain: Picture?, plainFull: Picture?
    /// What `picture` and `fullPicture` were made with.
    private var shownLook = PhotoAdjustment(), madeFull: (plain: Picture, look: PhotoAdjustment)?
    /// The full picture that is to be made next. Only the newest wish counts.
    private var wantedFull: (plain: Picture, look: PhotoAdjustment)?
    private var isMakingFull = false
    /// While a slider moves, until it rests. Then it is kept, as one step to undo.
    @Published private(set) var draft: PhotoAdjustment?
    private var draftName = ""
    /// The light that the RAW on show was taken in. Nil for a JPEG, whose colors only go warmer or cooler.
    @Published private(set) var light: RawLight?
    /// Until a RAW is open whose notes do not have the light, its temperature and tint are not known.
    @Published private(set) var isFindingLight = false
    /// The RAW on show, once exposure or white balance need it.
    private var raw: RawPhoto?
    private var openingRaw: Task<Void, Never>?, nextRaw: Task<Void, Never>?
    private var isHeld = false
    private var settling: Task<Void, Never>?
    /// The crop while it is drawn. All of the photo is on screen then.
    @Published private(set) var cropping: CropBox?
    /// The shape it keeps. Nil for any.
    @Published private(set) var cropRatio: FrameRatio?
    /// Whether the next click on the photo chooses something gray.
    @Published var isPickingGray = false
    /// Light and colors as the camera made them, for comparing.
    @Published private(set) var showsOriginal = false
    /// What photos get when they arrive, and whether that was a wide photo. It is forgotten with the shoot, so that it surprises no one later.
    @Published var lookForNew: (look: PhotoAdjustment, isWide: Bool)?
    /// Whether photos arrive here.
    var takesNewPhotos = false
    /// Where the sliders are, for scrolling over them.
    let sliderPlaces = Dictionary(uniqueKeysWithValues: Slider.allCases.map { ($0, PlaceFinder.Place()) })
    private var watchingMarks: AnyCancellable?
    @Published private(set) var groups = PhotoGroups()
    /// Photos side by side. The one on show is always among them.
    @Published private(set) var compared: [CullItem] = [] {
        didSet {
            touched.send((oldValue + compared).map(\.id))
            if compared.isEmpty, !oldValue.isEmpty { arrange() }
        }
    }
    /// The photo on show together with others, as one picture. It goes when another photo is shown.
    @Published var combined: CombinedPreview? { didSet { if oldValue !== combined { oldValue?.stop() } } }
    /// Where copies for the client go.
    var previewFolder: (URL) -> URL = { $0.deletingLastPathComponent().appendingPathComponent(ShootFiles.previewFolder, isDirectory: true) }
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
    /// Whether everyone in a group is followed while shooting.
    var looksForFaces = false { didSet { if looksForFaces != oldValue { check() } } }
    /// Whether faces are wanted for close-ups.
    var showsFaces = false { didSet { if showsFaces != oldValue { check() } } }
    private var hasChecks: Bool { looksForProblems || looksForFaces || showsFaces }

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
        // Undo, or the other desk.
        watchingMarks = marks.changed.sink { [weak self] photos in
            guard let self, let current, photos.contains(current.id), draft == nil else { return }
            arrange()
            develop()
        }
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
        if hasChecks { check() }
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
        arrange()
        guard isNewPicture else { return }
        leaveRaw()
        light = item.rawFile.flatMap(RawPhoto.light)
        opening?.cancel()
        opening = Task { await open(item, hasPicture: picture != nil) }
    }

    /// New notes about photos that are already in the row.
    func update(_ records: [PhotoRecord]) {
        var isChanged = false
        for record in records {
            guard let place = places[record.id], items[place].record != record else { continue }
            items[place].record = record
            if current?.id == record.id {
                current = items[place]
                arrange()
            }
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
        if current?.id != item.id {
            finishAdjusting()
            combined = nil
        }
        if let old = currentPlace, old != place { direction = place > old ? 1 : -1 }
        if current?.id != item.id {
            if !outlined.isEmpty { outlined = [] }
            leaveRaw()
            light = item.rawFile.flatMap(RawPhoto.light)
        }
        let now = ContinuousClock.now, isRunning = current != nil && lastStep.map { now - $0 < Self.rest } == true
        if current?.id != item.id { lastStep = now }
        current = item
        arrange(isRunning: isRunning)
        plain = loader.best(item) ?? loader.thumbnail(item.id).flatMap(Picture.init)
        plainFull = loader.ready(item, .full)
        develop()
        if !compared.isEmpty, !compared.contains(where: { $0.id == item.id }) { compare(around: place) }
        opening?.cancel()
        opening = Task { await open(item, hasPicture: false) }
        prepare()
    }

    /// Photos side by side, and one that is being cropped, stay where they are.
    private func arrange(isRunning: Bool = false) {
        arranging?.cancel()
        guard let current, compared.isEmpty, cropping == nil, current.record.pictureSize != nil else { return }
        let shape = shape(of: current), isUpright = shape.height > shape.width
        guard isUpright != self.isUpright else { return }
        guard isRunning else { return self.isUpright = isUpright }
        arranging = Task {
            try? await Task.sleep(for: Self.rest)
            if !Task.isCancelled { arrange() }
        }
    }

    private func open(_ item: CullItem, hasPicture: Bool) async {
        if !hasPicture, loader.best(item) == nil {
            let preview = await loader.load(item, .preview)
            guard current?.id == item.id else { return }
            if let preview, loader.ready(item, .screen) == nil { (plain, plainFull) = (preview, nil); develop() }
        }
        // The photo at every pixel comes with it, so zooming in never waits.
        let sharp = await loader.load(item, .screen)
        guard current?.id == item.id, !Task.isCancelled else { return }
        if let sharp { plain = sharp; develop(); if adjustment.changesLight { openRaw() } } else if picture == nil { onProblem(loc("\(item.name) could not be opened. It may have been moved.")) }
        let full = await loader.load(item, .full)
        if current?.id == item.id { plainFull = full; develop() }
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
        return spot.map(shownPlace)
    }

    /// Turns the photo on screen. Its file stays as it is.
    func turn(by degrees: Int) {
        guard let current else { return }
        guard !isOnCard else { return say(loc("Import the photo first, then you can rotate it"), canUndo: false) }
        settle()
        guard marks.turn([current.id], by: degrees) else { return }
        if let cropping {
            self.cropping = CropBox(LiveTurn.none.turned(by: degrees).shown(cropping.area))
            noticeCropRatio()
        }
        // Up close, the same spot stays in the middle.
        if zoom.isZoomed { zoom.look(at: LiveTurn.none.turned(by: degrees).shown(zoom.center)) }
        say(degrees < 0 ? loc("Rotated left") : loc("Rotated right"))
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
            say(loc("Every photo has a flag or stars"), canUndo: false)
            return
        }
        show(at: target)
    }

    func close() {
        opening?.cancel()
        arranging?.cancel()
        finishAdjusting()
        combined = nil
        leaveRaw()
        light = nil
        Task { await RawRoom.shared.forget() }
        current = nil
        (plain, plainFull, wantedFull, madeFull) = (nil, nil, nil, nil)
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
        if combined != nil { zoom.isZoomed ? toggleZoom() : toggleCombined() } else if cropping != nil { cancelCrop() } else if isPickingGray { isPickingGray = false } else if isDrawing { toggleDrawing() } else if let markSet { toggleMarking(markSet) } else if isComparing { toggleCompare() } else if zoom.isZoomed { toggleZoom() } else { return false }
        return true
    }

    /// Puts the photo beside the others of its group, or beside the next one if it stands alone.
    func toggleCompare() {
        combined = nil
        if cropping != nil { finishCrop() }
        isPickingGray = false
        if isComparing { compared = [] } else if let place = currentPlace { compare(around: place) }
        prepare()
    }

    /// Shows several photos as one.
    func combine(_ photos: [CullItem], as kind: PhotoSeries.Kind) {
        guard photos.count > 1, !isOnCard else { return }
        finishAdjusting()
        (compared, isDrawing, markSet, outlined) = ([], false, nil, [])
        zoom.zoom(to: nil)
        // It stands for the one that is on show, or the first of them.
        if !photos.contains(where: { $0.id == current?.id }) { show(photos[0].id) }
        combined = CombinedPreview(photos, kind: kind)
    }

    func compare(_ photos: some Sequence<URL>) {
        let chosen = photos.compactMap { places[$0] }.sorted().prefix(4).map { items[$0] }
        guard chosen.count > 1 else { return }
        combined = nil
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
        guard !isOnCard else { return say(loc("Import the photo first, then you can draw on it"), canUndo: false) }
        if !isDrawing { (compared, combined) = ([], nil) }
        if cropping != nil { finishCrop() }
        isPickingGray = false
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
        if let combined, action.marks { return mark(combined, action.title) { $0 = MarkButton.run([action], on: $0).marks } }
        if let combined, action == .lightroom {
            sendToLightroom(combined.items)
            return say(loc("\(combined.items.count) photos sent to Lightroom"), canUndo: false)
        }
        let takesAway = !isExact && MarkButton(action).takesAway(from: marks[current.id])
        var result = MarkButton.run([action], on: marks[current.id], takesAway: takesAway)
        // The photo stays when a mark is gone, or that would go unseen.
        if action.marks, movesOn, !takesAway, !result.marks.isEmpty, !isComparing { result.then = [.next] }
        run(result, named: action.title, takesAway: takesAway)
    }

    private func run(_ result: (marks: PhotoMarks, then: [MarkAction]), named title: String, takesAway: Bool = false) {
        guard let current else { return }
        var changes = [current.id: result.marks]
        var name = takesAway ? loc("Remove \(title)") : title
        if result.then.contains(.keepOnly) {
            let group = group(of: current.id)
            for item in group {
                var marks = item.id == current.id ? result.marks : marks[item.id]
                marks.flag = item.id == current.id ? .pick : .reject
                changes[item.id] = marks
            }
            name = group.count > 1 ? loc("Keep One of \(group.count)") : loc("Pick")
        }
        let isMarked = changes.contains { marks[$0.key] != $0.value }
        guard marks.set(changes, name: name) else { return }
        if isMarked {
            say(takesAway ? loc("\(title) removed") : result.marks.isEmpty && !result.then.contains(.keepOnly) ? loc("Marks removed") : name)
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
            case .lightroom where isOnCard: say(loc("Import the photo first, then it can go to Lightroom"), canUndo: false)
            case .lightroom:
                sendToLightroom([current])
                say(loc("Sent to Lightroom"), canUndo: false)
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

    /// What is given to a combined picture is meant for all of its photos.
    private func mark(_ combined: CombinedPreview, _ name: String, _ change: (inout PhotoMarks) -> Void) {
        let new = combined.items.map { item in
            var new = marks[item.id]
            change(&new)
            return (item.id, new)
        }
        if marks.set(Dictionary(new) { first, _ in first }, name: name) { say(loc("\(name), \(new.count) photos")) }
    }

    /// Gives the photo exactly these marks, from a menu.
    func mark(_ name: String, _ change: (inout PhotoMarks) -> Void) {
        guard let current else { return }
        if let combined { return mark(combined, name, change) }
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

    // MARK: Adjusting

    /// What a slider changes. The last two are kelvin and a tint for a RAW, and a way from blue to amber and from green to magenta for a JPEG.
    enum Slider: String, CaseIterable {
        case exposure = "Exposure", temperature = "Temp", tint = "Tint"

        /// For VoiceOver.
        var name: String { self == .temperature ? loc("Temperature") : loc(key: rawValue) }
    }

    /// Whether temperatures are in kelvin.
    var isRaw: Bool { light != nil }

    func range(of slider: Slider) -> ClosedRange<Double> {
        switch slider {
        case .exposure: PhotoAdjustment.exposures
        case .temperature: isRaw ? WhiteBalance.temperatures : PhotoAdjustment.colors
        case .tint: isRaw ? WhiteBalance.tints : PhotoAdjustment.colors
        }
    }

    /// Where a slider stands without a change: for a RAW, the white balance it was shot with.
    func start(of slider: Slider) -> Double {
        switch slider {
        case .exposure: 0
        case .temperature: light?.asShot.kelvin ?? 0
        case .tint: light?.asShot.tint ?? 0
        }
    }

    func value(of slider: Slider) -> Double {
        let look = adjustment
        return switch slider {
        case .exposure: look.exposure
        case .temperature: light.map { (look.balance ?? $0.asShot).kelvin } ?? look.warmth
        case .tint: light.map { (look.balance ?? $0.asShot).tint } ?? look.tint
        }
    }

    func words(for slider: Slider) -> String {
        let value = value(of: slider)
        if isFindingLight, slider != .exposure { return "…" }
        return switch slider {
        case .exposure: PhotoAdjustment.stops(value)
        case .temperature where isRaw: WhiteBalance.words(kelvin: value)
        default: PhotoAdjustment.points(value)
        }
    }

    private func set(_ slider: Slider, to value: Double, in look: inout PhotoAdjustment) {
        guard let light else {
            guard slider == .exposure || !isFindingLight else { return }
            switch slider {
            case .exposure: look.exposure = value
            case .temperature: look.warmth = value
            case .tint: look.tint = value
            }
            return
        }
        let old = look.balance ?? light.asShot
        switch slider {
        case .exposure: return look.exposure = value
        case .temperature: look.balance = WhiteBalance(kelvin: value, tint: old.tint)
        case .tint: look.balance = WhiteBalance(kelvin: old.kelvin, tint: value)
        }
        // Back where it was, nothing is changed.
        if look.balance == light.asShot { look.balance = nil }
    }

    /// Of the photo on show, also while it is being changed.
    var adjustment: PhotoAdjustment { current.map { draft ?? marks.adjustment(of: $0.id) } ?? PhotoAdjustment() }

    /// What is left of a photo on screen. Nil for all of it.
    func crop(of item: CullItem) -> PhotoCrop? {
        guard item.id == current?.id else { return marks.adjustment(of: item.id).crop }
        return cropping == nil ? adjustment.crop : nil
    }

    /// The shape of a photo on screen.
    func shape(of item: CullItem) -> CGSize { item.record.shape(turned: marks.turn(of: item.id), crop: crop(of: item)) }

    /// From a place in the file of the photo on show to the one on screen, or to the nearest that is left.
    func shownPlace(_ place: CGPoint) -> CGPoint {
        guard let current else { return place }
        let inner = crop(of: current)?.inner(place) ?? place
        return marks.turn(of: current.id).shown(CGPoint(x: min(max(inner.x, 0), 1), y: min(max(inner.y, 0), 1)))
    }

    /// All of the photo on show as the camera made it, where places count in the file.
    var wholePicture: Picture? { plainFull ?? plain }
    /// What to measure. While a slider moves, the full picture may be a step behind.
    var measuredPicture: Picture? { madeFull?.look == shownLook ? fullPicture ?? picture : picture }

    /// How a photo looks on screen now, also while one of its sliders moves.
    func look(of item: CullItem) -> PhotoAdjustment {
        guard item.id == current?.id else { return marks.adjustment(of: item.id) }
        var look = showsOriginal ? PhotoAdjustment(crop: adjustment.crop) : adjustment
        if cropping != nil { look.crop = nil }
        return look
    }

    /// Makes what is on screen from what the camera made.
    private func develop() {
        guard let current else { return }
        let look = look(of: current)
        picture = plain.map { plain in
            (look.changesLight ? raw?.finished(look, size: plain.size) : nil) ?? plain.adjusted(look, light: light)
        }
        shownLook = look
        wantedFull = nil
        guard let plainFull else {
            (fullPicture, madeFull) = (nil, nil)
            return
        }
        if let madeFull, madeFull.plain == plainFull, madeFull.look == look, fullPicture != nil { return }
        guard !look.isEmpty else {
            fullPicture = plainFull
            madeFull = (plain: plainFull, look: look)
            return
        }
        // The last one stays until the new one is there, if it is of the same photo and shape.
        if madeFull?.plain != plainFull || madeFull?.look.crop != look.crop { (fullPicture, madeFull) = (nil, nil) }
        guard draft == nil || zoom.isZoomed else { return }
        // It comes with the RAW, or else it would be made twice and look different.
        if look.changesLight, raw == nil, openingRaw != nil { return }
        wantedFull = (plainFull, look)
        makeFull()
    }

    // MARK: The RAW

    /// Gets the RAW on show ready, so that a slider follows at once. Until then, the camera's picture stands in.
    func openRaw() {
        guard raw == nil, openingRaw == nil, !isOnCard, let current, let file = current.rawFile else { return }
        isFindingLight = light == nil
        openingRaw = Task {
            // Photos that are only leafed through are not opened. It is work for a second, and the sliders are always there.
            if await !RawRoom.shared.has(file) { try? await Task.sleep(for: .milliseconds(adjustment.changesLight ? 120 : 400)) }
            guard !Task.isCancelled, let shown = await loader.load(current, .screen), !Task.isCancelled else { return }
            let found = await RawRoom.shared.open(file, shown: shown)
            guard !Task.isCancelled else { return }
            (raw, openingRaw) = (found, nil)
            if let found, light != found.light { light = found.light }
            isFindingLight = false
            if adjustment.changesLight {
                madeFull = nil
                develop()
                keepSmall()
            }
            nextRaw = Task { await openNextRaw() }
        }
    }

    /// Going on through a series that is adjusted shows each photo finished at once.
    private func openNextRaw() async {
        guard let place = currentPlace, items.indices.contains(place + direction) else { return }
        let next = items[place + direction]
        guard marks.adjustment(of: next.id).changesLight, let file = next.rawFile, let shown = await loader.load(next, .screen), !Task.isCancelled else { return }
        _ = await RawRoom.shared.open(file, shown: shown)
    }

    private func leaveRaw() {
        openingRaw?.cancel()
        nextRaw?.cancel()
        openingRaw = nil
        if isFindingLight { isFindingLight = false }
        raw?.dropFull()
        raw = nil
    }

    /// The small picture of an adjusted RAW is made from the large one.
    private func keepSmall() {
        guard raw != nil, let current, let picture, cropping == nil, !showsOriginal, shownLook == adjustment, shownLook.changesLight,
              let image = picture.shrunk(to: 480)?.image else { return }
        loader.keep(image, of: current.id, shownLook)
        touched.send([current.id])
    }

    private func makeFull() {
        guard !isMakingFull else { return }
        isMakingFull = true
        Task {
            while let wish = wantedFull {
                wantedFull = nil
                let made = await PhotoLab.shared.adjust(wish.plain, wish.look, raw: raw, staysReady: true)
                // Another photo may be on show by now.
                if plainFull == wish.plain, shownLook.crop == wish.look.crop {
                    fullPicture = made
                    madeFull = wish
                }
            }
            isMakingFull = false
        }
    }

    /// Sets a slider to a value: stops for the exposure, kelvin for the temperature of a RAW.
    /// - Parameter isHeld: a finger is still on it.
    func adjust(_ slider: Slider, to value: Double, isHeld: Bool = false) {
        change(slider.name, isHeld: isHeld) { set(slider, to: value, in: &$0) }
    }

    /// What someone drags to, without crumbs. Whole stops and the start are easy to hit.
    func drag(_ slider: Slider, to value: Double, isHeld: Bool) {
        var value = value
        switch slider {
        case .exposure:
            value = (value * 20).rounded() / 20
            if abs(value - value.rounded()) < 0.08 { value = value.rounded() }
        case .temperature where isRaw:
            // The same distance on the slider everywhere, as it goes by reciprocal kelvin.
            value = abs(1e6 / value - 1e6 / start(of: slider)) < 3 ? start(of: slider) : RawLight.rounded(value)
        default: value = abs(value - start(of: slider)) < 2 ? start(of: slider) : value.rounded()
        }
        adjust(slider, to: value, isHeld: isHeld)
    }

    /// One notch of a wheel, or a key: a third of a stop, as on the camera, or a small step of color.
    func step(_ slider: Slider, by steps: Int) {
        let value = value(of: slider)
        switch slider {
        case .exposure: adjust(slider, to: (((value * 3).rounded() + Double(steps)) / 3 * 100).rounded() / 100)
        case .temperature where isRaw:
            let new = RawLight.rounded(1e6 / max(1e6 / value - 4 * Double(steps), 20))
            adjust(slider, to: steps > 0 ? max(new, value + 50) : min(new, value - 50))
        case .temperature: adjust(slider, to: ((value / 5).rounded() + Double(steps)) * 5)
        case .tint: adjust(slider, to: ((value / 2).rounded() + Double(steps)) * 2)
        }
    }

    /// Changes in quick succession become one step to undo.
    private func change(_ name: String, isHeld: Bool = false, _ body: (inout PhotoAdjustment) -> Void) {
        guard current != nil else { return }
        guard !isOnCard else { return say(loc("Import the photo first, then you can adjust it"), canUndo: false) }
        guard combined == nil else { return say(loc("Go back to the single photo to adjust it (Esc)"), canUndo: false) }
        if draftName != name { settle() }
        var new = adjustment
        body(&new)
        if showsOriginal { showsOriginal = false }
        (draft, draftName, self.isHeld) = (new, name, isHeld)
        if new.changesLight { openRaw() }
        develop()
        settling?.cancel()
        guard !isHeld else { return }
        settling = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { settle() }
        }
    }

    /// The slider was let go.
    func letGo() {
        isHeld = false
        settle()
    }

    /// Keeps what was changed.
    private func settle() {
        settling?.cancel()
        guard let new = draft, let current else { return draft = nil }
        // Kept first, so that the old look does not flash up. The full picture is made once the draft is gone.
        keepSmall()
        marks.adjust([current.id: new], name: draftName)
        draft = nil
        develop()
    }

    /// Before the photo goes anywhere else, so that a crop still being drawn or a slider just moved goes along.
    func finishEdits() {
        if cropping != nil { finishCrop() }
        settle()
    }

    /// Before another photo is shown.
    private func finishAdjusting() {
        finishEdits()
        if showsOriginal { showsOriginal = false }
        if isPickingGray { isPickingGray = false }
    }

    func resetAdjustment(_ slider: Slider? = nil) {
        guard let current else { return }
        if let slider { return change(loc("Reset \(slider.name)")) { set(slider, to: start(of: slider), in: &$0) } }
        settle()
        if cropping != nil { cancelCrop() }
        if !adjustment.isEmpty, marks.adjust([current.id: PhotoAdjustment()], name: loc("Reset Adjustments")) { say(loc("Adjustments removed")) }
    }

    /// As it was typed.
    /// - Returns: why it could not be done.
    func edit(_ edit: PhotoEdit) async -> String? {
        guard let photo = current?.id else { return loc("Open a photo first") }
        guard !isOnCard else { return loc("Import the photo first, then you can adjust it") }
        if cropping != nil { finishCrop() }
        // The white balance of a RAW begins at the one that it was shot with, which is in the file.
        let needsLight = switch edit {
        case .kelvin, .kelvinBy, .warmerBy, .magentaBy, .tint: current?.rawFile != nil && light == nil
        default: false
        }
        if needsLight {
            openRaw()
            for _ in 0..<250 where light == nil && openingRaw != nil && current?.id == photo { try? await Task.sleep(for: .milliseconds(20)) }
            guard current?.id == photo else { return loc("Another photo was opened") }
        }
        switch edit {
        case .exposure(let stops): adjust(.exposure, to: stops)
        case .exposureBy(let stops): adjust(.exposure, to: ((value(of: .exposure) + stops) * 100).rounded() / 100)
        case .kelvin(let kelvin):
            guard isRaw else { return loc("Only a RAW has a color temperature. Type warmer or cooler") }
            adjust(.temperature, to: kelvin)
        case .kelvinBy(let kelvin):
            guard isRaw else { return loc("Only a RAW has a color temperature. Type warmer or cooler") }
            adjust(.temperature, to: value(of: .temperature) + kelvin)
        case .warmerBy(let steps): step(.temperature, by: steps)
        case .magentaBy(let steps): step(.tint, by: steps)
        case .tint(let tint): adjust(.tint, to: tint)
        case .crop(let width, let height):
            toggleCropping()
            chooseCropRatio(width == 0 ? originalRatio : FrameRatio(width, height))
        case .reset([]): resetAdjustment()
        case .reset(let parts):
            for part in parts {
                switch part {
                case .exposure: resetAdjustment(.exposure)
                case .temperature: resetAdjustment(.temperature)
                case .tint: resetAdjustment(.tint)
                case .crop: change(loc("Crop")) { $0.crop = nil }
                }
            }
        }
        return nil
    }

    func toggleOriginal() {
        guard current != nil else { return }
        guard showsOriginal || adjustment.changesLight else { return say(loc("Exposure and colors are as the camera made them"), canUndo: false) }
        settle()
        showsOriginal.toggle()
        develop()
        say(showsOriginal ? loc("Original") : loc("Adjusted"), canUndo: false)
    }

    func togglePickingGray() {
        guard !isOnCard else { return say(loc("Import the photo first, then you can adjust it"), canUndo: false) }
        if cropping != nil { finishCrop() }
        (isDrawing, compared) = (false, [])
        isPickingGray.toggle()
    }

    /// - Parameter place: on the photo as it is on screen.
    func pickGray(at place: CGPoint) {
        guard let current, let picture = wholePicture else { return }
        if light != nil, raw == nil, current.rawFile != nil {
            // It is there in a moment. If it cannot be opened, the camera's picture has to do.
            openRaw()
            if let openingRaw {
                Task {
                    await openingRaw.value
                    if self.current?.id == current.id, isPickingGray { raw == nil ? say(loc("This RAW cannot be measured"), canUndo: false) : pickGray(at: place) }
                }
            }
            return
        }
        let inner = marks.turn(of: current.id).sent(place), spot = crop(of: current)?.outer(inner) ?? inner
        var new = adjustment
        var isDone = false
        if let patch = picture.color(at: spot)?.patch {
            if let light, let raw {
                if [patch.red, patch.green, patch.blue].allSatisfy({ (8...250).contains($0) }), let balance = raw.color(at: spot).flatMap(light.balance) {
                    new.balance = balance == light.asShot ? nil : balance
                    isDone = true
                }
            } else {
                isDone = new.neutralize(patch, PhotoAdjustment.Curve(picture.colors))
            }
        }
        guard isDone else { return say(loc("Too bright, too dark or too colorful. Choose something gray or off-white"), canUndo: false) }
        isPickingGray = false
        change(loc("White Balance")) { $0 = new }
        settle()
        say(new.balance.map { loc("White balance set to \(WhiteBalance.words(kelvin: $0.kelvin)), tint \(PhotoAdjustment.points($0.tint))") } ?? loc("White balance set"))
    }

    /// Gives other photos the look of this one. A crop only fits photos held the same way.
    func giveLook(to items: [CullItem]) {
        guard let current else { return }
        settle()
        let look = adjustment, isWide = current.record.isWide
        let new = Dictionary(items.filter { $0.id != current.id }.map { item in
            (item.id, (item.record.isWide == isWide ? look : look.light).suited(toRaw: item.rawFile != nil))
        }) { first, _ in first }
        guard !new.isEmpty, marks.adjust(new, name: loc("Adjust \(new.count) \(new.count == 1 ? loc("Photo") : loc("Photos"))")) else { return }
        say(new.count == 1 ? loc("1 more photo looks like this one") : loc("\(new.count) more photos look like this one"))
    }

    /// What a photo gets that has just arrived.
    func welcome(_ record: PhotoRecord) {
        guard let lookForNew, marks.adjustment(of: record.id).isEmpty else { return }
        let look = (record.isWide == lookForNew.isWide ? lookForNew.look : lookForNew.look.light).suited(toRaw: CullItem(record).rawFile != nil)
        if !look.isEmpty { marks.adjust(look, for: record.id) }
    }

    func useForNewPhotos(_ isOn: Bool) {
        settle()
        lookForNew = isOn ? current.map { (look: adjustment, isWide: $0.record.isWide) } : nil
    }

    // MARK: Cropping

    func toggleCropping() {
        guard let current else { return }
        guard cropping == nil else { return finishCrop() }
        combined = nil
        guard !isOnCard else { return say(loc("Import the photo first, then you can crop it"), canUndo: false) }
        settle()
        (isDrawing, isPickingGray, compared, markSet) = (false, false, [], nil)
        zoom.zoom(to: nil)
        cropping = CropBox(adjustment.crop.map { marks.turn(of: current.id).shown($0.area) } ?? CGRect(x: 0, y: 0, width: 1, height: 1))
        noticeCropRatio()
        develop()
    }

    func finishCrop() {
        guard let current, let box = cropping else { return }
        let new = PhotoCrop(marks.turn(of: current.id).sent(box.area))
        cropping = nil
        change(loc("Crop")) { $0.crop = new }
        settle()
    }

    func cancelCrop() {
        cropping = nil
        develop()
    }

    func crop(to box: CropBox) { if cropping != nil { cropping = box } }

    /// Of the whole photo as it is turned on screen, width by height.
    private var wholeShape: CGSize { current.map { $0.record.shape(turned: marks.turn(of: $0.id)) } ?? CGSize(width: 3, height: 2) }
    var originalRatio: FrameRatio { FrameRatio(wholeShape.width, wholeShape.height) }

    /// Nil for any shape.
    func chooseCropRatio(_ ratio: FrameRatio?) {
        cropRatio = ratio
        cropping = cropping?.shaped(ratio?.value.map { $0 * wholeShape.height / wholeShape.width })
    }

    /// Upright instead of wide, and back.
    func flipCrop() {
        guard let box = cropping else { return }
        if let cropRatio, cropRatio != originalRatio { return chooseCropRatio(cropRatio.turned) }
        let now = box.area.width * wholeShape.width / (box.area.height * wholeShape.height), wasOriginal = cropRatio != nil
        chooseCropRatio(FrameRatio(1, now))
        if !wasOriginal { chooseCropRatio(nil) }
    }

    /// A crop from before keeps its shape if it is one of the usual ones.
    private func noticeCropRatio() {
        guard let box = cropping else { return }
        let now = box.area.width * wholeShape.width / (box.area.height * wholeShape.height)
        let known = ([originalRatio] + FrameRatio.usual).first { abs(($0.value ?? 0) / now - 1) < 0.004 }
        cropRatio = box.isWhole ? nil : known
        cropping = CropBox(box.area, aspect: cropRatio == nil ? nil : box.area.width / box.area.height)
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
        var adjustment = PhotoAdjustment()
        /// What to look at in it, in words.
        var alert: String?
    }

    func look(of photo: URL) -> Look {
        Look(marks: marks[photo], isCurrent: current?.id == photo, isCompared: compared.contains { $0.id == photo },
             isBest: suggestedBest(of: photo) == photo, remarks: remarks(on: photo), isDrawnOn: !marks.sketch(on: photo).isEmpty,
             turn: marks.turn(of: photo), adjustment: marks.adjustment(of: photo), alert: alerts[photo])
    }

    /// Looks at the photos nearest to the one on show first, a few at a time and only when nothing else is waiting.
    /// A look that has begun cannot be stopped, so those at work go on with the photos that came in the meantime. New
    /// ones for every photo of a fast series once took all threads, and Vision then waited forever.
    private func check() {
        for worker in 0..<2 where hasChecks && !workers.contains(worker) {
            workers.insert(worker)
            Task(priority: .background) {
                while hasChecks, let item = nextToCheck(worker) {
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

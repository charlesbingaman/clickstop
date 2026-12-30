import AppKit
import Cameras
import Combine
import Manual
import Shortcuts
import SwiftUI
import Words

/// The guided tour. It says what to do, looks whether it was done, and goes on by itself. Nothing is locked meanwhile.
@MainActor
final class TourGuide: ObservableObject {
    enum Stage: Equatable {
        /// There is something to do, or to see.
        case open
        /// It is like this already.
        case already
        /// Done a moment ago.
        case done
        /// This has to be there first.
        case waiting(TourState.Fact)
        /// After the last step of a chapter.
        case end
    }

    @Published private(set) var chapter: TourChapter?
    @Published private(set) var index = 0
    @Published private(set) var stage = Stage.open
    /// In a small window the toolbar has no room for the button that this step is about.
    @Published private(set) var isInMoreMenu = false
    /// Whether it is taking a few photos by itself, so that there are some to choose from.
    @Published private(set) var isFilling = false

    weak var help: HelpDesk?
    private var model: ShootingModel?
    private weak var settings: ScreenSettings?
    private var input: InputMonitor?
    private let panels = TourPanels()

    private var watch: Task<Void, Never>?
    /// How things were when the step began. Nil until everything is there that it needs.
    private var start: TourState?
    private var last = TourState()
    private var lastChange = Date()
    private var doneSince = Date()
    /// Whether the app shows the place where the step happens. From then on the person goes where they like.
    private var hasArrived = false
    private var isNew = true
    private var marks: AnyCancellable?
    private var markChanges = 0

    /// How long everything has to be quiet after a step was done, and the longest it waits for that.
    private static let pause = 1.4, patience = 6.0

    private var use: MainUse { help?.mainUse ?? .products }
    var isRunning: Bool { chapter != nil }
    var step: TourStep? { chapter.flatMap { $0.steps.indices.contains(index) ? $0.steps[index] : nil } }
    var isPractice: Bool { Storage.isTryout }

    func follow(_ model: ShootingModel, _ settings: ScreenSettings, _ input: InputMonitor) {
        (self.model, self.settings, self.input) = (model, settings, input)
        marks = model.marks.changed.sink { [weak self] _ in self?.markChanges += 1 }
    }

    // MARK: From step to step

    /// - Parameter id: a step. If it is not in the tour for this kind of work, it is taken from another one.
    func start(at id: String?) {
        guard let id, let found = Tour.place(of: id, for: use) ?? MainUse.allCases.lazy.compactMap({ Tour.place(of: id, for: $0) }).first else { return }
        chapter = found.chapter
        input?.window?.makeKeyAndOrderFront(nil)
        go(to: found.index)
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                self?.look()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func start(_ chapter: TourChapter) { start(at: chapter.steps.first?.id) }

    func next() {
        guard let step, let chapter else { return }
        if stage == .end {
            if let following { start(following) } else { end() }
            return
        }
        // Seeing it is all there is to do.
        if step.goal == nil || stage == .already { help?.learn(step.id) }
        if index + 1 < chapter.steps.count { go(to: index + 1) } else { finishChapter() }
    }

    func back() {
        if stage == .end { go(to: index) } else if index > 0 { go(to: index - 1) }
    }

    /// These are not on a screen with few controls, or cannot be tried there.
    private static let forAll: Set<String> = ["own-dials", "burst", "setups", "series"]
    private static let spotsForAll: Set<TourSpot> = [.series, .client, .setups, .onSet]
    private var broughtControls = false

    private func bringControls(for step: TourStep) {
        guard let settings, !settings.choices.showsAllControls, Self.forAll.contains(step.id) || step.spot.map(Self.spotsForAll.contains) == true else { return }
        settings.choices.showsAllControls = true
        broughtControls = true
    }

    func end() {
        if broughtControls {
            settings?.choices.showsAllControls = false
            broughtControls = false
        }
        watch?.cancel()
        watch = nil
        chapter = nil
        isFilling = false
        panels.close()
    }

    /// The chapter after this one.
    var following: TourChapter? {
        let all = Tour.chapters(for: use)
        return all.firstIndex { $0.id == chapter?.id }.flatMap { all.indices.contains($0 + 1) ? all[$0 + 1] : nil }
    }

    private func go(to index: Int) {
        (self.index, stage, start, hasArrived, isNew) = (index, .open, nil, false, true)
        guard let step, let keys = settings?.keys else { return }
        bringControls(for: step)
        // The card never takes the keyboard, so VoiceOver would not find out about it.
        AccessibilityNotification.Announcement("\(step.title). \(step.text.plain(keys))").post()
        look()
    }

    private func finishChapter() {
        (stage, isNew) = (.end, true)
        AccessibilityNotification.Announcement(loc("End of the chapter")).post()
    }

    // MARK: Looking

    private func look() {
        guard let step, let window = input?.window, window.isVisible else {
            // The window was closed.
            if isRunning, input?.window?.isMiniaturized != true, !NSApp.isHidden { end() }
            return
        }
        let now = state()
        if now != last { (last, lastChange) = (now, Date()) }
        if stage == .done {
            let isQuiet = Date().timeIntervalSince(lastChange) > Self.pause || Date().timeIntervalSince(doneSince) > Self.patience
            if isQuiet, window.attachedSheet == nil, !step.isInUse(now) { next() }
        } else if stage != .end {
            judge(step, now, window)
        }
        show(on: window)
    }

    private func judge(_ step: TourStep, _ now: TourState, _ window: NSWindow) {
        // The first photo of the practice photos is not enough to go on with.
        guard !isFilling else { return }
        // What is being filled in is not taken away.
        if !hasArrived, window.attachedSheet == nil || step.place == nil { hasArrived = arrive(at: step.place) }
        // Before looking for what is missing, as doing it may have taken that away.
        if stage == .open, let start, step.isDone(from: start, now: now) {
            help?.learn(step.id)
            (stage, doneSince, lastChange) = (.done, Date(), Date())
            return
        }
        if let missing = missing(for: step, now) {
            start = nil
            if stage != .waiting(missing) { stage = .waiting(missing) }
            return
        }
        guard hasArrived || step.place == nil else { return }
        // What changed on the way there was not the person.
        if start == nil {
            start = state()
            stage = isAlready(step, now) ? .already : .open
        } else if stage == .already, !isAlready(step, now) {
            (start, stage) = (now, .open)
        }
    }

    private func isAlready(_ step: TourStep, _ now: TourState) -> Bool {
        switch step.goal {
        case .on, .off: step.goal?.isMet(from: now, now: now) == true
        default: false
        }
    }

    private func missing(for step: TourStep, _ now: TourState) -> TourState.Fact? {
        if let needs = step.needs, !now[has: needs] { return needs }
        guard let library = model?.library, step.place == .grid || step.place == .culling, library.hasLooked, library.counts.all == 0 else { return nil }
        return .photos
    }

    // MARK: Going there

    /// False as long as it is not there.
    private func arrive(at place: KeyPlace?) -> Bool {
        guard let model, let place else { return true }
        let library = model.library, importer = model.importer, desk = model.desk
        if place != .importing, importer.isOpen { importer.isOpen = false }
        switch place {
        case .live:
            if library.isOpen { library.isOpen = false }
            if desk.current != nil { model.closeReview() }
        case .photo:
            if library.isOpen { library.isOpen = false }
            if desk.current == nil, !desk.items.isEmpty { desk.show(at: 0) }
            return desk.current != nil
        case .grid:
            if !library.isOpen { library.isOpen = true }
            if library.isCulling { library.stopCulling() }
        case .culling, .card:
            if !library.isOpen { library.isOpen = true }
            if !library.isCulling, library.count > 0 { library.cull() }
            return library.isCulling
        case .importing:
            if !importer.isOpen { importer.isOpen = true }
        }
        return true
    }

    /// With the simulated camera only: a few photos to choose from.
    func takePhotos() {
        guard isPractice, !isFilling, let model, model.isConnected else { return }
        isFilling = true
        model.library.isOpen = false
        Task {
            let before = model.desk.items.count
            for number in 1...5 where isRunning {
                model.takePhoto(autofocus: false)
                for _ in 0..<40 where model.desk.items.count < before + number { try? await Task.sleep(for: .milliseconds(100)) }
            }
            // The library needs a moment to find them, and culling begins with those that it knows.
            if isRunning, step?.place == .grid || step?.place == .culling {
                model.library.isOpen = true
                for _ in 0..<40 where model.library.counts.all < before + 5 { try? await Task.sleep(for: .milliseconds(100)) }
            }
            (isFilling, hasArrived) = (false, false)
        }
    }

    // MARK: What there is to see

    private func state() -> TourState {
        var now = TourState()
        guard let model, let settings else { return now }
        let choices = settings.choices, library = model.library, focus = model.focus, shown = library.isOpen ? library.desk : model.desk
        func name(_ setting: CameraSetting) -> String { model.value(of: setting)?.name ?? "" }
        now[has: .connected] = model.isConnected
        now[.shoot] = model.shoots.current?.title ?? ""
        now[.set] = model.shoots.current.map { "\($0.title) \($0.set)" } ?? ""
        now[.exposure] = [.shutterSpeed, .aperture, .iso, .exposureCompensation].map(name).joined(separator: " ")
        (now[.mode], now[.format]) = (name(.mode), name(.quality))
        now[has: .continuous] = name(.drive).localizedCaseInsensitiveContains("continuous")
        now[.focus] = focus.lastPlace.map { "\($0.x) \($0.y)" } ?? ""
        now[has: .focusBar] = focus.isOpen
        now[has: .stackStart] = focus.nearMark != nil
        now[.series] = model.series.plan.isJustOnePhoto ? "" : "\(model.series.plan)"
        now[has: .onePhoto] = model.series.plan.isJustOnePhoto
        now[has: .cameraSettings] = model.showsCameraSettings
        now[has: .choosesControls] = settings.isChoosingControls
        now[.setups] = settings.setups.map(\.name).joined(separator: "\n")
        now[.photos] = model.desk.items.isEmpty ? "" : "\(model.desk.items.count)"
        now[has: .photoOpen] = !library.isOpen && model.desk.current != nil
        now[.photo] = shown.current?.id.path ?? ""
        now[.marks] = "\(markChanges)"
        now[.zones] = shown.markSet.map { "\($0)" } ?? ""
        now[.compared] = "\(shown.compared.count)"
        now[has: .histogram] = choices.showsHistogram
        now[.scope] = choices.scopes.kind.rawValue
        now[has: .highlights] = choices.tools.highlights
        now[has: .grid] = choices.showsGuides
        now[.gridDesign] = "\(choices.overlayIndex) " + choices.overlaySet.shown.map(\.rawValue).sorted().joined(separator: " ")
        now[.zoom] = model.isZoomed ? "\(model.zoomFactor)" : ""
        now[.rotation] = "\(model.turn.rawValue)"
        now[has: .pictureOverlay] = choices.showsLastPhoto
        now[.pictureFade] = "\(choices.picture.opacity)"
        now[has: .editingLines] = settings.isEditingLines
        now[has: .onSet] = model.onSet.isOpen
        now[has: .watchesSet] = model.onSet.choices.watchesSet
        now[has: .looksForDust] = model.onSet.choices.findsFlaws
        now[has: .followsGroup] = model.onSet.choices.followsGroups
        now[has: .voice] = model.voice.isOn
        now[has: .clientPanel] = model.client.isOpen
        now[has: .library] = library.isOpen
        now[has: .culling] = library.isOpen && library.isCulling
        now[has: .search] = library.isOpen && !library.filter.text.isEmpty
        now[has: .importing] = model.importer.isOpen
        return now
    }

    private func show(on window: NSWindow) {
        guard isRunning, let settings else { return }
        var spot: CGRect?
        if let step, window.attachedSheet == nil {
            switch stage {
            case .open, .already, .done: spot = step.spot.flatMap { TourSpots.frame(of: $0, in: window) }
            case .waiting(.photos) where step.place != .culling && step.place != .grid: spot = TourSpots.frame(of: .shutter, in: window)
            case .waiting(.shoot): spot = TourSpots.frame(of: .shoot, in: window)
            default: break
            }
        }
        // The way to a button is no use to someone who has already opened what it opens.
        let opened: TourState.Fact? = switch step?.spot {
        case .onSet: .onSet
        case .client: .clientPanel
        case .cameraSettings: .cameraSettings
        default: nil
        }
        let isOpen = opened.map { last[has: $0] } ?? false
        let isInMoreMenu = spot == nil && !isOpen && window.attachedSheet == nil && step?.spot.map { TourSpots.isInMoreMenu($0, in: window) } ?? false
        if self.isInMoreMenu != isInMoreMenu { self.isInMoreMenu = isInMoreMenu }
        // The import lies over the live view, which is still there below it.
        let picture = model?.importer.isOpen == true ? nil : TourSpots.frame(of: .picture, in: window)
        let scopes = settings.scopePlace.frame
        let histogram = picture == nil || scopes.isEmpty ? nil : CGRect(x: scopes.minX, y: window.frame.height - scopes.maxY, width: scopes.width, height: scopes.height)
        panels.show(self, settings, on: window, spot: spot, picture: picture, histogram: histogram, isPhotoOpen: model?.desk.current != nil || model?.library.isCulling == true, isNew: isNew)
        isNew = false
    }
}

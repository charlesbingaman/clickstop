import Cameras
import Combine
import Foundation
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

struct ScreenChoices: Codable, Equatable {
    var layout = PanelLayout.controlsRight
    var sizes = PanelSizes()
    var tools = ImageTools()
    var showsHistogram = true
    var showsGuides = true
    var overlaySets = OverlaySet.standard
    var overlayIndex = 0
    /// Whether the picture overlay is on. The name is from when it could only be the last photo.
    var showsLastPhoto = false
    var picture = PictureOverlay()
    /// How the histogram is drawn and what it measures, for the live view and for photos.
    var scopes = ScopeChoices()
    /// Over the live view it is small until someone wants all the numbers.
    var showsScopeDetails = false
    /// Info over the live view. The name is from when it was only the exposure.
    var showsExposure = false
    var histogramCorner = Corner.bottomLeft
    var isMirrored = false
    /// Whether the live view turns with the camera.
    var rotatesWithCamera = true
    /// How it was turned by hand, for when the camera has no say.
    var turn = LiveTurn.none
    /// Whether an upright picture gets the whole height of the window, with the photos on the side opposite the controls.
    var movesPhotosAside = true
    var usesAutofocus = true
    var showsFocus = true
    var markSets = MarkSet.standard
    var cull = CullChoices()
    var dials = CameraSetting.standardDials
    /// The buttons below the dials.
    var tiles = CameraSetting.standardTiles
    /// Off, only the controls that every photo needs are on screen. What is chosen above stays as it is meanwhile.
    var showsAllControls = true
    /// Whether the app was new here when it began with few controls. The switch for them then stays in the toolbar.
    var beganSimple = false
    /// Whether a photo that has just been taken is large for two seconds.
    var showsNewPhotos = true

    enum Corner: String, Codable, CaseIterable { case topLeft = "Top Left", bottomLeft = "Bottom Left", bottomRight = "Bottom Right" }

    /// Around a picture of this shape, live or taken.
    func panels(isUpright: Bool) -> PanelLayout { isUpright && movesPhotosAside ? layout.upright : layout }

    var overlaySet: OverlaySet {
        get { overlaySets[min(overlayIndex, overlaySets.count - 1)] }
        set { overlaySets[min(overlayIndex, overlaySets.count - 1)] = newValue }
    }

    /// The lines the user has placed, in the set on screen.
    var lines: [GuideLine] {
        get { overlaySet.overlays.first { $0.kind == .lines }?.lines ?? [] }
        set {
            if let index = overlaySet.overlays.firstIndex(where: { $0.kind == .lines }) {
                overlaySet.overlays[index].lines = newValue
            } else {
                var own = Overlay(.lines)
                own.lines = newValue
                overlaySet.overlays.append(own)
            }
        }
    }

    init() {}

    /// With what lies over the live view as it was before, or with nothing there.
    func with(_ before: ScreenChoices?) -> ScreenChoices {
        var new = self
        (new.showsHistogram, new.showsGuides, new.showsLastPhoto) = (before?.showsHistogram ?? false, before?.showsGuides ?? false, before?.showsLastPhoto ?? false)
        (new.isMirrored, new.tools) = (before?.isMirrored ?? false, before?.tools ?? ImageTools())
        return new
    }

    /// How overlays were saved before there were sets.
    private enum OldKeys: String, CodingKey { case guides, crop, lines }

    private mutating func readOldOverlays(from decoder: Decoder) {
        guard let saved = try? decoder.container(keyedBy: OldKeys.self) else { return }
        let guides = try? saved.decode(String.self, forKey: .guides)
        let kinds: [String: Overlay.Kind] = ["Golden": .golden, "Center": .center, "Diagonal": .diagonals]
        if let kind = guides.flatMap({ kinds[$0] }) { overlaySet.overlays = [Overlay(kind)] }
        if let lines = try? saved.decode([GuideLine].self, forKey: .lines), !lines.isEmpty {
            self.lines = lines
            for index in overlaySet.overlays.indices {
                overlaySet.overlays[index].isOn = (overlaySet.overlays[index].kind == .lines) == (guides == "Custom")
            }
        }
        let crops = ["1:1": FrameRatio(1, 1), "4:5": FrameRatio(4, 5), "16:9": FrameRatio(16, 9)]
        overlaySet.crop.ratio = (try? saved.decode(String.self, forKey: .crop)).flatMap { crops[$0] }
    }

    /// Choices saved by an older version lack the newer ones, which then keep their defaults.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        layout = read(.layout, layout)
        sizes = read(.sizes, sizes)
        sizes.update(for: layout)
        tools = read(.tools, tools)
        showsHistogram = read(.showsHistogram, showsHistogram)
        showsGuides = read(.showsGuides, showsGuides)
        let overlays = read(.overlaySets, [OverlaySet]())
        if overlays.isEmpty { readOldOverlays(from: decoder) } else { overlaySets = overlays }
        overlayIndex = min(max(read(.overlayIndex, 0), 0), overlaySets.count - 1)
        picture = read(.picture, picture)
        scopes = read(.scopes, scopes)
        showsScopeDetails = read(.showsScopeDetails, showsScopeDetails)
        showsExposure = read(.showsExposure, showsExposure)
        histogramCorner = read(.histogramCorner, histogramCorner)
        showsLastPhoto = read(.showsLastPhoto, showsLastPhoto)
        isMirrored = read(.isMirrored, isMirrored)
        rotatesWithCamera = read(.rotatesWithCamera, rotatesWithCamera)
        turn = read(.turn, turn)
        movesPhotosAside = read(.movesPhotosAside, movesPhotosAside)
        usesAutofocus = read(.usesAutofocus, usesAutofocus)
        showsFocus = read(.showsFocus, showsFocus)
        // An older version also had dials for words, which are buttons now.
        let numbers = read(.dials, dials).filter(CameraSetting.forDials.contains)
        if !numbers.isEmpty { dials = numbers }
        tiles = read(.tiles, tiles).filter(CameraSetting.forTiles.contains)
        showsAllControls = read(.showsAllControls, showsAllControls)
        beganSimple = read(.beganSimple, beganSimple)
        showsNewPhotos = read(.showsNewPhotos, showsNewPhotos)
        let sets = read(.markSets, markSets)
        if !sets.isEmpty { markSets = Array(sets.prefix(MarkSet.most)) }
        cull = read(.cull, cull)
    }
}

/// How the mouse, the trackpad and the keys behave.
struct Controls: Codable, Equatable {
    /// How far two fingers go on the trackpad for one step.
    enum Reach: String, Codable, CaseIterable {
        case short = "Short", medium = "Medium", long = "Long"

        var points: CGFloat { [.short: 12, .medium: 24, .long: 48][self]! }
    }

    static let pauses = 0.3...1.5

    /// Whether scrolling over a dial changes it.
    var scrolls = true
    /// Whether scrolling up lowers the value.
    var isReversed = false
    var reach = Reach.medium
    /// The longest time between the two keys of one shortcut, in seconds.
    var pause = 0.8

    init() {}

    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        scrolls = (try? saved.decodeIfPresent(Bool.self, forKey: .scrolls)) ?? scrolls
        isReversed = (try? saved.decodeIfPresent(Bool.self, forKey: .isReversed)) ?? isReversed
        reach = (try? saved.decodeIfPresent(Reach.self, forKey: .reach)) ?? reach
        let pause = (try? saved.decodeIfPresent(Double.self, forKey: .pause)) ?? pause
        self.pause = min(max(pause, Self.pauses.lowerBound), Self.pauses.upperBound)
    }
}

extension MarkLook.Place {
    var keyPlaces: Set<KeyPlace> { self == .shooting ? [.live, .photo] : [.culling, .card] }
}

extension MarkSet {
    var keyPlaces: Set<KeyPlace> { look.places.reduce(into: []) { $0.formUnion($1.keyPlaces) } }
}

/// How the shooting screen is arranged, kept between launches.
@MainActor
final class ScreenSettings: ObservableObject {
    private static let key = "screen"
    private let defaults = Storage.defaults

    @Published var choices: ScreenChoices {
        didSet {
            guard choices != oldValue, let data = try? JSONEncoder().encode(full.map { choices.with($0) } ?? choices) else { return }
            defaults.set(data, forKey: Self.key)
            picture.load(choices.picture)
        }
    }

    /// Whether this is the free version, in which nothing lies over the live view.
    @Published var isBasic = false {
        didSet {
            guard isBasic != oldValue else { return }
            // Undo would bring back what is switched off.
            undo?.removeAllActions(withTarget: self)
            if isBasic {
                (showsInspector, showsAssistants, isEditingLines, isPlacingPoint) = (false, false, false, false)
                full = choices
                choices = choices.with(nil)
            } else if let before = full {
                full = nil
                choices = choices.with(before)
            }
        }
    }
    /// What the screen had before that. It is kept, and comes back with Premium.
    private var full: ScreenChoices?
    /// Opens the window that sells Premium.
    var offer: () -> Void = {}

    func isLocked(_ command: KeyCommand, in place: KeyPlace) -> Bool { isBasic && command.needsPremium(isPhoto: place != .live) }

    /// Whether the overlay inspector is beside the live view.
    @Published var showsInspector = false
    /// Everything that one key can bring back.
    @Published var setups: [Setup] {
        didSet { if let data = try? JSONEncoder().encode(setups) { defaults.set(data, forKey: Self.setupsKey) } }
    }
    private static let setupsKey = "setups"
    /// Which keys do what.
    @Published private(set) var keys: KeyMap {
        didSet { if keys != oldValue, let data = try? JSONEncoder().encode(keys) { defaults.set(data, forKey: Self.keysKey) } }
    }
    private static let keysKey = "shortcuts"
    @Published var controls: Controls {
        didSet { if controls != oldValue, let data = try? JSONEncoder().encode(controls) { defaults.set(data, forKey: Self.controlsKey) } }
    }
    private static let controlsKey = "controls"
    @Published var isNamingSetup = false
    /// Whether the choice of dials and buttons is open.
    @Published var isChoosingControls = false
    /// Whether all assistants of the picture on screen are open.
    @Published var showsAssistants = false
    @Published var isEditingLines = false
    /// The marking button that is being set up on a photo.
    @Published var editedMarkSet: Int?
    @Published var selectedLine: UUID?
    /// Whether the next click on the picture places a measuring point.
    @Published var isPlacingPoint = false
    /// Where the histogram is over the live view, because scrolling there is for it.
    let scopePlace = PlaceFinder.Place()
    let night = NightMode()
    let looks = LookBook()
    let help = HelpDesk()
    let box = BoxModel()
    /// The picture that lies over the live view.
    let picture = OverlayPicture()
    /// How large the live view is drawn, for angles.
    var pictureSize = CGSize(width: 900, height: 600)

    init() {
        choices = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(ScreenChoices.self, from: $0) } ?? ScreenChoices()
        setups = defaults.data(forKey: Self.setupsKey).flatMap { try? JSONDecoder().decode([Setup].self, from: $0) } ?? []
        keys = defaults.data(forKey: Self.keysKey).flatMap { try? JSONDecoder().decode(KeyMap.self, from: $0) } ?? KeyMap()
        controls = defaults.data(forKey: Self.controlsKey).flatMap { try? JSONDecoder().decode(Controls.self, from: $0) } ?? Controls()
        picture.load(choices.picture)
        // What someone shoots decides about one of the few controls.
        usage = help.$use.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: Few controls, or all of them

    private var usage: AnyCancellable?

    /// Someone who opens the app for the first time gets the controls that every photo needs. Whoever has used it before keeps
    /// the screen they know.
    func beginSimpleIfNew() {
        guard defaults.data(forKey: Self.key) == nil, defaults.data(forKey: ShootBook.key) == nil else { return }
        (choices.showsAllControls, choices.beganSimple, choices.showsGuides) = (false, true, false)
    }

    /// The dials on screen, before those that the camera needs by itself.
    var shownDials: [CameraSetting] { choices.showsAllControls ? choices.dials : CameraSetting.simpleDials }
    /// The buttons below them.
    var shownTiles: [CameraSetting] { choices.showsAllControls ? choices.tiles : CameraSetting.simpleTiles(for: help.mainUse) }

    // MARK: Keys

    /// - Parameter undo: the manager of the window it was done in.
    func changeKeys(_ name: String, undo: UndoManager?, _ body: (inout KeyMap) -> Void) {
        let before = keys
        body(&keys)
        guard keys != before else { return }
        undo?.registerUndo(withTarget: self) { settings in
            MainActor.assumeIsolated { settings.changeKeys(name, undo: undo) { $0 = before } }
        }
        undo?.setActionName(name)
    }

    /// Gives a marking button or one of its zones a key, and takes it away from the commands that had it, as one step.
    /// - Parameter new: what the other keys do from then on.
    func changeMarkingKey(of index: Int, zone: Int?, to key: String, _ new: KeyMap, undo: UndoManager?) {
        // When this is undone, the button may be gone.
        guard choices.markSets.indices.contains(index), zone.map(choices.markSets[index].buttons.indices.contains) ?? true else { return }
        let path: WritableKeyPath<MarkSet, String> = zone.map { \MarkSet.buttons[$0].key } ?? \MarkSet.key
        let before = (key: choices.markSets[index][keyPath: path], keys: keys)
        guard before.key != key || before.keys != new else { return }
        choices.markSets[index][keyPath: path] = key
        keys = new
        undo?.registerUndo(withTarget: self) { settings in
            MainActor.assumeIsolated { settings.changeMarkingKey(of: index, zone: zone, to: before.key, before.keys, undo: undo) }
        }
        undo?.setActionName(loc("Change Key"))
    }

    /// The keys of the marking buttons, with the places where each of them works.
    /// - Parameter index: the button to leave out.
    func markingKeys(except index: Int? = nil) -> [KeyMap.MarkingKey] {
        choices.markSets.enumerated().filter { $0.offset != index }.map { KeyMap.MarkingKey(name: $0.element.name, key: $0.element.key, places: $0.element.keyPlaces) }
    }

    /// Keys that nothing else uses, on the shooting screen or while culling. The usual ones come first.
    func freeMarkingKeys(for index: Int?) -> [String] {
        let places: Set<KeyPlace> = MarkLook.Place.allCases.reduce(into: []) { $0.formUnion($1.keyPlaces) }
        let taken = Set(markingKeys(except: index).map(\.key))
        let all = ["R", "B", "[", "]", "-", "=", "\\", ";", "'"] + "ACDEFGHIJKLMNOPQSTUVWXYZ".map(String.init)
        return all.filter { !taken.contains($0) && keys.conflicts(of: Shortcut(KeyStroke($0)), for: nil, in: places).isEmpty }
    }

    // MARK: Undo

    /// The window's own, so that Command-Z works as everywhere.
    weak var undo: UndoManager?
    private var lastChange: (name: String, time: ContinuousClock.Instant)?

    /// Changes something that can be undone. One drag of a slider is one change, unless each is a step of its own.
    func change(_ name: String, isStep: Bool = false, _ body: (inout ScreenChoices) -> Void) {
        let before = choices
        body(&choices)
        guard choices != before else { return }
        defer { lastChange = (name, .now) }
        if !isStep, let lastChange, lastChange.name == name, ContinuousClock.now - lastChange.time < .seconds(1) { return }
        canUndo(to: before, name)
    }

    func canUndo(to before: ScreenChoices, _ name: String) {
        guard let undo else { return }
        undo.registerUndo(withTarget: self) { settings in
            MainActor.assumeIsolated {
                let now = settings.choices
                settings.choices = before
                settings.lastChange = nil
                settings.canUndo(to: now, name)
            }
        }
        undo.setActionName(name)
    }

    /// A binding whose changes can be undone.
    func edit<Value: Equatable>(_ path: WritableKeyPath<ScreenChoices, Value>, _ name: String) -> Binding<Value> {
        Binding(get: { self.choices[keyPath: path] }, set: { new in self.change(name) { $0[keyPath: path] = new } })
    }
}

import Cameras
import Foundation
import LiveTools
import Shoots
import SwiftUI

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
    /// The exposure in words over the live view, for a screen that is seen from across the room.
    var showsExposure = false
    var histogramCorner = Corner.bottomLeft
    var isMirrored = false
    var turn = LiveTurn.none
    var usesAutofocus = true
    var showsFocus = true
    var markSets = MarkSet.standard
    var cull = CullChoices()
    var dials = CameraSetting.standardDials
    /// The buttons below the dials.
    var tiles = CameraSetting.standardTiles

    enum Corner: String, Codable, CaseIterable { case topLeft = "Top Left", bottomLeft = "Bottom Left", bottomRight = "Bottom Right" }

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
        turn = read(.turn, turn)
        usesAutofocus = read(.usesAutofocus, usesAutofocus)
        showsFocus = read(.showsFocus, showsFocus)
        // An older version also had dials for words, which are buttons now.
        let numbers = read(.dials, dials).filter(CameraSetting.forDials.contains)
        if !numbers.isEmpty { dials = numbers }
        tiles = read(.tiles, tiles).filter(CameraSetting.forTiles.contains)
        let sets = read(.markSets, markSets)
        if !sets.isEmpty { markSets = Array(sets.prefix(MarkSet.most)) }
        cull = read(.cull, cull)
    }
}

/// How the shooting screen is arranged, kept between launches.
@MainActor
final class ScreenSettings: ObservableObject {
    private static let key = "screen"
    private let defaults = Storage.defaults

    @Published var choices: ScreenChoices {
        didSet {
            guard choices != oldValue, let data = try? JSONEncoder().encode(choices) else { return }
            defaults.set(data, forKey: Self.key)
            picture.load(choices.picture)
        }
    }

    /// Whether the overlay inspector is beside the live view.
    @Published var showsInspector = false
    /// Everything that one key can bring back.
    @Published var setups: [Setup] {
        didSet { if let data = try? JSONEncoder().encode(setups) { defaults.set(data, forKey: Self.setupsKey) } }
    }
    private static let setupsKey = "setups"
    @Published var isNamingSetup = false
    @Published var isEditingLines = false
    /// The marking button that is being set up on a photo.
    @Published var editedMarkSet: Int?
    @Published var selectedLine: UUID?
    /// Whether the next click on the picture places a measuring point.
    @Published var isPlacingPoint = false
    /// Where the histogram is over the live view, because scrolling there is for it.
    let scopePlace = PlaceFinder.Place()
    let night = NightMode()
    /// The picture that lies over the live view.
    let picture = OverlayPicture()
    /// How large the live view is drawn, for angles.
    var pictureSize = CGSize(width: 900, height: 600)

    init() {
        choices = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(ScreenChoices.self, from: $0) } ?? ScreenChoices()
        setups = defaults.data(forKey: Self.setupsKey).flatMap { try? JSONDecoder().decode([Setup].self, from: $0) } ?? []
        picture.load(choices.picture)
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

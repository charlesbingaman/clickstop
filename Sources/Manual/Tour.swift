import Shortcuts
import Words

/// What the tour can see of the app, so that it notices by itself when something was done. All of it is text, because the tour only
/// has to know whether it is another one than before.
public struct TourState: Equatable, Sendable {
    public enum Fact: String, CaseIterable, Sendable {
        case connected, shoot, set, exposure, mode, format, continuous, focus, focusBar, stackStart, series, onePhoto, cameraSettings, choosesControls, setups
        /// How many there are in this set.
        case photos
        /// The photo that is large, beside the live view or in the library, and what was given to it.
        case photoOpen, photo, marks, zones, compared
        case histogram, scope, highlights, grid, gridDesign, zoom, rotation, pictureOverlay, pictureFade, editingLines
        case onSet, watchesSet, looksForDust, followsGroup, voice, clientPanel
        case library, culling, search, importing
    }

    private var facts: [Fact: String] = [:]

    public init() {}

    public subscript(fact: Fact) -> String {
        get { facts[fact] ?? "" }
        set { facts[fact] = newValue.isEmpty ? nil : newValue }
    }

    public subscript(has fact: Fact) -> Bool {
        get { facts[fact] != nil }
        set { facts[fact] = newValue ? "yes" : nil }
    }
}

/// When a step of the tour is done.
public enum Goal: Hashable, Sendable {
    /// One of these is not as it was when the step began.
    case change([TourState.Fact])
    /// This is on, or there is one.
    case on(TourState.Fact)
    case off(TourState.Fact)
    /// So many more than when the step began.
    case more(TourState.Fact, Int)

    public func isMet(from start: TourState, now: TourState) -> Bool {
        switch self {
        case .change(let facts): facts.contains { start[$0] != now[$0] }
        case .on(let fact): now[has: fact]
        case .off(let fact): !now[has: fact]
        case .more(let fact, let count): (Int(now[fact]) ?? 0) >= (Int(start[fact]) ?? 0) + count
        }
    }
}

/// A place on screen that the tour points at.
public enum TourSpot: String, CaseIterable, Sendable {
    case picture, dials, tiles, shutter, strip, shoot, place, importing, mode, camera, cameraSettings, series, onSet, client, setups, histogram, grid, search
}

/// One thing to see or to do.
public struct TourStep: Identifiable, Hashable, Sendable {
    /// Kept in people's settings, so it must not change.
    public let id: String
    public let title: String
    public let text: Line
    /// Nil if there is only something to see.
    public let goal: Goal?
    public let spot: TourSpot?
    /// Where in the app it happens. The tour goes there first. Nil if it can be done anywhere.
    public let place: KeyPlace?
    /// What has to be there first.
    public let needs: TourState.Fact?
    /// The page that says more.
    public let article: String

    init(_ id: String, _ title: String, _ text: String, _ goal: Goal? = nil, at spot: TourSpot? = nil, in place: KeyPlace? = .live, needs: TourState.Fact? = nil, more article: String) {
        (self.id, self.title, self.text, self.goal, self.spot, self.place, self.needs, self.article) = (id, curled(loc(help: title)), Line(loc(help: text)), goal, spot, place, needs, article)
    }

    /// Whether it was done. That may take away what it needed: the far end of a stack closes the focus controls.
    /// But when the camera is gone, so are its values, and nobody changed them.
    public func isDone(from start: TourState, now: TourState) -> Bool {
        guard let goal, needs != .connected || now[has: .connected] else { return false }
        return goal.isMet(from: start, now: now)
    }

    /// Whether the panel it asked for is still open. There is more to do in it than to open it, so the tour does not go on meanwhile.
    public func isInUse(_ now: TourState) -> Bool {
        switch goal {
        case .on(.choosesControls): now[has: .choosesControls]
        case .on(.clientPanel): now[has: .clientPanel]
        default: false
        }
    }
}

/// A few steps that belong together and take a few minutes.
public struct TourChapter: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let summary: String
    public let steps: [TourStep]

    init(_ id: String, _ title: String, _ symbol: String, _ summary: String, _ steps: [String]) {
        (self.id, self.title, self.symbol, self.summary) = (id, loc(help: title), symbol, curled(loc(help: summary)))
        self.steps = steps.compactMap { Tour.step($0) }
    }

    /// Without the steps that came before.
    func without(_ seen: Set<String>) -> TourChapter { TourChapter(self, steps.filter { !seen.contains($0.id) }) }

    private init(_ other: TourChapter, _ steps: [TourStep]) {
        (id, title, symbol, summary, self.steps) = (other.id, other.title, other.symbol, other.summary, steps)
    }
}

public enum Tour {
    private static let byID = Dictionary(uniqueKeysWithValues: steps.map { ($0.id, $0) })
    public static func step(_ id: String) -> TourStep? { byID[id] }

    /// The chapters for a kind of work, the most useful first. No step comes twice.
    public static func chapters(for use: MainUse) -> [TourChapter] {
        let order = use == .importing ? [importing, choosing, handingOn, essentials, checking, camera] : [essentials, special(use), checking, choosing, camera, watching, handingOn]
        var seen: Set<String> = []
        return order.map { chapter in
            let rest = chapter.without(seen)
            seen.formUnion(rest.steps.map(\.id))
            return rest
        }
        .filter { !$0.steps.isEmpty }
    }

    /// Where a step is for this kind of work. Nil if it is only in the tour of another.
    public static func place(of step: String, for use: MainUse) -> (chapter: TourChapter, index: Int)? {
        for chapter in chapters(for: use) {
            if let index = chapter.steps.firstIndex(where: { $0.id == step }) { return (chapter, index) }
        }
        return nil
    }
}

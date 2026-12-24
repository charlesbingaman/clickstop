import Foundation

/// Follows a set from photo to photo, so that each change is reported once and not with every photo.
public struct SetWatch: Sendable {
    /// What to tell about the newest photo.
    public struct News: Equatable, Sendable {
        /// Not there in the photo before.
        public var new: [SetCheck.Finding] = []
        /// Already reported, and still so.
        public var still: [SetCheck.Finding] = []
        /// Reported before, and in order again.
        public var fixed: [SetCheck.Change] = []

        public init() {}

        /// All that is different now, the new first.
        public var all: [SetCheck.Finding] { new + still }
    }

    /// True once the camera has moved between all of the last photos. Then it is held by hand, and its place says nothing.
    public private(set) var isHandheld = false
    private var moves: [CameraMove] = []
    private var known: [SetCheck.Change: SetCheck.Finding] = [:]

    public init() {}

    public mutating func add(_ check: SetCheck) -> News {
        var news = News()
        guard check.isSameSet else { return news }
        follow(check.move)
        let findings = check.findings.filter { !($0.change == .camera && isHandheld) }
        for finding in findings {
            // A light that fails after the photos have become a little darker is news again.
            if let old = known[finding.change], finding.weight < old.weight * 2.5 { news.still.append(finding) } else { news.new.append(finding) }
        }
        let now = Set(findings.map(\.change))
        news.fixed = SetCheck.Change.allCases.filter { known[$0] != nil && !now.contains($0) && !(isHandheld && $0 == .camera) }
        for finding in findings where known[finding.change].map({ finding.weight >= $0.weight * 2.5 }) ?? true { known[finding.change] = finding }
        for change in Array(known.keys) where !now.contains(change) { known[change] = nil }
        return news
    }

    private mutating func follow(_ move: CameraMove) {
        moves = moves.suffix(3) + [move]
        // A camera on a stand is bumped once, and then stands still again.
        let steps = zip(moves, moves.dropFirst()).map { CameraMove(x: $1.x - $0.x, y: $1.y - $0.y, turn: $1.turn - $0.turn, scale: 1 + $1.scale - $0.scale).size }
        if steps.count == 3 { isHandheld = steps.allSatisfy { $0 > 0.004 } }
    }
}

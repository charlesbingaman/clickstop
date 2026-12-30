import Foundation
import Library
import Words

/// Something about a photo that can be measured and also said in words.
public enum Trait: String, Codable, CaseIterable, Sendable {
    case sharpness, eyes, gaze, smile, face, order, brightness, contrast, warmth, size, look

    /// What it says about a photo that has more of it than the others of its group, or less.
    var words: (more: String, less: String) {
        switch self {
        case .sharpness: (loc("sharper"), loc("softer"))
        case .eyes: (loc("eyes wide open"), loc("eyes less open"))
        case .gaze: (loc("facing the camera"), loc("looking away"))
        case .smile: (loc("a bigger smile"), loc("a calmer face"))
        case .face: (loc("the face is well caught"), loc("a looser expression"))
        case .order: (loc("late in the series"), loc("early in the series"))
        case .brightness: (loc("brighter"), loc("darker"))
        case .contrast: (loc("more contrast"), loc("softer light"))
        case .warmth: (loc("warmer"), loc("cooler"))
        case .size: (loc("closer"), loc("more room around the subject"))
        case .look: (loc("a more balanced picture"), loc("a less usual picture"))
        }
    }

    /// What someone picks who picks more of it.
    var habit: (more: String, less: String) {
        switch self {
        case .sharpness: (loc("the sharpest frame"), loc("softer frames"))
        case .eyes: (loc("wide open eyes"), loc("eyes that are not wide open"))
        case .gaze: (loc("faces toward the camera"), loc("faces turned away"))
        case .smile: (loc("bigger smiles"), loc("calm faces"))
        case .face: (loc("well caught faces"), loc("loose expressions"))
        case .order: (loc("the last frames of a series"), loc("the first frames of a series"))
        case .brightness: (loc("brighter frames"), loc("darker frames"))
        case .contrast: (loc("more contrast"), loc("softer light"))
        case .warmth: (loc("warmer color"), loc("cooler color"))
        case .size: (loc("a close subject"), loc("room around the subject"))
        case .look: (loc("balanced pictures"), loc("unusual pictures"))
        }
    }

    /// What most photographers want, before anything is learned.
    var usual: Double {
        switch self {
        case .sharpness: 1.2
        case .eyes: 0.9
        case .face: 0.4
        case .look: 0.3
        default: 0
        }
    }
}

/// The traits of one photo. One that could not be measured is left out.
public struct Traits: Codable, Equatable, Sendable {
    private var values: [String: Double] = [:]

    public init(_ values: [Trait: Double] = [:]) {
        for (trait, value) in values { self[trait] = value }
    }

    public subscript(trait: Trait) -> Double? {
        get { values[trait.rawValue] }
        set { values[trait.rawValue] = newValue.flatMap { $0.isFinite ? $0 : nil } }
    }
}

/// The photos of one group, and how much the photographer liked each.
public struct TasteLesson: Codable, Equatable, Sendable {
    public var photos: [Traits]
    /// -1 for a reject, 0 for no mark, more for a pick or stars.
    public var liking: [Int]

    public init(photos: [Traits], liking: [Int]) { (self.photos, self.liking) = (photos, liking) }

    /// Only a group in which one photo was liked more than another teaches anything.
    public var teaches: Bool { photos.count == liking.count && Set(liking).count > 1 }
    var favorite: Int { liking.max() ?? 0 }
}

/// What the photographer picked before, one lesson for each group. It holds no pictures, only the numbers.
public struct TasteBook: Codable, Equatable, Sendable {
    /// Under the address of the first photo of the group, so that judging a group again replaces the old lesson.
    public private(set) var lessons: [String: TasteLesson] = [:]
    /// Oldest first.
    private var order: [String] = []
    static let most = 3000

    public init() {}

    /// - Returns: whether something changed.
    @discardableResult public mutating func note(_ lesson: TasteLesson, of group: String) -> Bool {
        guard lesson.teaches else { return remove(group) }
        guard lessons[group] != lesson else { return false }
        if lessons.updateValue(lesson, forKey: group) == nil { order.append(group) }
        while order.count > Self.most { lessons[order.removeFirst()] = nil }
        return true
    }

    @discardableResult public mutating func remove(_ group: String) -> Bool {
        guard lessons.removeValue(forKey: group) != nil else { return false }
        order.removeAll { $0 == group }
        return true
    }
}

/// How much each trait counts for this photographer. Learned from pairs of photos of the same group, so that a dark
/// set or a soft lens does not count against a photo.
public struct Taste: Codable, Equatable, Sendable {
    private var weights: [Double]
    /// How much each trait usually differs inside a group.
    private var spreads: [Double]
    /// Groups it was learned from.
    public private(set) var groups: Int
    /// How often the first suggestion was a favorite, in groups that were kept out while learning. From 0 to 1.
    public private(set) var hits: Double?
    /// The same for the usual order, without learning.
    public private(set) var usualHits: Double?
    /// The same for a blind guess.
    public private(set) var guessHits: Double?

    /// Below this, a few odd groups would decide everything.
    public static let fewest = 25

    /// What most photographers want.
    public static let usual = Taste(weights: Trait.allCases.map(\.usual), spreads: Trait.allCases.map(\.usualSpread), groups: 0)

    private init(weights: [Double], spreads: [Double], groups: Int) { (self.weights, self.spreads, self.groups) = (weights, spreads, groups) }

    /// Whether learning helped. If not, the usual order is the better one.
    public var isBetter: Bool { groups >= Self.fewest && (hits ?? 0) > (usualHits ?? 0) }

    public init(learningFrom book: TasteBook) {
        // In a fixed order, so that the same picks always give the same answer.
        let lessons = book.lessons.sorted { $0.key < $1.key }.map(\.value)
        self = Self.learned(from: lessons)
        guard lessons.count >= Self.fewest else { return }
        let folds = 5
        var right = 0.0, usual = 0.0, guess = 0.0
        for fold in 0..<folds {
            let taste = Self.learned(from: lessons.enumerated().filter { $0.offset % folds != fold }.map(\.element))
            for (_, lesson) in lessons.enumerated().filter({ $0.offset % folds == fold }) {
                right += taste.hit(lesson)
                usual += Self.usual.hit(lesson)
                guess += Double(lesson.liking.count { $0 == lesson.favorite }) / Double(lesson.liking.count)
            }
        }
        let count = Double(lessons.count)
        (hits, usualHits, guessHits) = (right / count, usual / count, guess / count)
    }

    private func hit(_ lesson: TasteLesson) -> Double {
        best(of: lesson.photos).map { lesson.liking[$0] == lesson.favorite ? 1 : 0 } ?? 0
    }

    private static func learned(from lessons: [TasteLesson]) -> Taste {
        let traits = Trait.allCases, size = traits.count
        var taste = usual
        taste.groups = lessons.count
        guard !lessons.isEmpty else { return taste }
        for (index, trait) in traits.enumerated() {
            let gaps = lessons.flatMap { lesson -> [Double] in
                let values = lesson.photos.compactMap { $0[trait] }
                guard values.count > 1 else { return [] }
                let mean = values.reduce(0, +) / Double(values.count)
                return values.map { ($0 - mean) * ($0 - mean) }
            }
            // A few groups say little about how much a trait usually differs.
            let trust = 20.0
            let sum = gaps.reduce(0, +) + trust * trait.usualSpread * trait.usualSpread
            taste.spreads[index] = (sum / (Double(gaps.count) + trust)).squareRoot()
        }
        // Every group counts the same, however many photos it has.
        var pairs: [(gap: [Double], weight: Double)] = []
        for lesson in lessons {
            let rows = taste.rows(lesson.photos)
            var own: [[Double]] = []
            for a in rows.indices {
                for b in rows.indices where lesson.liking[a] > lesson.liking[b] { own.append(zip(rows[a], rows[b]).map { $0 - $1 }) }
            }
            // Long bursts have thousands of pairs that say the same.
            let step = max(1, own.count / 24)
            let kept = stride(from: 0, to: own.count, by: step).map { own[$0] }
            pairs += kept.map { ($0, 1 / Double(kept.count)) }
        }
        // Stays near the usual until the picks say otherwise.
        let start = taste.weights, pull = 1.5
        for _ in 0..<12 {
            var matrix = [Double](repeating: 0, count: size * size), right = [Double](repeating: 0, count: size)
            for i in 0..<size {
                matrix[i * size + i] = pull
                right[i] = pull * (start[i] - taste.weights[i])
            }
            for (gap, weight) in pairs {
                let chance = 1 / (1 + exp(-zip(gap, taste.weights).reduce(0) { $0 + $1.0 * $1.1 }))
                let slope = weight * (1 - chance), bend = weight * chance * (1 - chance)
                for i in 0..<size where gap[i] != 0 {
                    right[i] += slope * gap[i]
                    for j in 0..<size { matrix[i * size + j] += bend * gap[i] * gap[j] }
                }
            }
            guard let change = Equations.solve(matrix, right) else { break }
            for i in 0..<size { taste.weights[i] += min(max(change[i], -2), 2) }
            if change.allSatisfy({ abs($0) < 0.001 }) { break }
        }
        return taste
    }

    /// Each trait against the middle of the group, in usual steps. What is not known counts as the middle.
    private func rows(_ photos: [Traits]) -> [[Double]] {
        let traits = Trait.allCases
        let means = traits.map { trait -> Double in
            let values = photos.compactMap { $0[trait] }
            return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        }
        return photos.map { photo in
            traits.enumerated().map { index, trait in photo[trait].map { min(max(($0 - means[index]) / spreads[index], -3), 3) } ?? 0 }
        }
    }

    // MARK: Using it

    /// How much each photo should please, next to the others.
    public func scores(of photos: [Traits]) -> [Double] {
        rows(photos).map { zip($0, weights).reduce(0) { $0 + $1.0 * $1.1 } }
    }

    /// Nil if no photo stands out.
    public func best(of photos: [Traits]) -> Int? {
        let scores = scores(of: photos)
        guard photos.count > 1, let most = scores.max(), let least = scores.min(), most - least > 0.05 else { return nil }
        return scores.firstIndex(of: most)
    }

    /// "Sharper, eyes wide open": why a photo is suggested, the strongest reason first. Empty if nothing stands out.
    public func reasons(for photo: Int, of photos: [Traits]) -> [String] {
        guard photos.indices.contains(photo) else { return [] }
        let row = rows(photos)[photo]
        let parts = Trait.allCases.enumerated().map { (trait: $1, part: row[$0] * weights[$0], isMore: row[$0] > 0) }
            .filter { $0.part > 0.25 }.sorted { ($1.part, $0.trait.rawValue) < ($0.part, $1.trait.rawValue) }
        return parts.prefix(3).map { $0.isMore ? $0.trait.words.more : $0.trait.words.less }
    }

    /// "You pick wide open eyes, darker frames and calm faces". The strongest habits first.
    public var habits: [String] {
        guard groups >= Self.fewest else { return [] }
        let strong = zip(Trait.allCases, weights).filter { abs($0.1) > 0.35 }.sorted { abs($0.1) > abs($1.1) }
        return strong.prefix(4).map { $0.1 > 0 ? $0.0.habit.more : $0.0.habit.less }
    }
}

extension Trait {
    /// How much it differs inside a group before anything is learned.
    var usualSpread: Double {
        switch self {
        case .sharpness: 0.35
        case .eyes: 0.06
        case .gaze: 0.2
        case .smile: 0.08
        case .face: 0.1
        case .order: 0.3
        case .brightness: 0.05
        case .contrast: 0.03
        case .warmth: 0.03
        case .size: 0.08
        case .look: 0.12
        }
    }
}

extension Traits {
    /// - Parameter order: where in its group the photo was taken, from 0 for the first to 1 for the last.
    public init(_ check: PhotoCheck, order: Double?) {
        self.init()
        // Twice as sharp counts the same, whatever the lens and the light.
        self[.sharpness] = check.sharpness.map { log2(max($0, 0.5)) }
        self[.order] = order
        self[.brightness] = check.tone?.brightness
        self[.contrast] = check.tone?.contrast
        self[.warmth] = check.tone?.warmth
        self[.look] = check.look
        guard !check.faces.isEmpty else { return }
        func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        // One pair of shut eyes spoils a photo of several people.
        self[.eyes] = check.faces.compactMap(\.eyes).min()
        self[.gaze] = mean(check.faces.compactMap(\.turn).map { -abs($0) / 45 })
        self[.smile] = mean(check.faces.compactMap(\.smile))
        self[.face] = mean(check.faces.compactMap(\.quality))
        self[.size] = check.faces.first.map { log2(max($0.area.height, 0.01)) }
    }
}

extension GroupCast.Face {
    public init(_ face: PhotoCheck.Face) {
        self.init(area: face.area, hasClosedEyes: face.hasClosedEyes, sharpness: face.sharpness, turn: face.turn, quality: face.quality)
    }
}

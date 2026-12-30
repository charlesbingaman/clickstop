import Foundation
import Library
import Words

/// The people of a group shot, followed through all photos of the group.
public struct GroupCast: Equatable, Sendable {
    public struct Face: Equatable, Sendable {
        public var area: PhotoFacts.Area
        public var hasClosedEyes: Bool
        /// Nil if it cannot be judged.
        public var sharpness: Double?
        /// How far the head is turned away, in degrees. Nil if unknown.
        public var turn: Double?
        /// How well a face is caught, from 0 to 1, by the Mac's own measure. Good for comparing photos of one person.
        public var quality: Double?
        /// Numbers that are close for the same person. Empty if unknown.
        public var print: [Float]

        public init(area: PhotoFacts.Area, hasClosedEyes: Bool = false, sharpness: Double? = nil, turn: Double? = nil, quality: Double? = nil, print: [Float] = []) {
            (self.area, self.hasClosedEyes, self.sharpness, self.turn, self.quality, self.print) = (area, hasClosedEyes, sharpness, turn, quality, print)
        }
    }

    public struct Person: Equatable, Sendable {
        /// Which face it is in each photo. Nil if the person is not found there.
        public var faces: [Int?]
        public var isGood: [Bool]
        /// The photo where this person looks best.
        public var best: Int?
        /// "on the left"
        public var place: String

        public var hasGoodPhoto: Bool { isGood.contains(true) }
    }

    /// From left to right.
    public private(set) var people: [Person] = []
    public let photos: Int
    /// The photo with the most people looking good. Between equals, the one where they look best.
    public private(set) var best: Int?
    /// Whether the best photo has everyone looking good.
    public var isDone: Bool { best.map { photo in !people.isEmpty && people.allSatisfy { $0.isGood[photo] } } ?? false }

    /// - Parameter shots: the faces of each photo. Nil for a photo that was not looked at yet.
    public init(_ shots: [[Face]?]) {
        photos = shots.count
        let known = shots.map { $0 ?? [] }, spots = known.map(Self.spots)
        // The photo with the most faces names the people. Someone who is missing there joins later.
        let order = known.indices.sorted { (known[$1].count, $0) < (known[$0].count, $1) }
        var tracks: [[Int?]] = []
        for photo in order {
            var free = Set(known[photo].indices)
            let pairs = tracks.indices.flatMap { person in
                known[photo].indices.compactMap { face in Self.distance(photo, face, tracks[person], known, spots).map { (person, face, $0) } }
            }
            var taken: Set<Int> = []
            for (person, face, _) in pairs.sorted(by: { ($0.2, $0.0, $0.1) < ($1.2, $1.0, $1.1) }) where free.contains(face) && !taken.contains(person) {
                tracks[person][photo] = face
                free.remove(face)
                taken.insert(person)
            }
            for face in free.sorted() {
                var track = [Int?](repeating: nil, count: known.count)
                track[photo] = face
                tracks.append(track)
            }
        }
        // Someone in the background who passes by once is not part of the group.
        let looked = shots.count { $0 != nil }
        tracks = tracks.filter { track in track.count { $0 != nil } * 3 >= looked }
        let middles = tracks.map { track in Blocks.middle(track.enumerated().compactMap { photo, face in face.map { known[photo][$0].area.centerX } }) }
        let sorted = tracks.indices.sorted { middles[$0] < middles[$1] }
        let places = Self.places(sorted.map { middles[$0] })
        people = zip(sorted, places).map { index, place in Self.person(tracks[index], known, place) }
        guard !people.isEmpty else { return }
        let scores = known.indices.map { photo -> (Int, Double) in
            (people.count { $0.isGood[photo] }, people.reduce(0) { $0 + ($1.faces[photo].map { Self.score(known[photo][$0]) } ?? 0) })
        }
        best = known.indices.filter { shots[$0] != nil }.max { (scores[$0].0, scores[$0].1, $1) < (scores[$1].0, scores[$1].1, $0) }
    }

    /// Nil if it cannot be the same person.
    private static func distance(_ photo: Int, _ index: Int, _ track: [Int?], _ shots: [[Face]], _ spots: [[(x: Double, y: Double)]]) -> Double? {
        let face = shots[photo][index]
        return track.enumerated().compactMap { there, own -> Double? in
            guard let own else { return nil }
            let other = shots[there][own]
            let wide = (max(face.area.width, 0.001) + max(other.area.width, 0.001)) / 2, high = (max(face.area.height, 0.001) + max(other.area.height, 0.001)) / 2
            // People in a group stay about where they are from one photo to the next.
            var shift = hypot((face.area.centerX - other.area.centerX) / wide, (face.area.centerY - other.area.centerY) / high)
            // Or at least within the group, when the camera moved, zoomed or was turned upright.
            if shots[photo].count == shots[there].count {
                shift = min(shift, hypot(spots[photo][index].x - spots[there][own].x, spots[photo][index].y - spots[there][own].y))
            }
            guard shift < 3 else { return nil }
            guard !face.print.isEmpty, face.print.count == other.print.count else { return shift < 1.2 ? shift : nil }
            let gap = zip(face.print, other.print).reduce(Float(0)) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot()
            return shift * 0.5 + Double(gap)
        }.min()
    }

    /// Where each face is from the middle of all faces, counted in faces.
    private static func spots(_ faces: [Face]) -> [(x: Double, y: Double)] {
        guard !faces.isEmpty else { return [] }
        func mean(_ value: (PhotoFacts.Area) -> Double) -> Double { faces.reduce(0) { $0 + value($1.area) } / Double(faces.count) }
        let (x, y, wide, high) = (mean(\.centerX), mean(\.centerY), max(mean(\.width), 0.001), max(mean(\.height), 0.001))
        return faces.map { (($0.area.centerX - x) / wide, ($0.area.centerY - y) / high) }
    }

    private static func person(_ track: [Int?], _ shots: [[Face]], _ place: String) -> Person {
        let faces = track.enumerated().map { photo, index in index.map { shots[photo][$0] } }
        let sharpest = faces.compactMap { $0?.sharpness }.max(), finest = faces.compactMap { $0?.quality }.max()
        let isGood = faces.map { face -> Bool in
            guard let face, !face.hasClosedEyes else { return false }
            if let turn = face.turn, abs(turn) > 38 { return false }
            // Judged against the same person's other photos, as faces differ in detail.
            if let sharpest, sharpest > 6, let sharpness = face.sharpness, sharpness < sharpest * 0.5 { return false }
            if let finest, let quality = face.quality, quality < finest * 0.6 { return false }
            return true
        }
        let best = faces.indices.filter { faces[$0] != nil }.max { (isGood[$0] ? 1 : 0, score(faces[$0]!), $1) < (isGood[$1] ? 1 : 0, score(faces[$1]!), $0) }
        return Person(faces: track, isGood: isGood, best: best, place: place)
    }

    static func score(_ face: Face) -> Double {
        (face.hasClosedEyes ? 0 : 1) + (face.quality ?? 0.5) + min((face.sharpness ?? 0) / 40, 0.5) - min(abs(face.turn ?? 0) / 90, 0.5)
    }

    private static func places(_ middles: [Double]) -> [String] {
        switch middles.count {
        case 0: return []
        case 1: return [loc("in the photo")]
        case 2: return [loc("on the left"), loc("on the right")]
        case 3: return [loc("on the left"), loc("in the middle"), loc("on the right")]
        default:
            return middles.indices.map { index in
                if index == 0 { return loc("on the far left") }
                if index == middles.count - 1 { return loc("on the far right") }
                let isLeft = index < middles.count / 2, count = isLeft ? index + 1 : middles.count - index
                return loc(key: "\(["", "", "second", "third", "fourth", "fifth"].indices.contains(count) ? ["", "", "second", "third", "fourth", "fifth"][count] : "%@th") from the \(isLeft ? "left" : "right")", "\(count)")
            }
        }
    }

    // MARK: Words

    /// "The person on the left may have closed eyes or look away in every photo". A guess, and said as one. Nil if it is no group.
    /// - Parameter name: gives the name of a photo.
    public func words(name: (Int) -> String) -> String? {
        guard people.count > 1, photos > 0, let best else { return nil }
        if isDone { return loc("Everyone looks good in \(name(best))") }
        let missing = people.filter { !$0.hasGoodPhoto }
        switch missing.count {
        case 0: return loc("Everyone has a good photo, but not in the same one")
        case 1: return photos > 1 ? loc("The person \(missing[0].place) may have closed eyes or look away in every photo") : loc("The person \(missing[0].place) may have closed eyes or look away")
        case people.count: return loc("Nobody seems to have a good photo yet")
        default: return loc("\(missing.count) of \(people.count) people seem to have no good photo yet")
        }
    }
}

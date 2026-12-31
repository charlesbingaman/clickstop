import Foundation

/// Photos that were taken to become one: the same thing with different exposures, or focused at different distances.
public struct PhotoSeries: Equatable, Sendable {
    public enum Kind: String, Sendable { case bracket, stack }

    public var kind: Kind
    /// Places in the list of photos, in order.
    public var photos: Range<Int>
    /// Whether nothing else is likely. A burst looks like a focus stack from its notes, so it is not sure to be one.
    public var isSure: Bool

    /// Photos of a series follow each other this closely, in seconds, beside the exposure itself. A flash needs time for the next one.
    static let pause = 4.0

    /// The series that a photo belongs to. Nil if it stands alone.
    /// - Parameters:
    ///   - photos: in the order they were taken, or the other way round.
    ///   - kind: what the name of a folder says, if it was made for one series.
    public static func around(_ place: Int, in photos: [PhotoRecord], kind: (String) -> Kind?) -> PhotoSeries? {
        guard photos.indices.contains(place) else { return nil }
        func folder(_ i: Int) -> URL { photos[i].id.deletingLastPathComponent() }
        if let kind = kind(folder(place).lastPathComponent) {
            let run = run(around: place, count: photos.count) { folder($0) == folder($1) }
            return run.count > 1 ? PhotoSeries(kind: kind, photos: run, isSure: true) : nil
        }
        let run = run(around: place, count: photos.count) { follows(photos[$0], photos[$1]) }
        guard run.count > 1 else { return nil }
        let values = run.map { exposure(of: photos[$0]) }
        if let known = values as? [Double], let bracket = bracket(at: place - run.lowerBound, in: known, isBackward: photos[run.lowerBound].date > photos[run.upperBound - 1].date) {
            let range = run.lowerBound + bracket.lowerBound..<run.lowerBound + bracket.upperBound
            return PhotoSeries(kind: .bracket, photos: range, isSure: bracket.count > 2)
        }
        // The same exposure for all of them.
        let same = Self.run(around: place, count: photos.count) { a, b in
            run.contains(a) && run.contains(b) && isSame(exposure(of: photos[a]), exposure(of: photos[b]))
        }
        return same.count > 1 ? PhotoSeries(kind: .stack, photos: same, isSure: false) : nil
    }

    /// How dark the settings make a photo, in stops. Nil if the camera did not write them down.
    public static func exposure(of photo: PhotoRecord) -> Double? {
        guard let facts = photo.facts, let shutter = facts.shutter, shutter > 0 else { return nil }
        // An old lens says nothing about its aperture, which is then the same for all.
        let aperture = facts.aperture.flatMap { $0 > 0 ? $0 : nil } ?? 1
        return log2(aperture * aperture / shutter) - log2(Double(max(facts.iso ?? 100, 1)) / 100)
    }

    private static func isSame(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a - b) < 0.17
    }

    private static func run(around place: Int, count: Int, _ belong: (Int, Int) -> Bool) -> Range<Int> {
        var (start, end) = (place, place + 1)
        while start > 0, belong(start - 1, start) { start -= 1 }
        while end < count, belong(end - 1, end) { end += 1 }
        return start..<end
    }

    private static func follows(_ a: PhotoRecord, _ b: PhotoRecord) -> Bool {
        guard let one = a.facts, let two = b.facts, let first = one.taken, let second = two.taken else { return false }
        let exposure = max(one.shutter ?? 0, two.shutter ?? 0)
        return one.camera == two.camera && one.focalLength == two.focalLength && a.id.deletingLastPathComponent() == b.id.deletingLastPathComponent()
            && abs(second.timeIntervalSince(first)) <= pause + exposure
    }

    /// The part of a run that has each exposure once. When one comes back, the next bracket has begun.
    private static func bracket(at place: Int, in values: [Double], isBackward: Bool) -> Range<Int>? {
        let ordered = isBackward ? values.reversed() : values, place = isBackward ? values.count - 1 - place : place
        var start = 0, found: Range<Int>?
        for i in 0...ordered.count where i == ordered.count || ordered[start..<i].contains(where: { isSame($0, ordered[i]) }) {
            if (start..<i).contains(place) { found = start..<i }
            start = i
        }
        // The camera's own light meter wanders by a third of a stop in a burst. That is no bracket.
        guard let found, found.count > 1, let low = ordered[found].min(), let high = ordered[found].max(), high - low > 0.9 else { return nil }
        return isBackward ? values.count - found.upperBound..<values.count - found.lowerBound : found
    }
}

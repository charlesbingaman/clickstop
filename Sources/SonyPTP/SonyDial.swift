import Foundation

/// A setting that the older protocol lets the computer only turn, by one step or by several, with the camera saying where
/// it stands afterwards. The camera does not say how far its dial goes or what is on it, so that is learned on the way.
struct SonyDial: Sendable, Equatable {
    enum Order: Sendable {
        /// From the longest to the shortest.
        case shutterSpeed
        /// By the number itself.
        case number
        /// Only the camera's own list says it.
        case listed
    }

    let order: Order
    /// All values in the order of the dial.
    private(set) var scale: [Int64]
    /// What the camera turned past, or where it stopped.
    private(set) var missing: Set<Int64> = []

    init(_ order: Order, _ scale: [Int64]) { (self.order, self.scale) = (order, scale) }

    /// What can be chosen, as far as is known.
    var values: [Int64] { scale.filter { !missing.contains($0) } }

    /// How many steps to turn, forward with positive numbers. Zero for the same value, or for one that has no place here.
    func steps(from: Int64, to: Int64) -> Int {
        guard from != to, let start = values.firstIndex(of: from), let end = values.firstIndex(of: to) else { return 0 }
        return end - start
    }

    private func rank(_ value: Int64) -> Double? {
        switch order {
        case .shutterSpeed: value == SonyValue.bulb ? -.infinity : SonyValue.seconds(value).map { -$0 }
        case .number: Double(value)
        case .listed: nil
        }
    }

    /// A value that the camera reports exists. One that is not on the scale, such as half a stop, gets its place there.
    mutating func saw(_ value: Int64) {
        missing.remove(value)
        guard !scale.contains(value), let rank = rank(value) else { return }
        scale.insert(value, at: scale.firstIndex { self.rank($0).map { $0 > rank } ?? false } ?? scale.count)
    }

    /// A single step went from one value to the other, so nothing in between can be chosen.
    mutating func stepped(from: Int64, to: Int64) {
        guard let start = scale.firstIndex(of: from), let end = scale.firstIndex(of: to), abs(end - start) > 1 else { return }
        missing.formUnion(scale[(min(start, end) + 1)..<max(start, end)])
    }

    /// The dial does not turn any further.
    mutating func ended(at value: Int64, goingForward: Bool) {
        guard let end = scale.firstIndex(of: value) else { return }
        missing.formUnion(goingForward ? scale[(end + 1)...] : scale[..<end])
    }

    /// With another lens or shooting mode, other values can be possible.
    mutating func forget() { missing = [] }
}

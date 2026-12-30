/// The names of the photos that came over the cable last. A camera gives each name again after 9999 photos, so the older ones
/// are forgotten: a new photo must not be taken for one of last week.
public struct RecentNames: Sendable {
    private static let limit = 2000
    private var order: [String] = []
    public private(set) var names: Set<String> = []

    public init() {}

    public mutating func insert(_ name: String) {
        guard names.insert(name).inserted else { return }
        order.append(name)
        // Not one at a time, as taking the first away moves all others.
        guard order.count > 2 * Self.limit else { return }
        names.subtract(order.prefix(Self.limit))
        order.removeFirst(Self.limit)
    }
}

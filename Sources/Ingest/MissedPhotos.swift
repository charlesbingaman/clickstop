import CanonPTP
import Foundation

/// Finds the photos that were taken while the cable was out.
public enum MissedPhotos {
    /// - Parameters:
    ///   - shot: names of the photos that came over the cable before the connection was lost.
    ///   - lostAt: when that was, in the camera's way of counting time.
    /// - Returns: oldest first.
    public static func find(on card: [CardFile], shot: Set<String>, lostAt: Date, isKnown: (CardFile) -> Bool) -> [CardFile] {
        // The camera's clock can be wrong, so the last photo that arrived is the better mark.
        // The clock on its own gets some leeway.
        let last = card.filter { shot.contains($0.name) }.map(\.taken).max()
        let start = last ?? lostAt.addingTimeInterval(-120)
        return card.filter { $0.taken >= start && !shot.contains($0.name) && !isKnown($0) }
            .sorted { ($0.taken, $0.name) < ($1.taken, $1.name) }
    }
}

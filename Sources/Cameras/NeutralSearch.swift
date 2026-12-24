import Foundation

/// Finds the color temperature that makes a gray thing look gray. It works on any camera that
/// takes a temperature, because it only looks at the picture.
public enum NeutralSearch {
    /// How much redder than blue a patch is, in stops. Nil when it is too dark or too bright to tell.
    public static func warmth(red: Double, green: Double, blue: Double) -> Double? {
        guard max(red, green, blue) < 250, min(red, blue) > 8 else { return nil }
        // The picture is stored with a curve, which is undone roughly.
        return 2.2 * log2(red / blue)
    }

    /// Halves the range again and again. A higher temperature makes the picture warmer.
    /// - Parameter warmth: sets the value on the camera and measures the patch.
    public static func run(_ choices: [SettingValue], warmth: (SettingValue) async throws -> Double) async throws -> SettingValue? {
        let sorted = choices.filter { $0.amount != nil }.sorted { $0.amount! < $1.amount! }
        guard !sorted.isEmpty else { return nil }
        var low = 0, high = sorted.count - 1
        var best: (value: SettingValue, off: Double)?
        while low <= high {
            try Task.checkCancellation()
            let middle = (low + high) / 2
            let off = try await warmth(sorted[middle])
            if best == nil || abs(off) < abs(best!.off) { best = (sorted[middle], off) }
            if abs(off) < 0.02 { break }
            if off > 0 { high = middle - 1 } else { low = middle + 1 }
        }
        return best?.value
    }
}

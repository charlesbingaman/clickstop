import Foundation

/// Gives each focus stack or bracket of a series its own folder, so that a program that merges
/// them can take a whole folder. Photos are told apart by the camera's file names, because they
/// arrive a while after they were taken.
public struct SeriesFolders: Sendable {
    public let kind: String
    let size: Int
    private let first: Int
    private var stems: [String] = []
    /// How many photos there are in all, once the series has ended.
    public var limit: Int?

    /// - Parameter folder: where the numbers go on from.
    public init(kind: String, size: Int, in folder: URL) {
        self.kind = kind
        self.size = max(1, size)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        first = names.compactMap { Self.number(of: $0, kind: kind) }.max().map { $0 + 1 } ?? 1
    }

    /// Nil for a photo that is not part of the series.
    public mutating func folder(for cameraFile: String) -> String? {
        let stem = (cameraFile as NSString).deletingPathExtension
        if let index = stems.firstIndex(of: stem) { return name(of: index / size) }
        if let limit, stems.count >= limit { return nil }
        stems.append(stem)
        return name(of: (stems.count - 1) / size)
    }

    private func name(of group: Int) -> String { "\(kind) " + String(format: "%02d", first + group) }

    private static func number(of folder: String, kind: String) -> Int? {
        folder.hasPrefix(kind + " ") ? Int(folder.dropFirst(kind.count + 1)) : nil
    }

    /// Whether this folder was made for a series, and so is not a set.
    public static func isSeries(_ folder: String) -> Bool {
        kind(of: folder) != nil
    }

    /// "Stack" or "Bracket" for a folder that was made for one.
    public static func kind(of folder: String) -> String? { ["Stack", "Bracket"].first { number(of: folder, kind: $0) != nil } }
}

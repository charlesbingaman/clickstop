import Foundation

/// A develop preset in Lightroom Classic, as the plug-in lists it.
public struct LightroomPreset: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let folder: String
    public let name: String

    public init(id: String, folder: String, name: String) {
        self.id = id
        self.folder = folder
        self.name = name
    }

    /// Reads the plug-in's list: on each line an id, a folder and a name.
    static func list(_ text: String) -> [LightroomPreset] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, !parts[0].isEmpty, !parts[2].isEmpty else { return nil }
            return LightroomPreset(id: parts[0], folder: parts[1], name: parts[2])
        }
    }
}

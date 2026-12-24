import Foundation

/// The user's judgement of a photo. It never touches the photo's files.
public struct PhotoMarks: Codable, Equatable, Sendable {
    public enum Flag: String, Codable, Sendable { case pick, reject }
    public enum Color: String, Codable, CaseIterable, Sendable { case red, yellow, green, blue, purple }

    public var flag: Flag?
    public var stars = 0
    public var color: Color?

    public init(flag: Flag? = nil, stars: Int = 0, color: Color? = nil) {
        self.flag = flag
        self.stars = stars
        self.color = color
    }

    public var isEmpty: Bool { self == PhotoMarks() }
}

/// What one of the four marking buttons does. Pressing it again takes the mark away.
public enum MarkAction: String, Codable, CaseIterable, Sendable {
    case pickOrReject, pick, reject, star1, star2, star3, star4, star5, red, yellow, green, blue, purple, clear

    public var title: String {
        switch self {
        case .pickOrReject: return "Pick or reject"
        case .star1: return "1 star"
        case .star2, .star3, .star4, .star5: return "\(stars!) stars"
        case .clear: return "Clear marks"
        default: return rawValue.capitalized
        }
    }

    public var stars: Int? { rawValue.hasPrefix("star") ? Int(rawValue.dropFirst(4)) : nil }
    public var color: PhotoMarks.Color? { PhotoMarks.Color(rawValue: rawValue) }

    public func apply(to marks: PhotoMarks) -> PhotoMarks {
        var marks = marks
        if let stars { marks.stars = marks.stars == stars ? 0 : stars }
        if let color { marks.color = marks.color == color ? nil : color }
        switch self {
        case .pickOrReject: marks.flag = marks.flag == nil ? .pick : marks.flag == .pick ? .reject : nil
        case .pick: marks.flag = marks.flag == .pick ? nil : .pick
        case .reject: marks.flag = marks.flag == .reject ? nil : .reject
        case .clear: marks = PhotoMarks()
        default: break
        }
        return marks
    }

    public func isOn(_ marks: PhotoMarks) -> Bool {
        if let stars { return marks.stars == stars }
        if let color { return marks.color == color }
        switch self {
        case .pickOrReject: return marks.flag != nil
        case .pick: return marks.flag == .pick
        case .reject: return marks.flag == .reject
        default: return false
        }
    }
}

/// Four marking buttons that are shown together over a photo.
public struct MarkSet: Codable, Equatable, Sendable {
    public var name: String
    public var actions: [MarkAction]

    public init(name: String, actions: [MarkAction]) {
        self.name = name
        self.actions = actions
    }

    public static let standard = [MarkSet(name: "Rate", actions: [.pickOrReject, .star3, .star4, .star5]),
                                  MarkSet(name: "Label", actions: [.red, .yellow, .green, .blue])]
}

/// The photos of a shoot that are already on disk.
public enum ShootFiles {
    static let extensions = ["cr3", "cr2", "jpg", "jpeg", "hif"]

    /// The folder that holds both halves of a RAW and JPEG pair.
    public static func setFolder(of file: URL) -> URL {
        let folder = file.deletingLastPathComponent()
        return ["RAW", "JPEG"].contains(folder.lastPathComponent) ? folder.deletingLastPathComponent() : folder
    }

    /// One entry for each photo, newest first.
    public static func photos(in shoot: Shoot) -> [[URL]] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let all = FileManager.default.enumerator(at: shoot.folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        var groups: [URL: (files: [URL], date: Date)] = [:]
        while let file = all?.nextObject() as? URL {
            guard extensions.contains(file.pathExtension.lowercased()) else { continue }
            let id = setFolder(of: file).appendingPathComponent(file.deletingPathExtension().lastPathComponent)
            let date = (try? file.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast
            groups[id, default: ([], date)].files.append(file)
            groups[id]!.date = min(groups[id]!.date, date)
        }
        return groups.sorted { ($0.value.date, $0.key.path) > ($1.value.date, $1.key.path) }
            .map { $0.value.files.sorted { $0.path < $1.path } }
    }
}

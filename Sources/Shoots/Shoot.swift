import Foundation

/// A named shoot: decides which folder a photo goes to and what it is called.
public struct Shoot: Codable, Equatable, Identifiable, Sendable {
    public var name: String
    /// A part of the shoot, such as a look or a product. May be empty.
    public var set: String
    /// The day the shoot began, as 2026-12-24.
    public var day: String
    public var root: URL
    public var separatesRaw: Bool
    public var sendsToLightroom: Bool
    /// Written into every photo. Nil for a shoot from before there were any.
    public var notes: PhotoNotes?
    /// The look that Lightroom Classic gives each photo when it is added.
    public var preset: LightroomPreset?
    /// Nil for a shoot from before the date was written with dots, whose folder stays where it is.
    private var dateStyle: String?
    /// Only for versions of the app from when names could be put together. They cannot read a shoot without it.
    private var nameParts: [String]? = oldNameParts
    public static let oldNameParts = ["Shoot", "Set"]

    public init(name: String, set: String = "", day: String = Shoot.day(of: Date()), root: URL,
                separatesRaw: Bool = false, sendsToLightroom: Bool = false) {
        self.name = name
        self.set = set
        self.day = day
        self.root = root
        self.separatesRaw = separatesRaw
        self.sendsToLightroom = sendsToLightroom
        dateStyle = "dots"
    }

    public var id: URL { folder }
    public var title: String {
        let name = Self.folderName(name)
        return name.isEmpty ? "Untitled shoot" : name
    }
    public var setTitle: String { Self.folderName(set) }
    /// Every folder the app makes starts with the date, as in "2026.12.24 Winter still life".
    public var folderTitle: String { "\(dateStyle == nil ? day : Self.folderDate(day)) \(title)" }

    public var folder: URL {
        let place = dateStyle == nil ? root.appendingPathComponent(String(day.prefix(4)), isDirectory: true) : root
        return place.appendingPathComponent(folderTitle, isDirectory: true)
    }
    public var setFolder: URL {
        setTitle.isEmpty ? folder : folder.appendingPathComponent(setTitle, isDirectory: true)
    }

    public static func day(of date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public static func folderDate(_ day: String) -> String { day.replacingOccurrences(of: "-", with: ".") }

    // MARK: File names

    /// Files are named like the folder, with the camera's own number: "2026.12.24_Winter still life_0156".
    var filePrefix: String { Self.filePrefix(day: day, name: name) }

    static func filePrefix(day: String, name: String = "") -> String {
        [folderDate(day), folderName(name)].filter { !$0.isEmpty }.map { $0 + "_" }.joined()
    }

    /// What a photo will be called, with a number made up.
    public var exampleName: String { filePrefix + "0156" }

    /// - Parameter group: a folder of its own inside the set, for a focus stack or a bracket.
    func fileFolder(for fileExtension: String, group: String? = nil) -> URL {
        let setFolder = group.map { self.setFolder.appendingPathComponent($0, isDirectory: true) } ?? setFolder
        guard separatesRaw else { return setFolder }
        let isRaw = ["cr3", "cr2", "crw"].contains(fileExtension.lowercased())
        return setFolder.appendingPathComponent(isRaw ? "RAW" : "JPEG", isDirectory: true)
    }

    /// A name that is safe as a folder on any disk, and still reads as it was typed.
    static func folderName(_ text: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\<>\"|?*").union(.controlCharacters).union(.newlines)
        let cleaned = text.components(separatedBy: forbidden).joined(separator: "-")
        // A leading dot hides a folder on the Mac; Windows drops dots and spaces at the end.
        return fitted(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
    }

    /// A file name may take 255 bytes in all.
    private static func fitted(_ text: String) -> String {
        var text = text
        while text.utf8.count > 90 { text.removeLast() }
        return text
    }
}

/// Where one file goes.
public struct Place: Equatable, Sendable {
    public let folder: URL
    public let fileName: String
    /// Nil for a photo taken without a shoot.
    public let shoot: Shoot?

    public init(folder: URL, fileName: String, shoot: Shoot?) {
        self.folder = folder
        self.fileName = fileName
        self.shoot = shoot
    }
}

/// Names the photos after their shoot and the camera's own number. The RAW and JPEG of one photo get
/// the same name, and stay together if the set changes between them.
public struct PhotoNames: Sendable {
    /// Where photos go: a shoot, or the folder of a day.
    private struct Target {
        let shoot: Shoot?
        let folder: URL
        let prefix: String
        let group: String?

        func place(_ stem: String, _ fileExtension: String) -> Place {
            let day = group.map { folder.appendingPathComponent($0, isDirectory: true) } ?? folder
            return Place(folder: shoot?.fileFolder(for: fileExtension, group: group) ?? day,
                         fileName: fileExtension.isEmpty ? stem : "\(stem).\(fileExtension)", shoot: shoot)
        }
    }

    private struct Entry {
        let photo: String
        let target: Target
        let stem: String
        var extensions: [String]
    }

    private var recent: [Entry] = []
    /// The names in each shoot, on disk or on their way, whichever set they are in.
    private var used: [URL: Set<String>] = [:]

    public init() {}

    /// - Parameters:
    ///   - source: the camera or card. Two cameras can give the same name to different photos.
    ///   - photo: tells the photos of a source apart. Without it, its file name does.
    ///   - group: a folder of its own inside the set, for a focus stack or a bracket.
    public mutating func place(for cameraFile: String, in shoot: Shoot, source: String, photo: String? = nil, group: String? = nil) -> Place {
        place(cameraFile, source, photo, Target(shoot: shoot, folder: shoot.folder, prefix: shoot.filePrefix, group: group))
    }

    /// For a photo without a shoot.
    public mutating func place(for cameraFile: String, day: String, in folder: URL, source: String, group: String? = nil) -> Place {
        place(cameraFile, source, nil, Target(shoot: nil, folder: folder, prefix: Shoot.filePrefix(day: day), group: group))
    }

    private mutating func place(_ cameraFile: String, _ source: String, _ photo: String?, _ target: Target) -> Place {
        let file = cameraFile as NSString
        let name = file.deletingPathExtension, fileExtension = file.pathExtension
        let photo = source + "\n" + (photo ?? name)
        if let index = recent.lastIndex(where: { $0.photo == photo }),
           !recent[index].extensions.contains(fileExtension), recent[index].target.folder == target.folder {
            recent[index].extensions.append(fileExtension)
            return recent[index].target.place(recent[index].stem, fileExtension)
        }
        let stem = freeName(target.prefix + Self.number(of: name), in: target.folder)
        recent.append(Entry(photo: photo, target: target, stem: stem, extensions: [fileExtension]))
        // A camera starts again at 0001 after 9999, so old names must not count as pairs.
        if recent.count > 50 { recent.removeFirst() }
        return target.place(stem, fileExtension)
    }

    /// Looks at the disk again, because files may have been moved or deleted since.
    public mutating func reread() { used = [:] }

    /// Another photo can have the same number already. Both files of the new one then get "-2", so they stay a pair.
    private mutating func freeName(_ name: String, in folder: URL) -> String {
        var names = used[folder] ?? Self.names(in: folder)
        var free = name, copy = 2
        // The Mac takes "a" and "A" for the same file.
        while !names.insert(free.lowercased()).inserted {
            free = "\(name)-\(copy)"
            copy += 1
        }
        used[folder] = names
        return free
    }

    private static func names(in folder: URL) -> Set<String> {
        var names: Set<String> = []
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        while let file = files?.nextObject() as? URL { names.insert(file.deletingPathExtension().lastPathComponent.lowercased()) }
        return names
    }

    /// The number the camera gave: "0156" for "IMG_0156". A name without one is used whole.
    static func number(of name: String) -> String {
        let digits = String(name.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        // Cameras use four letters or digits of their own, which can be set, and then four digits.
        if name.count == 8, digits.count >= 4 { return String(digits.suffix(4)) }
        if digits.count >= 3 { return String(repeating: "0", count: max(0, 4 - digits.count)) + digits }
        let word = Shoot.folderName(name)
        return word.isEmpty ? "0000" : word
    }
}

import Foundation

/// A named shoot: decides which folder a photo goes to and what it is called.
public struct Shoot: Codable, Equatable, Identifiable, Sendable {
    /// What a file name can be made of, in the order it appears. The number is always there.
    public enum NamePart: String, Codable, CaseIterable, Sendable {
        case date = "Date", shoot = "Shoot", set = "Set", camera = "Camera"
    }

    public var name: String
    /// A part of the shoot, such as a look or a product. May be empty.
    public var set: String
    /// The day the shoot began, as 2026-12-24.
    public var day: String
    public var root: URL
    public var nameParts: [NamePart]
    public var separatesRaw: Bool
    public var sendsToLightroom: Bool
    /// Written into every photo. Nil for a shoot from before there were any.
    public var notes: PhotoNotes?
    /// The look that Lightroom Classic gives each photo when it is added.
    public var preset: LightroomPreset?
    /// Nil for a shoot from before the date was written with dots, whose folder stays where it is.
    private var dateStyle: String?

    public init(name: String, set: String = "", day: String = Shoot.day(of: Date()), root: URL,
                nameParts: [NamePart] = [.shoot, .set], separatesRaw: Bool = false, sendsToLightroom: Bool = false) {
        self.name = name
        self.set = set
        self.day = day
        self.root = root
        self.nameParts = nameParts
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

    /// Everything before the number.
    func prefix(camera: String) -> String {
        NamePart.allCases.filter(nameParts.contains).map { part in
            switch part {
            case .date: return day.replacingOccurrences(of: "-", with: "")
            case .shoot: return Self.fileWord(title)
            case .set: return Self.fileWord(set)
            case .camera: return Self.shortCamera(camera)
            }
        }
        .filter { !$0.isEmpty }.map { $0 + "_" }.joined()
    }

    /// - Parameter group: a folder of its own inside the set, for a focus stack or a bracket.
    func fileFolder(for fileExtension: String, group: String? = nil) -> URL {
        let setFolder = group.map { self.setFolder.appendingPathComponent($0, isDirectory: true) } ?? setFolder
        guard separatesRaw else { return setFolder }
        let isRaw = ["cr3", "cr2", "crw"].contains(fileExtension.lowercased())
        return setFolder.appendingPathComponent(isRaw ? "RAW" : "JPEG", isDirectory: true)
    }

    /// "Canon EOS R5 C" becomes "R5C".
    static func shortCamera(_ name: String) -> String {
        let words = name.split(separator: " ").filter { !["canon", "eos"].contains($0.lowercased()) }
        return fileWord(words.joined())
    }

    /// A name that is safe as a folder on any disk, and still reads as it was typed.
    static func folderName(_ text: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\<>\"|?*").union(.controlCharacters).union(.newlines)
        let cleaned = text.components(separatedBy: forbidden).joined(separator: "-")
        // A leading dot hides a folder on the Mac; Windows drops dots and spaces at the end.
        return fitted(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
    }

    /// Letters and digits joined by hyphens, so that underscores only separate the parts.
    static func fileWord(_ text: String) -> String {
        fitted(text.precomposedStringWithCanonicalMapping.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: "-"))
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

/// Counts the photos of a shoot. The RAW and JPEG of one photo get the same number,
/// and stay together if the set changes between them.
public struct PhotoNumbers: Sendable {
    private struct Entry {
        let cameraName: String
        let shoot: Shoot
        let stem: String
        let group: String?
        var extensions: [String]
    }

    private var recent: [Entry] = []
    /// The highest number given out, by folder and name.
    private var last: [String: Int] = [:]

    public init() {}

    public mutating func place(for cameraFile: String, in shoot: Shoot, camera: String, group: String? = nil) -> Place {
        let file = cameraFile as NSString
        let cameraName = file.deletingPathExtension, fileExtension = file.pathExtension
        if let index = recent.lastIndex(where: { $0.cameraName == cameraName }),
           !recent[index].extensions.contains(fileExtension), recent[index].shoot.folder == shoot.folder {
            recent[index].extensions.append(fileExtension)
            return Self.place(recent[index].stem, fileExtension, recent[index].shoot, recent[index].group)
        }
        let number = nextNumber(in: shoot, camera: camera)
        let prefix = shoot.prefix(camera: camera)
        last[Self.key(shoot, prefix)] = number
        let stem = prefix + String(format: "%04d", number)
        recent.append(Entry(cameraName: cameraName, shoot: shoot, stem: stem, group: group, extensions: [fileExtension]))
        // A camera starts again at 0001 after 9999, so old names must not count as pairs.
        if recent.count > 50 { recent.removeFirst() }
        return Self.place(stem, fileExtension, shoot, group)
    }

    /// Continues after the files already in the shoot, whichever set they are in.
    public func nextNumber(in shoot: Shoot, camera: String) -> Int {
        let prefix = shoot.prefix(camera: camera)
        if let last = last[Self.key(shoot, prefix)] { return last + 1 }
        let files = FileManager.default.enumerator(at: shoot.folder, includingPropertiesForKeys: nil)
        var highest = 0
        while let file = files?.nextObject() as? URL {
            let stem = file.deletingPathExtension().lastPathComponent
            guard !file.pathExtension.isEmpty, stem.hasPrefix(prefix) else { continue }
            let digits = stem.dropFirst(prefix.count).prefix { $0.isASCII && $0.isNumber }
            let rest = stem.dropFirst(prefix.count + digits.count)
            if let number = Int(digits), rest.isEmpty || rest.hasPrefix("-") { highest = max(highest, number) }
        }
        return highest + 1
    }

    public func nextName(in shoot: Shoot, camera: String) -> String {
        shoot.prefix(camera: camera) + String(format: "%04d", nextNumber(in: shoot, camera: camera))
    }

    private static func place(_ stem: String, _ fileExtension: String, _ shoot: Shoot, _ group: String?) -> Place {
        Place(folder: shoot.fileFolder(for: fileExtension, group: group),
              fileName: fileExtension.isEmpty ? stem : "\(stem).\(fileExtension)", shoot: shoot)
    }

    private static func key(_ shoot: Shoot, _ prefix: String) -> String { shoot.folder.path + "\n" + prefix }
}

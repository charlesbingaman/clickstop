import Foundation
import Words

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
    /// The name of the folder after its date, if it is not simply the name of the shoot.
    private var ownFolderName: String?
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
        return name.isEmpty ? loc("Untitled shoot") : name
    }
    public var setTitle: String { Self.folderName(set) }
    /// Every folder the app makes starts with the date, as in "2026.12.24 Winter still life".
    public var folderTitle: String { "\(dateStyle == nil ? day : Self.folderDate(day)) \(ownFolderName ?? title)" }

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

    /// Names the folder of a new shoot. Whatever the pattern, the date comes first.
    /// - Parameter began: by the camera's clock, read as if it were UTC.
    public mutating func nameFolder(by naming: Naming, began: Date, camera: String?) {
        ownFolderName = nil
        guard naming.folder != Naming.standard.folder else { return }
        let details = NameDetails(taken: began, camera: camera), parts = day.split(separator: "-").map(String.init)
        let filled = naming.folder.filled { token in
            switch token {
            case .shoot: name
            case .year: parts.first ?? ""
            case .month: parts.dropFirst().first ?? ""
            case .day: parts.last ?? ""
            default: details.text(token)
            }
        }
        ownFolderName = filled.isEmpty ? nil : filled
    }

    /// - Parameter group: a folder of its own inside the set, for a focus stack or a bracket.
    func fileFolder(for fileExtension: String, group: String? = nil) -> URL {
        let setFolder = group.map { self.setFolder.appendingPathComponent($0, isDirectory: true) } ?? setFolder
        guard separatesRaw else { return setFolder }
        let isRaw = ShootFiles.raw.contains(fileExtension.lowercased())
        return setFolder.appendingPathComponent(isRaw ? "RAW" : "JPEG", isDirectory: true)
    }

    /// A name that is safe on any disk, and still reads as it was typed.
    static func folderName(_ text: String, longest: Int = 90) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\<>\"|?*").union(.controlCharacters).union(.newlines)
        var cleaned = text.components(separatedBy: forbidden).joined(separator: "-")
        // A file name may take 255 bytes in all.
        while cleaned.utf8.count > longest { cleaned.removeLast() }
        // A leading dot hides a folder on the Mac; Windows drops dots and spaces at the end.
        return cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
    }
}

/// Where one file goes.
public struct Place: Equatable, Sendable {
    public let folder: URL
    /// Only for the time being if `slot` is set.
    public let fileName: String
    /// Nil for a photo taken without a shoot.
    public let shoot: Shoot?
    /// Set if the name says something that only the photo itself can tell. See `PhotoNames.name(of:_:)`.
    public let slot: Int?

    public init(folder: URL, fileName: String, shoot: Shoot?, slot: Int? = nil) {
        self.folder = folder
        self.fileName = fileName
        self.shoot = shoot
        self.slot = slot
    }
}

/// Names the photos, by default after their shoot and the camera's own number. The RAW and JPEG of one
/// photo get the same name, and stay together if the set changes between them.
public struct PhotoNames: Sendable {
    /// Where photos go: a shoot, or the folder of a day.
    private struct Target {
        let shoot: Shoot?
        let day: String
        let folder: URL
        let group: String?

        func place(_ stem: String, _ fileExtension: String, slot: Int? = nil) -> Place {
            let day = group.map { folder.appendingPathComponent($0, isDirectory: true) } ?? folder
            return Place(folder: shoot?.fileFolder(for: fileExtension, group: group) ?? day,
                         fileName: fileExtension.isEmpty ? stem : "\(stem).\(fileExtension)", shoot: shoot, slot: slot)
        }
    }

    private struct Entry {
        let photo: String
        let target: Target
        let slot: Int
        var extensions: [String]
    }

    /// The name of one photo.
    private struct Draft {
        let target: Target
        let naming: Naming
        let cameraName: String
        let counter: Int?
        /// Set once the name is settled.
        var stem: String?
    }

    public var naming: Naming
    /// The next number of the counter, and of the counter of each shoot, by the path of its folder.
    public private(set) var next: Int?
    public private(set) var nextInShoot: [String: Int]

    private var recent: [Entry] = []
    private var drafts: [Draft] = []
    /// The names in each shoot, on disk or on their way, whichever set they are in.
    private var used: [URL: Set<String>] = [:]
    /// The last "-2" that was given out, so that many photos with one name do not take ever longer.
    private var copies: [String: Int] = [:]
    /// The last number from each camera.
    private var last: [String: String] = [:]

    public init(naming: Naming = .standard, next: Int? = nil, nextInShoot: [String: Int] = [:]) {
        (self.naming, self.next, self.nextInShoot) = (naming, next, nextInShoot)
    }

    /// - Parameters:
    ///   - source: the camera or card. Two cameras can give the same name to different photos.
    ///   - photo: tells the photos of a source apart. Without it, its file name does.
    ///   - group: a folder of its own inside the set, for a focus stack or a bracket.
    public mutating func place(for cameraFile: String, in shoot: Shoot, source: String, photo: String? = nil, group: String? = nil) -> Place {
        place(cameraFile, source, photo, Target(shoot: shoot, day: shoot.day, folder: shoot.folder, group: group))
    }

    /// For a photo without a shoot.
    public mutating func place(for cameraFile: String, day: String, in folder: URL, source: String, group: String? = nil) -> Place {
        place(cameraFile, source, nil, Target(shoot: nil, day: day, folder: folder, group: group))
    }

    private mutating func place(_ cameraFile: String, _ source: String, _ photo: String?, _ target: Target) -> Place {
        let file = cameraFile as NSString
        let name = file.deletingPathExtension, fileExtension = file.pathExtension
        let photo = source + "\n" + (photo ?? name)
        if let index = recent.lastIndex(where: { $0.photo == photo }),
           !recent[index].extensions.contains(fileExtension), recent[index].target.folder == target.folder {
            recent[index].extensions.append(fileExtension)
            return place(recent[index].slot, fileExtension)
        }
        last[source] = Self.number(of: name)
        let slot = drafts.count
        // Counted now, so that the numbers follow the order the photos were taken in, not the one they arrive in.
        drafts.append(Draft(target: target, naming: naming, cameraName: name, counter: naming.file.contains(.counter) ? count(target.folder) : nil))
        if !naming.file.tokens.contains(where: \.isInPhoto) { settle(slot, NameDetails()) }
        recent.append(Entry(photo: photo, target: target, slot: slot, extensions: [fileExtension]))
        // A camera starts again at 0001 after 9999, so old names must not count as pairs.
        if recent.count > 50 { recent.removeFirst() }
        return place(slot, fileExtension)
    }

    private func place(_ slot: Int, _ fileExtension: String) -> Place {
        let draft = drafts[slot]
        return draft.stem.map { draft.target.place($0, fileExtension) } ?? draft.target.place(draft.cameraName, fileExtension, slot: slot)
    }

    /// The file name for a photo that has arrived. The first file of a photo settles it for the other.
    public mutating func name(of place: Place, _ details: NameDetails) -> String {
        guard let slot = place.slot, drafts.indices.contains(slot) else { return place.fileName }
        settle(slot, details)
        let fileExtension = (place.fileName as NSString).pathExtension
        return self.place(slot, fileExtension).fileName
    }

    private mutating func settle(_ slot: Int, _ details: NameDetails) {
        let draft = drafts[slot]
        guard draft.stem == nil else { return }
        let stem = Self.stem(draft.naming, draft.target, Self.number(of: draft.cameraName), draft.cameraName, draft.counter, details)
        drafts[slot].stem = freeName(stem, in: draft.target.folder)
    }

    private static func stem(_ naming: Naming, _ target: Target, _ number: String, _ cameraName: String, _ counter: Int?, _ details: NameDetails) -> String {
        let day = target.day.split(separator: "-").map(String.init)
        let stem = naming.file.filled { token in
            switch token {
            case .date: Shoot.folderDate(target.day)
            case .year: day.first ?? ""
            case .month: day.dropFirst().first ?? ""
            case .day: day.last ?? ""
            case .shoot: target.shoot?.name ?? ""
            case .set: target.shoot?.setTitle ?? ""
            case .number: number
            case .file: cameraName
            case .counter: counter.map(naming.counterText) ?? ""
            default: details.text(token)
            }
        }
        return stem.isEmpty ? number : stem
    }

    // MARK: Counter

    private mutating func count(_ folder: URL) -> Int {
        let count = upcoming(in: folder)
        if naming.restartsInEachShoot { nextInShoot[folder.path] = count + 1 } else { next = count + 1 }
        return count
    }

    /// The number the counter gives next.
    public func upcoming(in folder: URL) -> Int { (naming.restartsInEachShoot ? nextInShoot[folder.path] : next) ?? naming.counterStart }

    /// Begins at the start again.
    public mutating func restartCounter() { (next, nextInShoot) = (nil, [:]) }

    // MARK: What comes next

    /// What the next photo will be called, as far as it can be known.
    /// - Parameters:
    ///   - newest: the last photo on the card, if none has come from the camera yet.
    ///   - details: how the camera is set now.
    public func preview(in shoot: Shoot?, day: String, folder: URL, source: String, newest: String?, details: NameDetails) -> String {
        let number = (last[source] ?? newest.map { Self.number(of: ($0 as NSString).deletingPathExtension) }).flatMap(Int.init)
            // After 9999 a camera begins again.
            .map { String(format: "%04d", $0 >= 9999 ? 1 : $0 + 1) } ?? "XXXX"
        let letters = newest.map { String(($0 as NSString).deletingPathExtension.prefix(4)) } ?? "IMG_"
        let target = Target(shoot: shoot, day: shoot?.day ?? day, folder: shoot?.folder ?? folder, group: nil)
        let stem = Self.stem(naming, target, number, letters + number, upcoming(in: target.folder), details)
        var free = stem, copy = 2
        while copy < 100, used[target.folder]?.contains(free.lowercased()) == true { (free, copy) = ("\(stem)-\(copy)", copy + 1) }
        return free
    }

    // MARK: Names that are taken

    /// Looks at the disk again, because files may have been moved or deleted since.
    public mutating func reread() { (used, copies) = ([:], [:]) }

    /// Another photo can have the same name already. Both files of the new one then get "-2", so they stay a pair.
    private mutating func freeName(_ name: String, in folder: URL) -> String {
        // Taken out while it changes. Otherwise every photo would copy the names of all others.
        var names = used.removeValue(forKey: folder) ?? Self.names(in: folder)
        let key = "\(folder.path)/\(name.lowercased())"
        var free = name, copy = copies[key] ?? 1
        // The Mac takes "a" and "A" for the same file.
        while !names.insert(free.lowercased()).inserted {
            copy += 1
            free = "\(name)-\(copy)"
        }
        used[folder] = names
        copies[key] = copy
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

import Foundation
import Shoots
import Words

/// A shoot as it is found on disk, or any other folder of photos. This only ever reads folders.
public struct ShootFolder: Identifiable, Hashable, Codable, Sendable {
    public let folder: URL
    /// Without the date. Empty for a day without a shoot.
    public let name: String
    /// As 2026-12-24. Nil for a folder that does not start with a date.
    public let day: String?

    public var id: URL { folder }
    public var title: String { name.isEmpty ? loc("Without a Shoot") : name }
    public var year: String { day.map { String($0.prefix(4)) } ?? loc("Other Folders") }

    public init(folder: URL) {
        self.folder = folder
        let title = folder.lastPathComponent
        if let day = Self.day(startOf: title) {
            self.day = day
            name = title.dropFirst(10).trimmingCharacters(in: .whitespaces)
        } else {
            day = nil
            name = title
        }
    }

    /// Reads "2026.12.24 Name" and the older "2026-12-24 Name".
    static func day(startOf title: String) -> String? {
        let start = Array(title.prefix(11))
        guard start.count >= 10, start.count == 10 || start[10] == " " else { return nil }
        let parts = String(start.prefix(10)).split(separator: start[4], omittingEmptySubsequences: false)
        guard ".-".contains(start[4]), parts.count == 3, parts.map(\.count) == [4, 2, 2],
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let month = Int(parts[1]), let day = Int(parts[2]), (1...12).contains(month), (1...31).contains(day) else { return nil }
        return parts.joined(separator: "-")
    }

    /// The shoots in a photo folder, newest first. Folders for a year, from the app's first weeks, are looked into.
    public static func list(in root: URL) -> [ShootFolder] {
        subfolders(of: root).flatMap { isYear($0) ? subfolders(of: $0) : [$0] }.map(ShootFolder.init).sorted(by: isBefore)
    }

    /// What a folder that someone picked holds. Shoots with a date in their names stand by themselves. Everything else,
    /// whatever it is called and however deep it is, belongs to the folder as it was picked.
    public static func picked(_ folder: URL) -> [ShootFolder] {
        let folder = written(folder), whole = ShootFolder(folder: folder)
        guard whole.day == nil else { return [whole] }
        let shoots = list(in: folder).filter { $0.day != nil }
        return shoots.isEmpty || whole.hasPhotos(outside: shoots) ? shoots + [whole] : shoots
    }

    /// The address as the Mac writes it for everything inside. A folder that is reached through a link has another one too.
    public static func written(_ folder: URL) -> URL {
        URL(fileURLWithPath: (try? folder.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? folder.path, isDirectory: true)
    }

    private static func isYear(_ folder: URL) -> Bool {
        let title = folder.lastPathComponent
        return title.count == 4 && title.allSatisfy { $0.isASCII && $0.isNumber }
    }

    static func isBefore(_ a: ShootFolder, _ b: ShootFolder) -> Bool {
        if a.day != b.day { return (a.day ?? "") > (b.day ?? "") }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    private static func subfolders(of folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                                                  options: .skipsHiddenFiles)) ?? []
        return items.filter {
            guard (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return false }
            #if os(macOS)
            // A package, such as the library of Apple's Photos, looks like a file to everyone else.
            return (try? $0.resourceValues(forKeys: [.isPackageKey]))?.isPackage != true
            #else
            return true
            #endif
        }
    }

    /// Those of the shoots that are somewhere inside this folder. Their photos are theirs alone.
    public func inside(_ shoots: [ShootFolder]) -> [ShootFolder] {
        let start = folder.path + "/"
        return shoots.filter { $0.folder.path.hasPrefix(start) }
    }

    /// Whether there is any photo, apart from those in the given shoots.
    public func hasPhotos(outside shoots: [ShootFolder] = []) -> Bool {
        var found = false
        look(outside: shoots, [.isRegularFileKey]) { _, values in
            found = values.isRegularFile == true
            return !found
        }
        return found
    }

    /// Goes through the photo files until told to stop.
    private func look(outside shoots: [ShootFolder], _ keys: Set<URLResourceKey>, _ body: (URL, URLResourceValues) -> Bool) {
        let closed = Set(shoots.map { $0.folder.resolvingSymlinksInPath().path })
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys) + [.isDirectoryKey],
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let file = all?.nextObject() as? URL {
            if !closed.isEmpty, (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, closed.contains(file.resolvingSymlinksInPath().path) {
                all?.skipDescendants()
                continue
            }
            guard PhotoKinds.isPhoto(file), !ShootFiles.isPreview(file), let values = try? file.resourceValues(forKeys: keys) else { continue }
            guard body(file, values) else { return }
        }
    }

    /// The part of the shoot a photo belongs to: the folders between the shoot and the photo.
    public func set(of photo: URL) -> String {
        let (outer, inner) = (folder.standardizedFileURL.pathComponents, photo.deletingLastPathComponent().standardizedFileURL.pathComponents)
        guard inner.count > outer.count, inner.starts(with: outer) else { return "" }
        return inner.dropFirst(outer.count).joined(separator: "/")
    }

    /// Every photo in the shoot, in the order they were written. Reads no photo yet.
    /// A photo that was saved a second time as "IMG_0001-2" is listed once. Its files all stay where they are.
    /// - Parameter shoots: shoots inside this folder, whose photos are left out.
    public func photos(outside shoots: [ShootFolder] = []) -> [PhotoRecord] {
        var groups: [URL: PhotoRecord] = [:]
        look(outside: shoots, [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]) { file, values in
            guard values.isRegularFile == true else { return true }
            let id = ShootFiles.setFolder(of: file).appendingPathComponent(file.deletingPathExtension().lastPathComponent)
            let date = values.contentModificationDate ?? .distantPast, size = values.fileSize ?? 0
            if var known = groups[id] {
                known.files = (known.files + [file]).sorted { $0.path < $1.path }
                known.size += size
                known.modified = min(known.modified, date)
                groups[id] = known
            } else {
                groups[id] = PhotoRecord(id: id, files: [file], size: size, modified: date)
            }
            return true
        }
        return groups.values.filter { !Self.isRepeat($0, of: groups) }.sorted { ($0.modified, $0.id.path) < ($1.modified, $1.id.path) }
    }

    /// Whether every file of a photo is also there under the name without "-2", byte for byte.
    private static func isRepeat(_ photo: PhotoRecord, of all: [URL: PhotoRecord]) -> Bool {
        guard let dash = photo.name.lastIndex(of: "-"), let number = Int(photo.name[photo.name.index(after: dash)...]), number > 1,
              let first = all[photo.id.deletingLastPathComponent().appendingPathComponent(String(photo.name[..<dash]))] else { return false }
        return photo.files.allSatisfy { file in
            first.files.contains { $0.pathExtension == file.pathExtension && isSame($0, file) }
        }
    }

    /// Files of different photos are almost never of the same size, so hardly any are read. The start of a photo
    /// has its time and its small picture, so with the end it tells enough, and a large file is not read whole.
    private static func isSame(_ a: URL, _ b: URL) -> Bool {
        func size(_ file: URL) -> Int? { (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
        guard let bytes = size(a), bytes == size(b) else { return false }
        func ends(_ file: URL) -> [Data]? {
            guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? handle.close() }
            let part = 65_536
            guard let start = try? handle.read(upToCount: part), (try? handle.seek(toOffset: UInt64(max(bytes - part, 0)))) != nil,
                  let end = try? handle.read(upToCount: part) else { return nil }
            return [start, end]
        }
        guard let first = ends(a) else { return false }
        return first == ends(b)
    }
}

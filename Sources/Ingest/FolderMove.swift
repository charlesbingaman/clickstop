import Cameras
import Foundation
import Words

/// Brings a whole folder to another place. On the same drive only its address changes. To another drive every file is
/// copied, read back and compared, and the original stays until all copies are found to be good.
public struct FolderMove: Sendable {
    public enum Problem: Error, LocalizedError, Equatable {
        case taken, changed, damaged(String), disconnected(String)

        public var errorDescription: String? {
            switch self {
            case .taken: loc("There is a folder with this name already.")
            case .disconnected(let drive): loc("Connect the drive \u{201C}\(drive)\u{201D} and try again.")
            case .changed: loc("Something in the folder changed while it was copied.")
            case .damaged(let name): loc("The copy of \u{201C}\(name)\u{201D} differs from the original. The drive may be faulty.")
            }
        }
    }

    public let old: URL
    public let new: URL

    public init(from old: URL, to new: URL) { (self.old, self.new) = (old, new) }

    /// Whether both places are on one drive, so that nothing has to be copied.
    public var staysOnDrive: Bool {
        func drive(_ place: URL) -> (any NSObjectProtocol)? { (try? place.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier }
        var home = new.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: home.path), home.pathComponents.count > 1 { home.deleteLastPathComponent() }
        guard let from = drive(old), let to = drive(home) else { return false }
        return from.isEqual(to)
    }

    /// Whether it can begin: both drives are there, and the name is free.
    public func check() throws {
        for place in [old, new] where place.pathComponents.starts(with: ["/", "Volumes"]) && place.pathComponents.count > 2 {
            let drive = place.pathComponents[2]
            guard FileManager.default.fileExists(atPath: "/Volumes/" + drive) else { throw Problem.disconnected(drive) }
        }
        guard !Self.isTaken(new) else { throw Problem.taken }
    }

    /// Anything of this name counts, also a link that leads nowhere.
    public static func isTaken(_ place: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: place.path)) != nil }

    /// Gives a folder its new place on the same drive, in one step.
    /// - Parameter folder: the original, or a copy that was made by `copy`.
    public func place(_ folder: URL) throws {
        guard !Self.isTaken(new) else { throw Problem.taken }
        try FileManager.default.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        // This fails if something took the name in the meantime.
        try FileManager.default.moveItem(at: folder, to: new)
    }

    /// Copies everything to a hidden folder beside the new place and compares each copy with its original.
    /// If anything is wrong, or the task is cancelled, the copies are taken away and the original is as it was.
    /// - Parameter progress: told how much is done, from 0 to 1.
    public func copy(_ progress: @Sendable (Double) -> Void) throws -> URL {
        let files = FileManager.default, home = new.deletingLastPathComponent()
        guard !Self.isTaken(new) else { throw Problem.taken }
        let items = try contents(), all = items.reduce(0) { $0 + $1.size }
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        if let free = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity, free < all + all / 100 {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        let partial = home.appendingPathComponent(".\(UUID().uuidString).partial", isDirectory: true)
        try files.createDirectory(at: partial, withIntermediateDirectories: false)
        do {
            var done = 0
            for item in items {
                try Task.checkCancellation()
                let original = old.appendingPathComponent(item.path), copy = partial.appendingPathComponent(item.path)
                switch item.kind {
                case .folder: try files.createDirectory(at: copy, withIntermediateDirectories: false)
                case .link: try files.copyItem(at: original, to: copy)
                case .file:
                    try files.copyItem(at: original, to: copy)
                    Self.copyDates(from: original, to: copy)
                    if let handle = try? FileHandle(forReadingFrom: copy) {
                        try? handle.synchronize()
                        try? handle.close()
                    }
                    guard try Checksum.of(copy) == Checksum.of(original) else { throw Problem.damaged(original.lastPathComponent) }
                }
                done += item.size
                progress(all > 0 ? Double(done) / Double(all) : 1)
            }
            // A photo may have joined in the meantime, or an app may still have been writing.
            guard try contents() == items else { throw Problem.changed }
            // Last, because each new file inside gives a folder a new date.
            for item in items.reversed() where item.kind == .folder { Self.copyDates(from: old.appendingPathComponent(item.path), to: partial.appendingPathComponent(item.path)) }
            Self.copyDates(from: old, to: partial)
            return partial
        } catch {
            PhotoStore.discard(partial)
            throw error
        }
    }

    /// Puts the original into the Trash once its copy has taken its place. Nothing is ever deleted for good.
    /// - Returns: false if the original is still there, as on a drive without a Trash or if it is locked.
    public func trashOriginal() -> Bool {
        #if os(macOS)
        (try? FileManager.default.trashItem(at: old, resultingItemURL: nil)) != nil
        #else
        false
        #endif
    }

    private struct Item: Equatable {
        enum Kind { case file, folder, link }
        let path: String
        let kind: Kind
        let size: Int
        let modified: Date?
    }

    /// Everything in the folder, also hidden files, each folder before what is in it.
    private func contents() throws -> [Item] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        var fault: Error?
        let all = FileManager.default.enumerator(at: old, includingPropertiesForKeys: Array(keys)) {
            fault = $1
            return false
        }
        var items: [Item] = []
        while let file = all?.nextObject() as? URL {
            // The Finder's own notes on how a folder is shown. They change whenever someone looks.
            if file.lastPathComponent == ".DS_Store" { continue }
            let values = try file.resourceValues(forKeys: keys)
            let kind: Item.Kind = values.isSymbolicLink == true ? .link : values.isDirectory == true ? .folder : .file
            // By how deep it is, because the folder and what is inside can be written in two ways, as with /tmp.
            let path = file.pathComponents.suffix(all?.level ?? 1).joined(separator: "/")
            items.append(Item(path: path, kind: kind, size: kind == .file ? values.fileSize ?? 0 : 0, modified: kind == .folder ? nil : values.contentModificationDate))
        }
        // What cannot be read cannot be copied either.
        if let fault { throw fault }
        guard all != nil else { throw CocoaError(.fileReadNoSuchFile) }
        return items.sorted { $0.path < $1.path }
    }

    private static func copyDates(from original: URL, to copy: URL) {
        let files = FileManager.default
        guard let dates = try? files.attributesOfItem(atPath: original.path) else { return }
        // In this order, because an older change also makes a file older.
        for date in [FileAttributeKey.modificationDate, .creationDate] {
            if let value = dates[date] { try? files.setAttributes([date: value], ofItemAtPath: copy.path) }
        }
    }
}

import Foundation
import Shoots
import Words

/// Watches the drives that photos go to, so that a full one is no surprise in the middle of a shoot.
@MainActor
final class DriveSpace: ObservableObject {
    /// The drive of the shoot, and that of the second copies.
    @Published private(set) var rooms: [DriveRoom] = []
    /// Called when a drive becomes low, and again when it is almost full.
    var onLess: ((DriveRoom) -> Void)?

    private var warned: [String: DriveRoom.Level] = [:]
    private var photoSizes: [URL: Int64] = [:]
    private var looking: Task<Void, Never>?
    private var folders: [URL] = []

    var fullest: DriveRoom? { rooms.min { $0.photos < $1.photos } }

    /// Learns how large photos are here. A RAW and its JPEG count as one photo.
    func saved(_ file: URL, size: Int) {
        if photoSizes.count > 50 { photoSizes.removeAll() }
        photoSizes[file.deletingPathExtension(), default: 0] += Int64(size)
    }

    private var photoSize: Int64 {
        photoSizes.count < 3 ? DriveRoom.usualPhoto : photoSizes.values.reduce(0, +) / Int64(photoSizes.count)
    }

    /// A camera has just been connected, and what was said before is long gone from the screen.
    func warnAgain() { warned = [:] }

    func look(at folders: [URL]) {
        self.folders = folders
        guard looking == nil else { return }
        looking = Task {
            let size = photoSize
            // Asking takes about as long as drawing a frame.
            let found = await Task.detached { folders.compactMap { Self.room(at: $0, photoSize: size) } }.value
            looking = nil
            // Both can be on one drive, or on two of the same name. Then the fuller one counts.
            var new: [DriveRoom] = []
            for room in found {
                if let index = new.firstIndex(where: { $0.name == room.name }) { if room.free < new[index].free { new[index] = room } } else { new.append(room) }
            }
            if new != rooms { rooms = new }
            for room in new {
                if room.level > warned[room.name] ?? .plenty { onLess?(room) }
                warned[room.name] = room.level
            }
        }
    }

    nonisolated static func room(at folder: URL, photoSize: Int64) -> DriveRoom? {
        var folder = folder
        while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" { folder.deleteLastPathComponent() }
        guard let free = free(at: folder) else { return nil }
        let name = (try? folder.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName ?? loc("The drive")
        return DriveRoom(name: name, free: free, photoSize: photoSize)
    }

    /// - Parameter folder: must exist.
    nonisolated static func free(at folder: URL) -> Int64? {
        guard let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return nil }
        // The first is zero on drives that the Mac does not tidy by itself.
        return max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0))
    }
}

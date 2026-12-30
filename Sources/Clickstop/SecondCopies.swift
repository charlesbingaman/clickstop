import AppKit
import Cameras
import Combine
import Shoots
import SwiftUI
import Words

/// Puts every photo of the shoot on a second drive as well, a moment after it is safe on the
/// first. While that drive is away the photos wait, and follow when it is back.
@MainActor
final class SecondCopies: ObservableObject {
    typealias File = SecondQueue.File

    /// Not published, because it would be copied with each change.
    private var queue = SecondQueue() { didSet { if left != queue.count { left = queue.count } } }
    /// How many files wait.
    @Published private(set) var left = 0
    @Published private(set) var fault: String?
    /// Paths of the files that are known to be in both places.
    private(set) var safe: Set<String> = []
    /// The second drive took no more. Then no file is tried until it has room again.
    private var isFull = false
    /// Kept between launches, because the drive can stay away for days.
    private static let file = Storage.folder.appendingPathComponent("Second copies.json")
    /// Where they were kept at first. Settings are no place for many thousand files.
    private static let key = "secondCopiesWaiting"
    private var keeping: Task<Void, Never>?
    private var isKept = true

    private var importer: ImportModel?
    private var shoots: ShootBook?
    private var copying: Task<Void, Never>?
    private var watches: Set<AnyCancellable> = []
    @Published private var wasAway = false

    var isOn: Bool { importer?.secondRoot != nil }
    var isAway: Bool { importer?.isSecondDriveMissing == true }

    func start(_ importer: ImportModel, _ shoots: ShootBook) {
        self.importer = importer
        self.shoots = shoots
        let older = Storage.defaults.data(forKey: Self.key), kept = (try? Data(contentsOf: Self.file)) ?? older
        if isOn, let files = kept.flatMap({ try? JSONDecoder().decode([File].self, from: $0) }) { queue.add(files) }
        if older != nil { keep() }
        // Published values arrive before they are set.
        importer.$secondRoot.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.startOver() }
        }.store(in: &watches)
        shoots.$current.map { $0?.folder }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }.store(in: &watches)
        let drives = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            drives.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.objectWillChange.send()
                    self?.look()
                }
            }.store(in: &watches)
        }
        // Nothing tells when a folder is back, as on a network drive.
        Timer.publish(every: 3, tolerance: 1, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            MainActor.assumeIsolated { self?.lookForFolder() }
        }.store(in: &watches)
        look()
        work()
    }

    private func lookForFolder() {
        guard isOn else { return }
        if isAway != wasAway {
            wasAway = isAway
            look()
        } else if isFull {
            // Someone may have made room.
            work()
        }
    }

    func add(_ url: URL, of shoot: Shoot?) {
        guard isOn, let root = shoot?.root ?? shoots?.root else { return }
        queue.add([File(url: url, root: root)])
        keep()
        work()
    }

    private func startOver() {
        copying?.cancel()
        copying = nil
        queue = SecondQueue()
        safe = []
        (fault, isFull) = (nil, false)
        keep()
        look()
    }

    /// Finds photos that have only one copy, also from before the drive was chosen or the app was started.
    func look() {
        guard let second = importer?.secondRoot, !isAway else { return }
        // What waits can be from an earlier shoot.
        guard let shoot = shoots?.current else { return work() }
        Task {
            let (missing, there) = await Self.compare(shoot, second)
            guard importer?.secondRoot == second else { return }
            safe.formUnion(there)
            queue.add(missing.map { File(url: $0, root: shoot.root) })
            // Photos now say that they are in two places.
            objectWillChange.send()
            keep()
            work()
        }
    }

    nonisolated private static func compare(_ shoot: Shoot, _ second: URL) async -> ([URL], Set<String>) {
        let missing = SecondPlace.missing(from: shoot, in: second)
        return (missing, Set(ShootFiles.photos(in: shoot).flatMap { $0 }.map(\.path)).subtracting(missing.map(\.path)))
    }

    private func work() {
        guard copying == nil, let second = importer?.secondRoot, !isAway, !queue.isEmpty else { return }
        queue.retry()
        copying = Task {
            var hasFailed = false
            while !Task.isCancelled, !isAway, let file = queue.first {
                do {
                    try await Self.copy(file, to: second)
                    guard !Task.isCancelled else { return }
                    safe.insert(file.url.path)
                    queue.finishFirst()
                    isFull = false
                    if !hasFailed, fault != nil { fault = nil }
                } catch {
                    guard !Task.isCancelled else { return }
                    // A file that was moved away needs no copy. Anything else is tried again with the next photo.
                    if !FileManager.default.fileExists(atPath: file.url.path) { queue.finishFirst(); continue }
                    guard !isAway else { break }
                    // A full drive will not take the others either, and each try would write as much as fits.
                    isFull = (error as? CocoaError)?.code == .fileWriteOutOfSpace
                    let words = isFull ? loc("The drive for second copies is full. \(left == 1 ? loc("1 file waits") : loc("\(left) files wait")) until it has room.")
                        : loc("\(file.url.lastPathComponent) has no second copy yet. \(error.localizedDescription)")
                    if fault != words { fault = words }
                    if isFull { break }
                    hasFailed = true
                    queue.parkFirst()
                }
                keep()
            }
            if !Task.isCancelled { copying = nil }
        }
    }

    /// Asks for room first, so that a full drive is not filled to the last byte again and again.
    nonisolated private static func copy(_ file: File, to second: URL) async throws {
        guard let folder = SecondPlace.folder(of: file.url, below: file.root, in: second) else { throw CocoaError(.fileNoSuchFile) }
        if let size = try file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize, let free = DriveSpace.free(at: second), free < Int64(size),
           !FileManager.default.fileExists(atPath: folder.appendingPathComponent(file.url.lastPathComponent).path) { throw CocoaError(.fileWriteOutOfSpace) }
        _ = try await PhotoStore.duplicate(file.url, in: folder)
    }

    /// Writes down what waits, a moment later and all at once.
    private func keep() {
        isKept = false
        guard keeping == nil else { return }
        keeping = Task {
            try? await Task.sleep(for: .seconds(1))
            await write()
            keeping = nil
            if !isKept { keep() }
        }
    }

    private func write() async {
        guard !isKept else { return }
        isKept = true
        if await Self.write(queue) { Storage.defaults.removeObject(forKey: Self.key) }
    }

    /// - Returns: whether it is on the disk. If not, as on a full one, what was written before stays.
    nonisolated private static func write(_ queue: SecondQueue) async -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(queue.files).write(to: file, options: .atomic)
            return true
        } catch { return false }
    }

    /// Whether every file of a photo is in two places.
    func hasBoth(_ files: [URL]) -> Bool { isOn && files.allSatisfy { safe.contains($0.path) } }

    /// Gives up the copy on its way without leaving half a file. It follows after the next start.
    func finish() async {
        copying?.cancel()
        await copying?.value
        keeping?.cancel()
        await keeping?.value
        await write()
    }
}

/// How the second copies stand, and where they go.
struct SecondCopyStatus: View {
    @ObservedObject var copies: SecondCopies
    @ObservedObject var importer: ImportModel

    var body: some View {
        LabeledContent {
            HStack {
                Button(importer.secondRoot == nil ? loc("Choose…") : loc("Change…"), action: importer.chooseSecondRoot)
                if importer.secondRoot != nil { Button("Turn Off", action: importer.stopSecondCopies) }
            }
        } label: {
            Text("Second copy")
            Text(importer.secondRoot.map { Sandbox.short($0) } ?? loc("Off")).lineLimit(1).truncationMode(.middle)
        }
        if copies.isOn {
            let count = copies.left, photos = count == 1 ? loc("1 file waits") : loc("\(count) files wait")
            if copies.isAway {
                Label(count == 0 ? loc("The second drive is not connected.") : loc("The second drive is not connected. \(photos) for it."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.alert)
            } else if let fault = copies.fault {
                Label(fault, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
            } else if importer.isSecondOnSameDrive {
                Label("This folder is on the same drive. Choose another drive to be safe if one fails.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.alert)
            } else if count > 0 {
                Label(count == 1 ? loc("Copying 1 file") : loc("Copying \(count) files"), systemImage: "arrow.triangle.2.circlepath")
            } else {
                Label("Your photos are in 2 places", systemImage: "checkmark.circle")
            }
        }
    }
}

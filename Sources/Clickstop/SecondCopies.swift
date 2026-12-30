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
    struct File: Codable, Equatable {
        let url: URL
        /// The folder all shoots are in, which the second drive stands for.
        let root: URL
    }

    /// Kept between launches, because the drive can stay away for days.
    @Published private(set) var waiting: [File] = [] {
        didSet { if waiting != oldValue, let data = try? JSONEncoder().encode(waiting) { Storage.defaults.set(data, forKey: Self.key) } }
    }
    private static let key = "secondCopiesWaiting"
    @Published private(set) var fault: String?
    /// Paths of the files that are known to be in both places.
    @Published private(set) var safe: Set<String> = []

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
        let left = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([File].self, from: $0) } ?? []
        if isOn { waiting = left }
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
        guard isOn, isAway != wasAway else { return }
        wasAway = isAway
        look()
    }

    func add(_ url: URL, of shoot: Shoot?) {
        guard isOn, let root = shoot?.root ?? shoots?.root else { return }
        let file = File(url: url, root: root)
        if !waiting.contains(file) { waiting.append(file) }
        work()
    }

    private func startOver() {
        copying?.cancel()
        copying = nil
        waiting = []
        safe = []
        fault = nil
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
            for file in missing.map({ File(url: $0, root: shoot.root) }) where !waiting.contains(file) { waiting.append(file) }
            work()
        }
    }

    nonisolated private static func compare(_ shoot: Shoot, _ second: URL) async -> ([URL], Set<String>) {
        let missing = SecondPlace.missing(from: shoot, in: second)
        return (missing, Set(ShootFiles.photos(in: shoot).flatMap { $0 }.map(\.path)).subtracting(missing.map(\.path)))
    }

    private func work() {
        guard copying == nil, let second = importer?.secondRoot, !isAway, !waiting.isEmpty else { return }
        copying = Task {
            var failed: [File] = []
            while !Task.isCancelled, !isAway, let file = waiting.first(where: { !failed.contains($0) }) {
                do {
                    guard let folder = SecondPlace.folder(of: file.url, below: file.root, in: second) else { throw CocoaError(.fileNoSuchFile) }
                    _ = try await PhotoStore.duplicate(file.url, in: folder)
                    guard !Task.isCancelled else { return }
                    safe.insert(file.url.path)
                    waiting.removeAll { $0 == file }
                    if failed.isEmpty { fault = nil }
                } catch {
                    guard !Task.isCancelled else { return }
                    // A file that was moved away needs no copy. Anything else is tried again with the next photo.
                    if !FileManager.default.fileExists(atPath: file.url.path) { waiting.removeAll { $0 == file }; continue }
                    failed.append(file)
                    if !isAway { fault = loc("\(file.url.lastPathComponent) has no second copy yet. \(error.localizedDescription)") }
                }
            }
            if !Task.isCancelled { copying = nil }
        }
    }

    /// Whether every file of a photo is in two places.
    func hasBoth(_ files: [URL]) -> Bool { isOn && files.allSatisfy { safe.contains($0.path) } }

    /// Gives up the copy on its way without leaving half a file. It follows after the next start.
    func finish() async {
        copying?.cancel()
        await copying?.value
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
            let count = copies.waiting.count, photos = count == 1 ? loc("1 file waits") : loc("\(count) files wait")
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

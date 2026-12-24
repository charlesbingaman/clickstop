import AppKit
import Library
import Shoots
import SwiftUI

/// Copies chosen photos into a folder that the user picks, and says how it went.
@MainActor
final class PhotoCopier: ObservableObject {
    @Published private(set) var progress: (done: Int, all: Int)?
    @Published private(set) var result: PhotoCopies.Result?
    private var work: Task<Void, Never>?
    private var hush: Task<Void, Never>?

    /// - Parameter shoot: the name of the photo's shoot folder.
    func copy(_ photos: [CullItem], marks: MarkBook, shoot: (URL) -> String) {
        let photos = photos.filter { !$0.record.files.isEmpty }
        guard !photos.isEmpty, work == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Copy"
        panel.message = (photos.count == 1 ? "\(photos[0].name) is copied" : "\(photos.count) photos are copied") + " into the folder you choose. The originals stay where they are."
        let options = NSHostingView(rootView: CopyOptions())
        options.frame.size = options.fittingSize
        panel.accessoryView = options
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let defaults = Storage.defaults
        let copies = PhotoCopies(folder: folder, files: defaults.string(forKey: CopyOptions.files).flatMap(PhotoCopies.Files.init) ?? .all,
                                 writesMarks: defaults.object(forKey: CopyOptions.marks) as? Bool ?? true)
        let keepsShoots = defaults.bool(forKey: CopyOptions.shoots), addsDrawings = defaults.object(forKey: CopyOptions.drawings) as? Bool ?? true
        run(copies, photos.map { ($0.record, marks[$0.id], addsDrawings ? marks.sketch(on: $0.id) : Sketch(), keepsShoots ? shoot($0.id) : "") })
    }

    func run(_ copies: PhotoCopies, _ photos: [(record: PhotoRecord, marks: PhotoMarks, sketch: Sketch, subfolder: String)]) {
        hush?.cancel()
        result = nil
        progress = (0, photos.count)
        work = Task {
            var result = PhotoCopies.Result()
            for (index, photo) in photos.enumerated() {
                guard !Task.isCancelled else { break }
                result = await Self.copy(photo.record, photo.marks, photo.sketch, photo.subfolder, copies, result)
                progress = (index + 1, photos.count)
            }
            progress = nil
            work = nil
            self.result = result
            guard result.failed.isEmpty else { return }
            hush = Task {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { self.result = nil }
            }
        }
    }

    nonisolated private static func copy(_ record: PhotoRecord, _ marks: PhotoMarks, _ sketch: Sketch, _ subfolder: String, _ copies: PhotoCopies,
                                         _ result: PhotoCopies.Result) async -> PhotoCopies.Result {
        var result = result
        var drawn: (() throws -> Data)?
        if !sketch.isEmpty, let file = record.finished { drawn = { try SketchPicture.jpeg(of: file, with: sketch) } }
        copies.copy(record, marks: marks, subfolder: subfolder, drawn: drawn, into: &result)
        return result
    }

    /// The photo being copied is finished first, so that no half file is left.
    func stop() async {
        work?.cancel()
        await work?.value
    }

    func dismiss() { result = nil }
}

private struct CopyOptions: View {
    static let files = "copyFiles", marks = "copyMarks", shoots = "copyShoots", drawings = "copyDrawings"

    @AppStorage(files, store: Storage.defaults) private var wanted = PhotoCopies.Files.all
    @AppStorage(marks, store: Storage.defaults) private var writesMarks = true
    @AppStorage(shoots, store: Storage.defaults) private var keepsShoots = false
    @AppStorage(drawings, store: Storage.defaults) private var addsDrawings = true

    var body: some View {
        Form {
            Picker("Files:", selection: $wanted) { ForEach(PhotoCopies.Files.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.fixedSize()
            Toggle("Keep each shoot in a folder of its own", isOn: $keepsShoots)
            Toggle("Write flags, stars and colors beside RAW files, for Adobe\u{2019}s and other programs", isOn: $writesMarks)
                .disabled(wanted == .finished)
            Toggle("Add a JPEG with the drawing on it, for photos you drew on", isOn: $addsDrawings)
        }
        .padding(16)
    }
}

/// How the copying goes, over the lower edge of the photos.
struct CopyStatus: View {
    @ObservedObject var copier: PhotoCopier

    var body: some View {
        if let progress = copier.progress {
            strip {
                ProgressView(value: Double(progress.done), total: Double(progress.all)).frame(width: 120)
                Text("Copying \(min(progress.done + 1, progress.all)) of \(progress.all)").monospacedDigit()
                Button("Stop") { Task { await copier.stop() } }.buttonStyle(.borderless)
            }
        } else if let result = copier.result {
            strip {
                Image(systemName: result.failed.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                Text(result.summary).help(result.failed.joined(separator: ", "))
                if !result.newest.isEmpty {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(result.newest) }.buttonStyle(.borderless)
                }
                Button("Close", systemImage: "xmark", action: copier.dismiss).labelStyle(.iconOnly).buttonStyle(.borderless)
            }
        }
    }

    private func strip(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12, content: content)
            .font(Theme.text(13))
            .padding(.horizontal, 16).frame(height: 44)
            .floatingGlass(in: Capsule())
            .padding(16)
            .accessibilityElement(children: .contain)
    }
}

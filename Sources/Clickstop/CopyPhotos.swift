import AppKit
import Library
import LiveTools
import Shoots
import SwiftUI
import Words

/// Copies chosen photos into a folder that the user picks, and says how it went.
@MainActor
final class PhotoCopier: ObservableObject {
    @Published private(set) var progress: (done: Int, all: Int)?
    @Published private(set) var result: PhotoCopies.Result?
    /// What it is doing with them.
    @Published private(set) var word = loc("Copying")
    /// Something else to say about photos that went out, for a moment.
    @Published private(set) var remark: String?
    private var work: Task<Void, Never>?
    private var hush: Task<Void, Never>?

    /// - Parameter shoot: the name of the photo's shoot folder.
    /// - Returns: false if no folder was chosen.
    @discardableResult
    func copy(_ photos: [CullItem], marks: MarkBook, words: (URL) -> PhotoDescription?, shoot: (URL) -> String) -> Bool {
        let photos = photos.filter { !$0.record.files.isEmpty }
        guard !photos.isEmpty, work == nil else { return true }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = loc("Copy")
        panel.message = (photos.count == 1 ? loc("\(photos[0].name) is copied") : loc("\(photos.count) photos are copied")) + loc(" into the folder you choose. The originals stay where they are.")
        let options = NSHostingView(rootView: CopyOptions())
        options.frame.size = options.fittingSize
        panel.accessoryView = options
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK, let folder = panel.url else { return false }
        let defaults = Storage.defaults
        let copies = PhotoCopies(folder: folder, files: defaults.string(forKey: CopyOptions.files).flatMap(PhotoCopies.Files.init) ?? .all,
                                 writesMarks: defaults.object(forKey: CopyOptions.marks) as? Bool ?? true)
        let keepsShoots = defaults.bool(forKey: CopyOptions.shoots), addsDrawings = defaults.object(forKey: CopyOptions.drawings) as? Bool ?? true,
            addsAdjusted = defaults.object(forKey: CopyOptions.adjusted) as? Bool ?? true
        // What the Mac wrote may be wrong, so it only goes along when asked for. What someone wrote always does.
        let addsWords = defaults.bool(forKey: CopyOptions.words)
        let looks = addsAdjusted ? Dictionary(photos.map { ($0.id, (marks.adjustment(of: $0.id), marks.turn(of: $0.id))) }) { first, _ in first } : [:]
        run(copies, looks: looks, photos.map { ($0.record, marks[$0.id], words($0.id).flatMap { addsWords || $0.isEdited ? $0 : nil }, addsDrawings ? marks.sketch(on: $0.id) : Sketch(), keepsShoots ? shoot($0.id) : "") })
        return true
    }

    /// - Parameter looks: how photos are adjusted and turned, for a finished JPEG of each that is.
    func run(_ copies: PhotoCopies, looks: [URL: (PhotoAdjustment, LiveTurn)] = [:], _ photos: [(record: PhotoRecord, marks: PhotoMarks, words: PhotoDescription?, sketch: Sketch, subfolder: String)]) {
        begin(loc("Copying"), photos.count)
        work = Task {
            var result = PhotoCopies.Result()
            for (index, photo) in photos.enumerated() {
                guard !Task.isCancelled else { break }
                result = await Self.copy(photo.record, photo.marks, photo.words, photo.sketch, looks[photo.record.id], photo.subfolder, copies, result)
                progress = (index + 1, photos.count)
            }
            end(with: result)
        }
    }

    /// Copies photos into a shoot, just as they are.
    /// - Parameter then: gets the result before it shows, also of a copying that was stopped.
    func paste(_ photos: [PhotoRecord], into folder: URL, then: @escaping @MainActor (PhotoCopies.Result) async -> Void) {
        guard work == nil else { return }
        // Marks go along inside the library and need no file. One that lies beside a RAW does come.
        let copies = PhotoCopies(folder: folder, writesMarks: false)
        begin(loc("Copying"), photos.count)
        work = Task {
            var result = PhotoCopies.Result()
            for (index, photo) in photos.enumerated() {
                guard !Task.isCancelled else { break }
                result = await Self.copy(photo, PhotoMarks(), nil, Sketch(), nil, "", copies, result)
                progress = (index + 1, photos.count)
            }
            await then(result)
            end(with: result)
        }
    }

    /// Makes a JPEG of each photo.
    /// - Parameter then: takes the files, if they go on from the folder to somewhere else.
    func export(_ photos: [ExportedPhoto], longEdge: Int?, to folder: URL, then: (@MainActor ([URL]) -> Void)? = nil) {
        guard work == nil else { return }
        begin(then == nil ? loc("Exporting") : loc("Preparing"), photos.count)
        work = Task {
            var result = PhotoCopies.Result(), made: [URL] = []
            result.deed = "exported"
            for (index, photo) in photos.enumerated() {
                guard !Task.isCancelled else { break }
                do {
                    if let file = try await Self.export(photo, longEdge, to: folder) {
                        result.copied += 1
                        made.append(file)
                        if result.newest.count < 20 { result.newest.append(file) }
                    } else {
                        result.known += 1
                    }
                } catch {
                    result.failed.append(photo.record.name)
                }
                progress = (index + 1, photos.count)
            }
            guard let then else { return end(with: result) }
            let isStopped = Task.isCancelled
            (progress, work) = (nil, nil)
            // Some of them are not what was asked for, so it says so, and sends the rest.
            if !result.failed.isEmpty {
                result.newest = []
                self.result = result
            }
            if !isStopped, !made.isEmpty { then(made) }
        }
    }

    nonisolated private static func export(_ photo: ExportedPhoto, _ longEdge: Int?, to folder: URL) async throws -> URL? {
        guard let file = photo.record.shown else { throw CocoaError(.fileNoSuchFile) }
        return try PhotoCopies.add(ExportPicture.jpeg(of: file, longEdge: longEdge, turn: photo.turn, look: photo.look, notes: photo.notes), named: photo.record.name, in: folder,
                                   isSame: ExportPicture.isSame)
    }

    private func begin(_ word: String, _ count: Int) {
        hush?.cancel()
        (self.word, result, remark, progress) = (word, nil, nil, (0, count))
    }

    private func end(with result: PhotoCopies.Result) {
        (progress, work) = (nil, nil)
        self.result = result
        if result.failed.isEmpty { hushLater() }
    }

    func say(_ remark: String) {
        hush?.cancel()
        self.remark = remark
        hushLater()
    }

    private func hushLater() {
        hush = Task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { (result, remark) = (nil, nil) }
        }
    }

    nonisolated private static func copy(_ record: PhotoRecord, _ marks: PhotoMarks, _ words: PhotoDescription?, _ sketch: Sketch, _ look: (PhotoAdjustment, LiveTurn)?,
                                         _ subfolder: String, _ copies: PhotoCopies,
                                         _ result: PhotoCopies.Result) async -> PhotoCopies.Result {
        var result = result
        var drawn: (() throws -> Data)?
        if !sketch.isEmpty, let file = record.finished { drawn = { try SketchPicture.jpeg(of: file, with: sketch) } }
        var adjusted: (() throws -> Data)?
        if let look, !look.0.isEmpty, let file = record.shown { adjusted = { try AdjustedPicture.jpeg(of: file, with: look.0, turn: look.1) } }
        copies.copy(record, marks: marks, words: words, subfolder: subfolder, drawn: drawn, adjusted: adjusted, into: &result)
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
    static let files = "copyFiles", marks = "copyMarks", words = "copyWords", shoots = "copyShoots", drawings = "copyDrawings", adjusted = "copyAdjusted"

    @AppStorage(files, store: Storage.defaults) private var wanted = PhotoCopies.Files.all
    @AppStorage(marks, store: Storage.defaults) private var writesMarks = true
    @AppStorage(words, store: Storage.defaults) private var addsWords = false
    @AppStorage(shoots, store: Storage.defaults) private var keepsShoots = false
    @AppStorage(drawings, store: Storage.defaults) private var addsDrawings = true
    @AppStorage(adjusted, store: Storage.defaults) private var addsAdjusted = true

    var body: some View {
        Form {
            Picker("Files:", selection: $wanted) { ForEach(PhotoCopies.Files.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }.fixedSize()
            Toggle("Keep each shoot in a folder of its own", isOn: $keepsShoots)
            Toggle("Write flags, stars, colors and your captions beside RAW files, for Adobe\u{2019}s and other programs", isOn: $writesMarks)
                .disabled(wanted == .finished)
            Toggle("Also captions and keywords written by this Mac", isOn: $addsWords)
                .disabled(wanted == .finished || !writesMarks).padding(.leading, 20)
            Toggle("Add a JPEG with the drawing on it, for photos you drew on", isOn: $addsDrawings)
            Toggle("Add a finished JPEG of photos you adjusted or cropped", isOn: $addsAdjusted)
        }
        .padding(16)
    }
}

/// How the copying goes, over the lower edge of the photos.
struct CopyStatus: View {
    @ObservedObject var copier: PhotoCopier

    var body: some View {
        if let progress = copier.progress {
            StatusStrip {
                ProgressView(value: Double(progress.done), total: Double(progress.all)).frame(width: 120)
                Text(loc("\(copier.word) \(min(progress.done + 1, progress.all)) of \(progress.all)")).monospacedDigit()
                Button("Stop") { Task { await copier.stop() } }.modifier(StripButton())
            }
        } else if let result = copier.result {
            StatusStrip {
                Image(systemName: result.failed.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                Text(result.summary).help(result.failed.joined(separator: ", "))
                if !result.newest.isEmpty {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(result.newest) }.modifier(StripButton())
                }
                Button("Close", systemImage: "xmark", action: copier.dismiss).labelStyle(.iconOnly).buttonStyle(.keyed(.borderless))
            }
        } else if let remark = copier.remark {
            StatusStrip {
                Image(systemName: "checkmark.circle")
                Text(remark)
            }
        }
    }
}

/// A line over the lower edge of the photos that says how something goes.
struct StatusStrip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .font(Theme.text(13))
            .padding(.horizontal, 16).frame(height: 44)
            .floatingGlass(in: Capsule())
            .padding(16)
            .accessibilityElement(children: .contain)
    }
}

/// A button in such a line, which must not read like a part of the sentence before it.
struct StripButton: ViewModifier {
    func body(content: Content) -> some View { content.buttonStyle(.keyed(.bordered)).buttonBorderShape(.capsule) }
}

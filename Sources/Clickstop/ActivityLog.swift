import AppKit
import SwiftUI

/// What went on, to find out later what went wrong. It stays on this Mac.
@MainActor
final class ActivityLog: ObservableObject {
    enum Kind: String { case event, photo, problem }

    struct Entry: Identifiable {
        let id: Int
        let time: Date
        let kind: Kind
        let text: String

        /// A line of the file, and of what is copied.
        var line: String { "\(ActivityLog.clock.string(from: time))\t\(kind.rawValue)\t\(text)" }
    }

    @Published private(set) var entries: [Entry] = []
    private let file: URL
    private var handle: FileHandle?
    static let limit = 2000

    init(file: URL = Storage.folder.appendingPathComponent("Activity.log")) {
        self.file = file
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n")
        entries = lines.suffix(Self.limit).enumerated().compactMap { index, line in
            let parts = line.split(separator: "\t", maxSplits: 2).map(String.init)
            guard parts.count == 3, let time = Self.clock.date(from: parts[0]), let kind = Kind(rawValue: parts[1]) else { return nil }
            return Entry(id: index, time: time, kind: kind, text: parts[2])
        }
        // Otherwise the file would grow forever.
        if lines.count > 2 * Self.limit { try? Data(entries.map { $0.line + "\n" }.joined().utf8).write(to: file, options: .atomic) }
    }

    func add(_ kind: Kind, _ text: String) {
        let text = text.replacingOccurrences(of: "\n", with: " ")
        // A fault that comes back every moment would push out everything else.
        if let last = entries.last, last.text == text, Date().timeIntervalSince(last.time) < 60 { return }
        let entry = Entry(id: (entries.last?.id ?? -1) + 1, time: Date(), kind: kind, text: text)
        entries.append(entry)
        if entries.count > Self.limit + 200 { entries.removeFirst(200) }
        if handle == nil { handle = open() }
        try? handle?.write(contentsOf: Data((entry.line + "\n").utf8))
    }

    private func open() -> FileHandle? {
        let files = FileManager.default
        try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: file.path) { files.createFile(atPath: file.path, contents: nil) }
        let handle = try? FileHandle(forWritingTo: file)
        _ = try? handle?.seekToEnd()
        return handle
    }

    fileprivate nonisolated static let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return clock
    }()
}

/// The window behind Help > Activity Log.
struct ActivityView: View {
    @ObservedObject var log: ActivityLog
    /// What to say about the Mac and the camera above a copy.
    let summary: () -> String

    @ViewState private var showsProblemsOnly = false
    @ViewState private var search = ""

    private var shown: [ActivityLog.Entry] {
        log.entries.reversed().filter {
            (!showsProblemsOnly || $0.kind == .problem) && (search.isEmpty || $0.text.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        let shown = shown
        List(shown) { entry in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(entry.time, format: .dateTime.day().month().hour().minute().second())
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                Image(systemName: symbol(entry.kind)).foregroundStyle(entry.kind == .problem ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(.secondary)).frame(width: 18)
                Text(entry.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView(log.entries.isEmpty ? "Nothing Yet" : "Nothing Found", systemImage: "list.bullet.rectangle",
                                       description: Text("Connections, photos and problems are listed here. The list stays on this Mac."))
            }
        }
        .searchable(text: $search, prompt: "Search")
        .toolbar {
            Picker("Show", selection: $showsProblemsOnly) {
                Text("All").tag(false)
                Text("Problems").tag(true)
            }
            .pickerStyle(.segmented)
            Button("Copy", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(([summary()] + shown.reversed().map(\.line)).joined(separator: "\n"), forType: .string)
            }
            .help("Copy what is listed, to paste it into a message")
            .disabled(shown.isEmpty)
        }
        .frame(minWidth: 560, minHeight: 320)
    }

    private func symbol(_ kind: ActivityLog.Kind) -> String {
        switch kind {
        case .event: "circle.fill"
        case .photo: "photo"
        case .problem: "exclamationmark.triangle.fill"
        }
    }
}

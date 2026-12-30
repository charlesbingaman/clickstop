import AppKit
import Ingest
import Library
import Shoots
import SwiftUI
import Words

/// Folders that could move into the folder for shoots, and the names they would have there.
struct FolderMoves: Identifiable {
    struct Item: Identifiable {
        let folder: URL
        var day: Date
        var name: String
        let photos: Int
        var id: URL { folder }
    }

    struct Staying {
        let name: String, reason: String
    }

    let id = UUID()
    let root: URL
    var items: [Item] = []
    /// Those that cannot move, and why.
    var staying: [Staying] = []

    /// - Parameter day: as 2026-12-24, the day of its first photo.
    mutating func add(_ shoot: ShootFolder, day: String?, photos: Int) {
        let parts = (day ?? "").split(separator: "-").compactMap { Int($0) }
        let date = parts.count == 3 ? Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) : nil
        items.append(Item(folder: shoot.folder, day: date ?? Date(), name: shoot.name, photos: photos))
        // A name that is free, so that a yes is enough.
        let name = shoot.name
        for number in 2...99 where !name.isEmpty && isTaken(items[items.count - 1]) { items[items.count - 1].name = "\(name) \(number)" }
    }

    /// Where a folder would go: "2026.12.24 Pears", as every shoot.
    func place(of item: Item) -> URL { Shoot(name: item.name, day: Shoot.day(of: item.day), root: root).folder }

    private func isTaken(_ item: Item) -> Bool {
        let place = place(of: item)
        return FolderMove.isTaken(place) || items.contains { $0.id != item.id && self.place(of: $0).path.lowercased() == place.path.lowercased() }
    }

    /// What is wrong with the name. Nil if nothing is.
    func problem(with item: Item) -> String? {
        if item.name.trimmingCharacters(in: .whitespaces).isEmpty { return loc("Give the folder a name.") }
        return isTaken(item) ? loc("There is a folder with this name already.") : nil
    }

    /// Why a folder has to stay where it is. Nil if it can move.
    /// - Parameter current: the folder that new photos go to.
    static func reasonToStay(_ folder: URL, root: URL, current: URL?) -> String? {
        let files = FileManager.default, path = folder.resolvingSymlinksInPath().path
        func holds(_ other: URL) -> Bool { (other.resolvingSymlinksInPath().path + "/").hasPrefix(path == "/" ? "/" : path + "/") }
        if holds(root) { return loc("Your Clickstop folder is inside it.") }
        if let current, holds(current) { return loc("New photos are being saved in it.") }
        let own: [FileManager.SearchPathDirectory] = [.desktopDirectory, .documentDirectory, .downloadsDirectory, .picturesDirectory, .moviesDirectory, .musicDirectory, .libraryDirectory]
        if ([Sandbox.home] + own.flatMap { files.urls(for: $0, in: .userDomainMask) }).contains(where: holds) { return loc("It is one of the Mac\u{2019}s own folders.") }
        let drive = (try? folder.resourceValues(forKeys: [.volumeURLKey]))?.volume
        if let drive, holds(drive) { return loc("It is a whole drive.") }
        if let drive, files.fileExists(atPath: drive.appendingPathComponent("DCIM").path) {
            return loc("It is on a memory card, which Clickstop never changes. Import copies its photos to the Mac.")
        }
        if (try? folder.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true { return loc("Its drive can only be read.") }
        return nil
    }
}

/// How far the moving is, and how it went.
@MainActor
final class MoveProgress: ObservableObject {
    struct Report: Equatable {
        var isUndo = false
        /// The new places.
        var places: [URL] = []
        /// Folders whose originals could not be put in the Trash.
        var leftovers: [String] = []
        var problems: [String] = []
        var isStopped = false

        var summary: String {
            let moved = places.count == 1 ? "\u{201C}\(places[0].lastPathComponent)\u{201D}" : loc("\(places.count) folders")
            if !problems.isEmpty { return places.isEmpty ? problems[0] : loc("\(moved) moved. \(problems[0])") }
            if places.isEmpty { return loc("Stopped. Nothing was moved.") }
            if !leftovers.isEmpty { return loc("\(moved) copied. The original is still there too, as it could not go to the Trash.") }
            return isUndo ? loc("\(moved) moved back") : loc("\(moved) moved")
        }
    }

    /// Nil while nothing moves.
    @Published private(set) var fraction: Double?
    @Published private(set) var name = ""
    @Published private(set) var report: Report?
    private var work: Task<Void, Never>?
    private var hush: Task<Void, Never>?
    private var number = (index: 0, all: 1)

    func run(_ body: @escaping @MainActor () async -> Report) {
        guard work == nil else { return }
        hush?.cancel()
        report = nil
        fraction = 0
        work = Task {
            let report = await body()
            fraction = nil
            work = nil
            self.report = report
            guard report.problems.isEmpty, report.leftovers.isEmpty else { return }
            hush = Task {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { self.report = nil }
            }
        }
    }

    func begin(_ name: String, _ index: Int, of all: Int) {
        self.name = name
        number = (index, all)
        reach(0)
    }

    func reach(_ part: Double) { if fraction != nil { fraction = (Double(number.index) + part) / Double(number.all) } }

    /// A folder that is still being copied stays where it is, and its copies are taken away.
    func stop() async {
        work?.cancel()
        await work?.value
    }

    func dismiss() { report = nil }
}

/// Asks for the names of folders before they move.
struct MoveFolderView: View {
    @ViewState private var moves: FolderMoves
    @FocusState private var named: URL?
    private let library: LibraryModel
    private let isCopied: Bool

    init(moves: FolderMoves, library: LibraryModel) {
        _moves = .init(initialValue: moves)
        self.library = library
        isCopied = moves.items.contains { !FolderMove(from: $0.folder, to: moves.place(of: $0)).staysOnDrive }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.title3.weight(.semibold))
                if !moves.items.isEmpty { Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                ForEach(moves.staying, id: \.name) { folder in
                    Text(moves.items.isEmpty ? folder.reason : loc("\u{201C}\(folder.name)\u{201D} stays. \(folder.reason)")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding([.horizontal, .top], 20)
            if !moves.items.isEmpty {
                Form { ForEach($moves.items) { item($0) } }
                    .formStyle(.grouped)
                    .scrollDisabled(moves.items.count < 3)
                    .fixedSize(horizontal: false, vertical: moves.items.count < 3)
                    .frame(height: moves.items.count < 3 ? nil : 440)
                if moves.items.count > 2 { Divider() }
            }
            HStack {
                Spacer()
                if moves.items.isEmpty {
                    Button("OK") { library.toMove = nil }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", role: .cancel) { library.toMove = nil }.keyboardShortcut(.cancelAction)
                    Button(moves.items.count == 1 ? loc("Move Folder") : loc("Move \(moves.items.count) Folders")) { library.move(moves) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(moves.items.contains { moves.problem(with: $0) != nil })
                }
            }
            .padding([.horizontal, .bottom], 20)
            // A form that is shown whole ends with this much space itself.
            .padding(.top, (1...2).contains(moves.items.count) ? 0 : 20)
        }
        .frame(width: 500)
        .onAppear { named = moves.items.first?.id }
        .allowsQuitting()
    }

    private var title: String {
        if moves.items.isEmpty { return moves.staying.count == 1 ? loc("\u{201C}\(moves.staying[0].name)\u{201D} can\u{2019}t be moved") : loc("These folders can\u{2019}t be moved") }
        return moves.items.count == 1 ? loc("Move \u{201C}\(moves.items[0].folder.lastPathComponent)\u{201D} to your Clickstop folder?") : loc("Move \(moves.items.count) folders to your Clickstop folder?")
    }

    private var explanation: String {
        let one = moves.items.count == 1
        return (one ? loc("Everything in it goes along to \(library.rootName), with your ratings, drawings and captions. The photos keep their file names.")
            : loc("Everything in them goes along to \(library.rootName), with your ratings, drawings and captions. The photos keep their file names."))
            + (!isCopied ? "" : one ? loc(" Clickstop copies it from the other drive and checks every file before the original goes to the Trash.")
                : loc(" Clickstop copies them from the other drive and checks every file before the originals go to the Trash."))
            + loc(" If Lightroom already uses these photos, you will have to show it the new place.")
    }

    @ViewBuilder private func item(_ item: Binding<FolderMoves.Item>) -> some View {
        Section {
            TextField("Name", text: item.name).focused($named, equals: item.wrappedValue.id)
            DatePicker("Date", selection: item.day, displayedComponents: .date)
            LabeledContent("Folder") {
                if let problem = moves.problem(with: item.wrappedValue) {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else {
                    Text(moves.place(of: item.wrappedValue).lastPathComponent).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
            }
        } header: {
            if moves.items.count > 1 { Text(item.wrappedValue.folder.lastPathComponent) }
        }
    }
}

/// How the moving goes, over the lower edge of the photos.
struct MoveStatus: View {
    @ObservedObject var mover: MoveProgress

    var body: some View {
        if let fraction = mover.fraction {
            StatusStrip {
                ProgressView(value: fraction).frame(width: 120)
                Text(loc("Moving \u{201C}\(mover.name)\u{201D}")).lineLimit(1)
                Button("Stop") { Task { await mover.stop() } }.modifier(StripButton())
            }
        } else if let report = mover.report {
            StatusStrip {
                Image(systemName: report.problems.isEmpty && report.leftovers.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                Text(report.summary).lineLimit(2).help(report.problems.joined(separator: "\n"))
                if !report.places.isEmpty {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(report.places) }.modifier(StripButton())
                }
                Button("Close", systemImage: "xmark", action: mover.dismiss).labelStyle(.iconOnly).buttonStyle(.keyed(.borderless))
            }
        }
    }
}

import AppKit
import Automation
import Combine
import Library
import Shoots
import Words

/// Runs the photographer's own shortcuts when something happens. They run beside the app, one after the other, so that a slow
/// or broken one holds nothing up.
@MainActor
final class AutomationEvents: ObservableObject {
    /// The names are kept in people's settings, so they must not change.
    enum Event: String, CaseIterable, Codable {
        case photo, pick, series, set, shoot, camera

        var title: String {
            switch self {
            case .photo: loc("A photo is saved")
            case .pick: loc("A photo is picked")
            case .series: loc("A series is finished")
            case .set: loc("A set starts")
            case .shoot: loc("A shoot starts")
            case .camera: loc("A camera connects")
            }
        }

        /// What the shortcut gets as its input.
        var input: String {
            switch self {
            case .photo, .pick: loc("Gets the photo: its JPEG, or else its RAW")
            case .series: loc("Gets all photos of the series")
            case .set, .shoot: loc("Gets the folder")
            case .camera: loc("Gets the name of the camera")
            }
        }
    }

    struct AppleShortcut: Codable, Hashable, Identifiable {
        let id: String
        let name: String
    }

    private struct Job {
        let event: Event
        let shortcut: AppleShortcut
        let inputs: [URL]
        /// Written only for the shortcut.
        var isTemporary = false
    }

    private static let key = "eventShortcuts"

    @Published private(set) var chosen: [Event: AppleShortcut] {
        didSet { if let data = try? JSONEncoder().encode(chosen) { Storage.defaults.set(data, forKey: Self.key) } }
    }
    /// All shortcuts on this Mac. Nil until they were read.
    @Published private(set) var all: [AppleShortcut]?
    @Published private(set) var running: AppleShortcut?
    @Published private(set) var waiting = 0
    /// What the last one that failed said.
    @Published private(set) var fault: String?

    private let model: ShootingModel
    private let tool: URL
    private var jobs: [Job] = [] { didSet { waiting = jobs.count } }
    private var worker: Task<Void, Never>?
    private var process: Process?
    private var watches: Set<AnyCancellable> = []
    /// A RAW can come so long after its JPEG that both seem whole.
    private var told: Set<URL> = []
    private var place: (shoot: URL, set: String)?
    private var seriesPhotos: [PhotoRecord]?
    /// What a shortcut does itself must not start it again, or it would never end.
    private var isQuiet = false
    /// Whether a shortcut started the series, until its last photo is here.
    var isOwnSeries = false

    /// - Parameter tool: another one is only for tests.
    init(_ model: ShootingModel, tool: URL = URL(fileURLWithPath: "/usr/bin/shortcuts")) {
        (self.model, self.tool) = (model, tool)
        chosen = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Event: AppleShortcut].self, from: $0) } ?? [:]
        place = model.shoots.current.map { ($0.folder, $0.setTitle) }
        model.shoots.$current.dropFirst().sink { [weak self] in self?.moved(to: $0) }.store(in: &watches)
        model.$cameraName.removeDuplicates().compactMap { $0 }.sink { [weak self] in self?.connected($0) }.store(in: &watches)
        model.series.$progress.map { $0 != nil }.removeDuplicates().dropFirst().sink { [weak self] in self?.series(isRunning: $0) }.store(in: &watches)
        model.marks.onPick = { [weak self] in self?.picked($0) }
    }

    var isRunning: Bool { running != nil }
    /// Whether one of these shortcuts seems to ask for what is being done.
    var isOwn: Bool { isRunning && ScriptCaller.mayBeShortcut.get() }

    func choose(_ shortcut: AppleShortcut?, for event: Event) {
        chosen[event] = shortcut
        fault = nil
    }

    /// Does what one of these shortcuts asks for, without starting any for it.
    func quietly<Result>(_ work: () throws -> Result) rethrows -> Result {
        let before = isQuiet
        isQuiet = before || isOwn
        defer { isQuiet = before }
        return try work()
    }

    /// The same for as long as a photo takes to arrive.
    func quietly<Result>(_ work: () async throws -> Result) async rethrows -> Result {
        let before = isQuiet
        isQuiet = before || isOwn
        defer { isQuiet = before }
        return try await work()
    }

    // MARK: What happens

    func saved(_ record: PhotoRecord) {
        seriesPhotos?.removeAll { $0.id == record.id }
        seriesPhotos?.append(record)
        guard told.insert(record.id).inserted, !isOwnSeries else { return }
        add(.photo, [record.finished])
    }

    private func picked(_ photos: [URL]) {
        for photo in photos {
            guard let record = model.desk.place(of: photo).map({ model.desk.items[$0].record }) ?? model.library.record(photo) else { continue }
            add(.pick, [record.finished])
        }
    }

    private func moved(to shoot: Shoot?) {
        let new = shoot.map { (shoot: $0.folder, set: $0.setTitle) }, old = place
        place = new
        guard let shoot, let new, old?.shoot != new.shoot || old?.set != new.set else { return }
        let event = old?.shoot == new.shoot ? Event.set : .shoot
        guard chosen[event] != nil, !isQuiet else { return }
        let folder = event == .set ? shoot.setFolder : shoot.folder
        // Otherwise the first photo makes it.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        add(event, [folder])
    }

    private func connected(_ camera: String) {
        guard chosen[.camera] != nil, !isQuiet else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Camera \(UUID().uuidString).txt")
        guard (try? camera.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
        add(.camera, [file], isTemporary: true)
    }

    private func series(isRunning: Bool) {
        if isRunning {
            (seriesPhotos, isOwnSeries) = ([], false)
            return
        }
        Task {
            // The last photos are still on their way.
            while model.hasPhotosOnTheWay, !model.series.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
            // Another one has begun, and these photos belong to both now.
            guard !model.series.isRunning else { return }
            let photos = seriesPhotos ?? [], isOwn = isOwnSeries
            (seriesPhotos, isOwnSeries) = (nil, false)
            if !isOwn, !photos.isEmpty { add(.series, photos.map(\.finished)) }
        }
    }

    // MARK: Running

    private func add(_ event: Event, _ inputs: [URL?], isTemporary: Bool = false) {
        guard !isQuiet, !model.purchases.isBasic, let shortcut = chosen[event] else { return }
        jobs.append(Job(event: event, shortcut: shortcut, inputs: inputs.compactMap { $0 }, isTemporary: isTemporary))
        guard worker == nil else { return }
        worker = Task {
            while !jobs.isEmpty { await run(jobs.removeFirst()) }
            worker = nil
        }
    }

    /// Leaves out everything that waits and ends the one that runs.
    func stop() {
        jobs.filter(\.isTemporary).flatMap(\.inputs).forEach { try? FileManager.default.removeItem(at: $0) }
        jobs = []
        process?.terminate()
    }

    private func run(_ job: Job) async {
        running = job.shortcut
        defer {
            running = nil
            if job.isTemporary { job.inputs.forEach { try? FileManager.default.removeItem(at: $0) } }
        }
        let limit = Task {
            try await Task.sleep(for: .seconds(600))
            process?.terminate()
        }
        defer { limit.cancel() }
        let status: Int32, said: String
        if Sandbox.isOn {
            do {
                try await ShortcutsEvents.run(job.shortcut.id, with: job.inputs, limit: 600)
                (status, said) = (0, "")
            } catch { (status, said) = (1, error.localizedDescription) }
        } else {
            (status, _, said) = await call(["run", job.shortcut.id] + job.inputs.flatMap { ["--input-path", $0.path] })
        }
        guard status != 0 else {
            fault = nil
            return model.log.add(.event, "The shortcut \u{201C}\(job.shortcut.name)\u{201D} ran, because \(job.event.title.lowercased())")
        }
        let reason = said.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = loc("The shortcut \u{201C}\(job.shortcut.name)\u{201D} did not finish. \(reason.isEmpty ? loc("Try it in the Shortcuts app.") : reason)")
        // Said once, not with each photo of a burst. The log has them all.
        if fault == nil { model.report(text) } else { model.log.add(.problem, text) }
        fault = text
    }

    /// Reads which shortcuts there are.
    func look() async {
        if Sandbox.isOn {
            do { all = try await ShortcutsEvents.list() } catch { fault = loc("The shortcuts could not be read. \(error.localizedDescription)") }
            return
        }
        let (status, text, _) = await call(["list", "--show-identifiers"], isJob: false)
        if status == 0 { all = Self.read(text) }
    }

    /// One in each line, as "Send to Client (8F2C...)".
    nonisolated static func read(_ text: String) -> [AppleShortcut] {
        text.split(separator: "\n").compactMap { line in
            guard line.hasSuffix(")"), let start = line.lastIndex(of: "("), UUID(uuidString: String(line[line.index(after: start)...].dropLast())) != nil else {
                return line.isEmpty ? nil : AppleShortcut(id: String(line), name: String(line))
            }
            return AppleShortcut(id: String(line[line.index(after: start)...].dropLast()), name: line[..<start].trimmingCharacters(in: .whitespaces))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func call(_ arguments: [String], isJob: Bool = true) async -> (status: Int32, output: String, errors: String) {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        // What a shortcut gives back at its end can be a whole photo, and nobody here wants it.
        process.standardOutput = isJob ? FileHandle.nullDevice : output
        process.standardError = errors
        if isJob { self.process = process }
        defer { if isJob { self.process = nil } }
        // Read while it runs, because a full pipe would stop it.
        async let said = Self.read(errors)
        async let listed = isJob ? "" : Self.read(output)
        let status: Int32 = await withCheckedContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                try? errors.fileHandleForWriting.close()
                try? output.fileHandleForWriting.close()
                done.resume(returning: -1)
            }
        }
        return (status, await listed, await said)
    }

    nonisolated private static func read(_ pipe: Pipe) async -> String {
        await Task.detached { String(decoding: (try? pipe.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self) }.value
    }
}

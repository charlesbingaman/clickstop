import Foundation

/// Notes for the Lightroom Classic plug-in: one small file for each photo to add. They wait
/// on disk, so nothing is lost while Lightroom is closed or busy. The plug-in never
/// moves or copies a photo; it adds the file where it is.
public struct LightroomInbox: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    private var failedFolder: URL { folder.appendingPathComponent("failed", isDirectory: true) }
    /// The plug-in rewrites this file every few seconds.
    private var signOfLife: URL { folder.appendingPathComponent("plugin.txt") }

    public func add(photo: URL, to shoot: Shoot, date: Date = Date()) throws {
        guard !photo.path.contains("\n") else { throw CocoaError(.fileWriteInvalidFileName) }
        var note = "photo=\(photo.path)\nshoot=\(shoot.folderTitle)\nset=\(shoot.setTitle)\n"
        if let preset = shoot.preset, !preset.id.contains(where: \.isNewline) { note += "preset=\(preset.id)\n" }
        if let notes = shoot.notes?.filled(for: shoot) {
            for (key, value) in [("creator", notes.creator), ("copyright", notes.copyright), ("caption", notes.caption),
                                 ("keywords", notes.keywordList.joined(separator: ","))] where !value.isEmpty {
                note += "\(key)=\(value)\n"
            }
        }
        try write(note, ending: "-\(UUID().uuidString).job", date: date)
    }

    /// Passes on the marks of a photo that is in the catalog. Newer marks replace older ones still waiting.
    public func mark(photo: URL, with marks: PhotoMarks, date: Date = Date()) throws { try mark([photo: marks], date: date) }

    /// Looks through the waiting notes once, however many photos there are.
    public func mark(_ photos: [URL: PhotoMarks], date: Date = Date()) throws {
        try replace("marks", photos.mapValues { marks in
            let pick = marks.flag.map { $0 == .pick ? 1 : -1 } ?? 0
            return "pick=\(pick)\nrating=\(marks.stars)\ncolor=\(marks.color?.rawValue ?? "none")\n"
        }, date)
    }

    /// Passes on exposure, white balance and crop, for the settings in Lightroom's Develop module. It never adds a photo.
    public func adjust(_ photos: [URL: LightroomLook], date: Date = Date()) throws { try replace("look", photos.mapValues(\.note), date) }

    private func replace(_ kind: String, _ notes: [URL: String], _ date: Date) throws {
        var waiting: [Substring: [URL]] = [:]
        for job in jobs(in: folder) {
            let name = job.lastPathComponent
            if let start = name.range(of: "-\(kind)-") { waiting[name[start.lowerBound...], default: []].append(job) }
        }
        for (photo, text) in notes.sorted(by: { $0.key.path < $1.key.path }) {
            guard !photo.path.contains("\n") else { throw CocoaError(.fileWriteInvalidFileName) }
            let note = "photo=\(photo.path)\n\(text)"
            // Stable from one launch to the next, unlike Swift's own hash.
            let name = photo.path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
            let ending = "-\(kind)-\(String(name, radix: 16)).job"
            let all = try waiting[Substring(ending), default: []] + [write(note, ending: ending, date: date)]
            let newest = all.map(\.lastPathComponent).max()
            for job in all where job.lastPathComponent != newest { try? FileManager.default.removeItem(at: job) }
        }
    }

    /// A caption and keywords for a photo that is in the catalog. The plug-in only fills in what is empty there.
    public func describe(_ photo: URL, caption: String, keywords: [String], date: Date = Date()) throws {
        guard !photo.path.contains("\n") else { throw CocoaError(.fileWriteInvalidFileName) }
        func line(_ text: String) -> String { text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        let caption = line(caption), words = keywords.map { line($0).replacingOccurrences(of: ",", with: " ") }.filter { !$0.isEmpty }
        guard !caption.isEmpty || !words.isEmpty else { return }
        var note = "photo=\(photo.path)\nwords=yes\n"
        if !caption.isEmpty { note += "caption=\(caption)\n" }
        if !words.isEmpty { note += "keywords=\(words.joined(separator: ","))\n" }
        try write(note, ending: "-\(UUID().uuidString).job", date: date)
    }

    @discardableResult
    private func write(_ note: String, ending: String, date: Date) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Names sort by time, so photos arrive in the order they were taken.
        let time = String(format: "%015.0f", date.timeIntervalSince1970 * 1000)
        let file = folder.appendingPathComponent(time + ending)
        try Data(note.utf8).write(to: file, options: .atomic)
        return file
    }

    public var waiting: Int { jobs(in: folder).count }
    public var failed: Int { jobs(in: failedFolder).count }

    public func retryFailed() throws {
        for job in jobs(in: failedFolder) {
            try FileManager.default.moveItem(at: job, to: folder.appendingPathComponent(job.lastPathComponent))
        }
    }

    public func isPluginRunning(at date: Date = Date()) -> Bool {
        guard let text = try? String(contentsOf: signOfLife, encoding: .utf8), text != "stopped",
              let written = try? FileManager.default.attributesOfItem(atPath: signOfLife.path)[.modificationDate] as? Date
        else { return false }
        return date.timeIntervalSince(written) < 20
    }

    /// Whether the plug-in was turned off in Lightroom's Plug-in Manager.
    public var isPluginTurnedOff: Bool { (try? String(contentsOf: signOfLife, encoding: .utf8)) == "stopped" }

    // MARK: Presets

    /// The develop presets that the plug-in has listed. Empty until Lightroom has run with it once.
    public var presets: [LightroomPreset] {
        (try? String(contentsOf: folder.appendingPathComponent("presets.txt"), encoding: .utf8)).map(LightroomPreset.list) ?? []
    }

    /// Asks the plug-in for a fresh list, as presets can be added at any time.
    public func askForPresets() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data().write(to: folder.appendingPathComponent("presets.wanted"))
    }

    private func jobs(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "job" }
    }
}

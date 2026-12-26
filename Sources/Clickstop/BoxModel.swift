import AppKit
import Assist
import Cameras
import CommandBox
import Library
import LiveTools
import Looks
import Manual
import Shortcuts
import SwiftUI

/// The one box for everything: what is typed there, what the app offers for it, and what comes of it.
@MainActor
final class BoxModel: ObservableObject {
    struct Notice: Equatable {
        var words: String
        var isProblem = false
    }

    private static let recentKey = "boxRecent", mostRecent = 12

    @Published private(set) var isOpen = false
    @Published var text = "" { didSet { if text != oldValue { look() } } }
    /// The setting whose values are listed, after it was chosen.
    @Published private(set) var scope: CameraSetting?
    @Published private(set) var rows: [BoxRow] = []
    @Published private(set) var selected = 0
    /// What was done or not, for a moment.
    @Published private(set) var notice: Notice?

    private struct Entry {
        let entry: BoxStock.Entry
        let run: () -> Void
    }

    private var list: BoxList?
    private var recent: [BoxMemory] { didSet { if recent != oldValue, let data = try? JSONEncoder().encode(recent) { Storage.defaults.set(data, forKey: Self.recentKey) } } }
    private var actions: AppActions?
    private weak var input: InputMonitor?
    private var openSettings: () -> Void = {}
    private var entries: [Entry] = []
    private var fading: Task<Void, Never>?

    init() { recent = Storage.defaults.data(forKey: Self.recentKey).flatMap { try? JSONDecoder().decode([BoxMemory].self, from: $0) } ?? [] }

    func begin(_ actions: AppActions, _ input: InputMonitor, openSettings: @escaping () -> Void) {
        (self.actions, self.input, self.openSettings) = (actions, input, openSettings)
        input.isCovered = { [weak self] in self?.isOpen == true }
        input.onEarlyKey = { [weak self] in self?.typeEarly($0) == true }
        // The first look takes longest, so it is not left for the moment when someone waits.
        Task {
            let ready = await Task.detached(priority: .utility) {
                let list = BoxList()
                _ = list.rows(for: "f8, hide the grid", BoxStock())
                return list
            }.value
            list = ready
        }
    }

    /// Fast fingers go on typing before the box is drawn. Not a letter of that may be lost, or do something on the screen below.
    private func typeEarly(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        switch event.keyCode {
        case 36, 76: run(staysOpen: event.modifierFlags.contains(.shift))
        case 53: stepBack()
        case 51: text = String(text.dropLast())
        case 125: move(1)
        case 126: move(-1)
        default: text += (event.characters ?? "").filter { !$0.unicodeScalars.contains { $0.value < 32 || (0xF700...0xF8FF).contains($0.value) } }
        }
        return true
    }

    // MARK: Opening

    func toggle() { isOpen ? close() : open() }

    func open() {
        guard let actions, !isOpen else { return }
        // Two things that take the keyboard would be one too many.
        let model = actions.model
        (model.series.isOpen, model.showsCameraSettings, model.client.isOpen, model.onSet.isOpen, model.isChoosingSet) = (false, false, false, false, false)
        (scope, text, notice) = (nil, "", nil)
        entries = collect(actions)
        look()
        isOpen = true
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        // The keys belong to the screen again.
        input?.window?.makeFirstResponder(nil)
    }

    /// Esc leaves the values of a setting first, and then the box.
    func stepBack() { scope == nil ? close() : leaveScope() }

    func leaveScope() {
        scope = nil
        text = ""
        look()
    }

    // MARK: Choosing

    func move(_ steps: Int) {
        guard !rows.isEmpty else { return }
        selected = min(max(selected + steps, 0), rows.count - 1)
    }

    /// Does what a line says, the chosen one if none is named. Nothing happens on a line that is dim.
    /// - Parameter staysOpen: for one thing after the other.
    func run(_ index: Int? = nil, staysOpen: Bool = false) {
        guard let index = index ?? (rows.isEmpty ? nil : selected), rows.indices.contains(index), rows[index].isPossible else { return }
        let row = rows[index], typed = text
        switch row.wishes.first {
        case .type(let example)?: return text = example
        case .choose(let setting)?:
            scope = setting
            text = ""
            return look()
        case nil: return
        default: break
        }
        remember(row, typed)
        if staysOpen { (scope, text) = (nil, "") } else { close() }
        Task {
            // A mark on an open photo is shown there already, with a button to take it back.
            let isSeen = actions?.isLarge == true && row.wishes.allSatisfy { if case .orders(let orders) = $0 { orders.allSatisfy { if case .act = $0 { true } else { false } } } else { false } }
            var report = await carryOut(row.wishes)
            report.isObvious = report.isObvious || isSeen
            tell(report)
            if isOpen { look() }
        }
    }

    private func remember(_ row: BoxRow, _ typed: String) {
        let memory: BoxMemory? = switch row.wishes[0] {
        case .entry(let id): .entry(id)
        case .command(let command) where !row.isSentence, .turn(let command, _) where !row.isSentence: .command(command.rawValue)
        case .value(let setting, let value): .text("\(CommandName.title(of: setting)) \(value.name)")
        case .find, .page, .setUp: nil
        // An example, or what was done before, was not typed.
        default: .text(typed.isEmpty ? row.title : typed)
        }
        guard let memory else { return }
        // It must mean the same when it is read again.
        if case .text(let text) = memory, !WishReader.read(text).isWhole { return }
        recent = Array(([memory] + recent.filter { $0 != memory }).prefix(Self.mostRecent))
    }

    private func tell(_ report: VoiceReport) {
        guard let problem = report.problems.first else {
            return report.isObvious || report.done.isEmpty ? () : show(Notice(words: BoxList.sentence(report.done)))
        }
        // The screen says it itself.
        if let shown = actions?.model.problem, shown.contains(problem) { return }
        show(Notice(words: problem, isProblem: true))
    }

    private func show(_ new: Notice) {
        notice = new
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: new.words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        fading?.cancel()
        fading = Task {
            try? await Task.sleep(for: .seconds(new.isProblem ? 6 : 2.5))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: What there is

    private func look() {
        guard let actions else { return }
        let list = list ?? BoxList()
        self.list = list
        rows = list.rows(for: text, in: scope, stock(actions))
        // Values begin at the one that is set, and everything else with the best.
        selected = scope != nil && text.isEmpty ? rows.firstIndex(where: \.isNow) ?? 0 : 0
    }

    private func stock(_ actions: AppActions) -> BoxStock {
        let model = actions.model, orders = VoiceOrders(model: model, voice: model.voice)
        var stock = BoxStock()
        stock.isConnected = model.isConnected
        stock.entries = entries.map(\.entry)
        stock.recent = recent
        stock.place = model.importer.isOpen ? (model.importer.cull.isOpen ? .card : .importing) : model.library.isOpen ? (model.library.isCulling ? .culling : .grid) : actions.isLarge ? .photo : .live
        if model.isConnected {
            stock.choices = model.camera.choices.filter { !$0.value.isEmpty }
            for setting in CameraSetting.allCases { stock.values[setting] = model.value(of: setting) }
        }
        stock.isPossible = { actions.action(for: $0) != nil }
        stock.isOn = { actions.isOn($0) }
        stock.warning = { wish in
            switch wish {
            case .orders(let commands): return orders.doubt(commands).map { .init($0.words, isRefusal: $0.isRefusal) }
            case .command(.takePhoto): return orders.doubt([.shoot]).map { .init($0.words, isRefusal: $0.isRefusal) }
            case .series(let plan):
                if model.series.isRunning { return .init("A series is running", isRefusal: true) }
                if let problem = plan.problem(on: model.camera) { return .init(problem, isRefusal: true) }
                return (plan.warning(on: model.camera) ?? model.doubts(about: plan).first).map { .init($0, isRefusal: false) }
            case .newShoot: return model.series.isRunning ? .init("A series is running", isRefusal: true) : nil
            default: return nil
            }
        }
        stock.about = { wish in
            guard case .series(let plan) = wish else { return nil }
            guard let photos = plan.photos, let time = plan.duration(on: model.camera) else { return "Esc stops it" }
            return "\(photos == 1 ? "1 photo" : "\(photos.formatted()) photos"), about \(SeriesControl.time(max(time.rounded(), 1)))"
        }
        return stock
    }

    /// What has a name and no command of its own.
    private func collect(_ actions: AppActions) -> [Entry] {
        let settings = actions.settings, model = actions.model, library = model.library
        func entry(_ id: String, _ title: String, _ symbol: String, _ detail: String, _ words: String = "", _ run: @escaping () -> Void) -> Entry { Entry(entry: .init(id, title, symbol, detail: detail, words: words), run: run) }
        let hasPhoto = actions.isLarge
        var all: [Entry] = settings.setups.map { setup in entry("setup \(setup.id)", setup.name, "bookmark", "Setup") { settings.use(setup, on: model) } }
        all += library.saved.map { search in
            entry("search \(search.id)", search.name, "folder.badge.gearshape", "Saved search") {
                library.isOpen = true
                library.stopCulling()
                library.source = .saved(search.id)
            }
        }
        all += Look.Appearance.allCases.map { look in
            entry("look \(look.rawValue)", "\(look.rawValue) Appearance", ["Light": "sun.max", "Dark": "moon"][look.rawValue] ?? "circle.lefthalf.filled", "Appearance", "theme mode") { settings.looks.look.appearance = look }
        }
        all += PanelLayout.allCases.map { layout in entry("layout \(layout.rawValue)", layout.title, "rectangle.split.2x1", "Layout", "panels arrange") { settings.choices.layout = layout } }
        all += Overlay.Kind.allCases.filter { !hasPhoto || $0 != .lines || !settings.choices.lines.isEmpty }.map { kind in
            entry("grid \(kind.rawValue)", kind.rawValue, "grid", "Grid lines", "overlay rule composition") { settings.showGrid(kind, isPhoto: hasPhoto) }
        }
        all += ScopeKind.allCases.filter { $0 != .histogram }.map { kind in
            entry("scope \(kind.rawValue)", kind.rawValue, kind.symbol, "Histogram view", "scope exposure") {
                settings.choices.scopes.kind = kind
                if hasPhoto { settings.choices.cull.showsTones = true } else { settings.choices.showsHistogram = true }
            }
        }
        for (pane, symbol, words) in [("Appearance", "circle.lefthalf.filled", "theme color tint glass"), ("Layout", "rectangle.split.2x1", "panels"), ("Files", "folder", "names naming folder backup second copy"), ("Marking", "flag", "rating buttons"),
                                      ("Shortcuts", "keyboard", "keys customize change"), ("Setups", "bookmark", "presets"), ("Suggestions", "sparkles", "ai learning"), ("Automation", "gearshape.2", "applescript"), ("Lightroom", "photo.stack", "plug-in plugin")] {
            all.append(entry("pane \(pane)", "\(pane) Settings", symbol, "Settings", "preferences options " + words) { [openSettings] in
                Storage.defaults.set(pane, forKey: "settingsPane")
                openSettings()
            })
        }
        if model.canRequestShutterCount { all.append(entry("count", "Read Shutter Count", "number", "Camera", "actuations clicks", model.readShutterCount)) }
        return all
    }

    // MARK: Doing it

    private struct Refusal: Error { let words: String }

    /// One after the other. What cannot be done is told, and the rest is done all the same.
    func carryOut(_ wishes: [Wish]) async -> VoiceReport {
        var all = VoiceReport()
        guard let actions else { return all }
        for (place, wish) in wishes.enumerated() {
            do {
                let report = try await carryOut(wish, actions, isLast: place == wishes.count - 1)
                all.done += report.done
                all.problems += report.problems
                all.isObvious = all.isObvious && report.isObvious
            } catch let refusal as Refusal { all.problems.append(refusal.words) } catch { break }
        }
        return all
    }

    private func carryOut(_ wish: Wish, _ actions: AppActions, isLast: Bool) async throws -> VoiceReport {
        let model = actions.model, settings = actions.settings, library = model.library
        let orders = VoiceOrders(model: model, voice: model.voice)
        var report = VoiceReport()
        switch wish {
        case .orders(let commands):
            for stop in commands where stop.isStop { model.voice.obey(stop: stop) }
            report = await orders.carryOut(commands.filter { !$0.isStop })
        case .value(let setting, let value): report = await orders.set(setting, to: value)
        case .command(let command): try run(command, actions)
        case .turn(let command, let isOn): if actions.isOn(command) != isOn { try run(command, actions) }
        case .series(let plan):
            guard model.isConnected else { throw Refusal(words: "No camera is connected") }
            guard !model.series.isRunning else { throw Refusal(words: "A series is running") }
            if let problem = plan.problem(on: model.camera) { throw Refusal(words: problem) }
            // It is watched in the live view.
            library.isOpen = false
            model.series.planOnce(fitted(plan, model))
            model.startSeries(autofocus: nil)
            guard model.series.isRunning else {
                model.series.planAsBefore()
                throw Refusal(words: model.problem ?? "The camera is busy")
            }
            if !isLast {
                var isStopped = false
                while model.series.isRunning {
                    isStopped = isStopped || model.series.isStopping
                    try await Task.sleep(for: .milliseconds(50))
                }
                // Whoever ends it early does not want the rest to go on.
                if isStopped { throw CancellationError() }
            }
        case .setUp(let plan):
            try run(.series, actions)
            // Closed again without a start, it must not leave a shutter that takes photos without end.
            model.series.planOnce(fitted(plan, model))
        case .newShoot(let name):
            guard !model.series.isRunning else { throw Refusal(words: "A series is running") }
            model.startShoot(model.shoot(named: name))
            report.add("Shoot \u{201C}\(model.shoots.current?.title ?? name)\u{201D} started", spoken: name)
        case .find(let text):
            library.isOpen = true
            library.stopCulling()
            library.source = .all
            var filter = PhotoFilter()
            filter.text = text
            library.filter = filter
        case .entry(let id): entries.first { $0.entry.id == id }?.run()
        case .page(let id): settings.help.show(.article(id))
        case .choose, .type: break
        }
        return report
    }

    /// How a series is filed stays as it was chosen in its panel.
    private func fitted(_ plan: SeriesPlan, _ model: ShootingModel) -> SeriesPlan {
        var plan = plan
        plan.ownFolders = model.series.plan.ownFolders
        return plan
    }

    private func run(_ command: KeyCommand, _ actions: AppActions) throws {
        guard let action = actions.action(for: command) else { throw Refusal(words: command.obstacle(in: stock(actions).place, isConnected: actions.model.isConnected)) }
        // What opens from the toolbar of the shooting screen needs that screen first, and its button there.
        let isMissing = [.series, .onSet, .shareWithClient].contains(command) && !actions.settings.choices.showsAllControls
        guard isMissing || [.series, .cameraSettings].contains(command) && actions.library.isOpen else { return action() }
        if isMissing { actions.settings.choices.showsAllControls = true }
        actions.library.isOpen = false
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            action()
        }
    }
}

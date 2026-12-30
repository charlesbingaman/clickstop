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
import Words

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

    /// Whether the line to type in is the bar in the title bar, and not one of the box itself.
    @Published private(set) var isInBar = false
    /// The middle of the bar, from the left edge of the window.
    @Published private(set) var barMiddle: CGFloat?
    /// In steps, so that the bar is not laid out anew for each point.
    @Published var windowWidth: CGFloat = 1200 {
        didSet {
            barHasMoved()
            settling?.cancel()
            settling = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { self?.input?.window?.layOutToolbar() }
            }
        }
    }
    private var settling: Task<Void, Never>?
    weak var bar: CommandBarSeat?

    private var list: BoxList?
    private var listKeys = KeyMap()
    private var recent: [BoxMemory] { didSet { if recent != oldValue, let data = try? JSONEncoder().encode(recent) { Storage.defaults.set(data, forKey: Self.recentKey) } } }
    private var actions: AppActions?
    private weak var input: InputMonitor?
    private var openSettings: () -> Void = {}
    private var entries: [BoxEntries.Entry] = []
    private var fading: Task<Void, Never>?

    init() { recent = Storage.defaults.data(forKey: Self.recentKey).flatMap { try? JSONDecoder().decode([BoxMemory].self, from: $0) } ?? [] }

    func begin(_ actions: AppActions, _ input: InputMonitor, openSettings: @escaping () -> Void) {
        (self.actions, self.input, self.openSettings) = (actions, input, openSettings)
        input.isCovered = { [weak self] in self?.isOpen == true }
        input.onEarlyKey = { [weak self] in self?.typeEarly($0) == true }
        // The first look takes longest, so it is not left for the moment when someone waits.
        let keys = actions.settings.keys
        Task {
            let ready = await Task.detached(priority: .utility) {
                let list = BoxList(help: Handbook.Index(keys))
                for text in ["f8, hide the grid", "how do I start"] { _ = list.rows(for: text, BoxStock()) }
                return list
            }.value
            (list, listKeys) = (ready, keys)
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
        entries = BoxEntries.collect(actions, openSettings: openSettings)
        look()
        findBar()
        isOpen = true
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        // The keys belong to the screen again.
        input?.window?.makeFirstResponder(nil)
    }

    /// Each place of the app has a toolbar of its own, and in some there is no bar. What is being typed then goes on in the box.
    func barHasMoved() {
        guard isOpen else { return }
        Task { if isOpen { findBar() } }
    }

    private func findBar() {
        let window = input?.window
        let middle = window?.toolbar?.isVisible == true ? bar?.middle(in: window) : nil
        // In full screen the bar lies in a window of the Mac that does not get the keyboard for sure.
        let takesKeys = middle != nil && bar?.isWide == true && bar?.window === window
        if barMiddle != middle { barMiddle = middle }
        if isInBar != takesKeys { isInBar = takesKeys }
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
            if isOpen {
                // The switches may stand another way now.
                if let actions { entries = BoxEntries.collect(actions, openSettings: openSettings) }
                look()
            }
        }
    }

    private func remember(_ row: BoxRow, _ typed: String) {
        let memory: BoxMemory? = switch row.wishes[0] {
        case .entry(let name): .entry(name.id)
        case .turnEntry(let name, _) where !row.isSentence: .entry(name.id)
        case .command(let command) where !row.isSentence, .turn(let command, _) where !row.isSentence: .command(command.rawValue)
        case .value(let setting, let value): .text("\(CommandName.title(of: setting)) \(value.name)")
        case .find, .page, .setUp, .saveSetup: nil
        // An example, or what was done before, was not typed.
        default: .text(typed.isEmpty ? row.title : typed)
        }
        guard let memory else { return }
        // It must mean the same when it is read again.
        if case .text(let text) = memory, let actions, !WishReader.read(text, stock(actions).lexicon).isWhole { return }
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
        let list = list(for: actions.settings.keys)
        rows = list.rows(for: text, in: scope, stock(actions))
        // Values begin at the one that is set, and everything else with the best.
        // What was only guessed is not chosen, so that the Return key does nothing that nobody asked for.
        selected = scope != nil && text.isEmpty ? rows.firstIndex(where: \.isNow) ?? 0 : rows.first?.group == .guesses ? -1 : 0
    }

    /// What is shown of the manual has the keys that are set now.
    private func list(for keys: KeyMap) -> BoxList {
        if let list, listKeys == keys { return list }
        let new = BoxList(help: Handbook.Index(keys))
        (list, listKeys) = (new, keys)
        return new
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
        stock.locked = { actions.isLocked($0) ? Premium.needed : nil }
        stock.isOn = { actions.isOn($0) }
        stock.warning = { wish in
            if model.purchases.isBasic, Self.needsPremium(wish) { return .init(Premium.needed, isRefusal: true) }
            switch wish {
            // Marks in the grid are for what is selected there.
            case .orders(let commands) where actions.isGrid && commands.allSatisfy { if case .act(let action) = $0 { action.marks } else { false } }:
                return model.library.selection.isEmpty ? .init(loc("Select photos first"), isRefusal: true) : nil
            case .orders(let commands): return orders.doubt(commands).map { .init($0.words, isRefusal: $0.isRefusal) }
            case .command(.takePhoto): return orders.doubt([.shoot]).map { .init($0.words, isRefusal: $0.isRefusal) }
            case .series(let plan):
                if model.series.isRunning { return .init(loc("A series is running"), isRefusal: true) }
                if let problem = plan.problem(on: model.camera) { return .init(problem, isRefusal: true) }
                return (plan.warning(on: model.camera) ?? model.doubts(about: plan).first).map { .init($0, isRefusal: false) }
            case .edit(.kelvin), .edit(.kelvinBy):
                return actions.isLarge && actions.shown.current?.rawFile == nil ? .init(loc("Only a RAW has a color temperature. Type warmer or cooler"), isRefusal: true) : nil
            case .newShoot: return model.series.isRunning ? .init(loc("A series is running"), isRefusal: true) : nil
            default: return nil
            }
        }
        stock.about = { wish in
            if case .edit = wish, actions.isLarge {
                let look = actions.shown.adjustment.words
                return look.isEmpty ? loc("The photo is as it was taken") : loc("Now \(look)")
            }
            guard case .series(let plan) = wish else { return nil }
            guard let photos = plan.photos, let time = plan.duration(on: model.camera) else { return loc("Esc stops it") }
            return loc("\(photos == 1 ? loc("1 photo") : loc("\(photos.formatted()) photos")), about \(SeriesControl.time(max(time.rounded(), 1)))")
        }
        return stock
    }

    // MARK: Doing it

    private struct Refusal: Error { let words: String }

    /// What is typed as a sentence and has no command of its own.
    private static func needsPremium(_ wish: Wish) -> Bool {
        switch wish {
        case .series, .setUp, .newShoot, .saveSetup: true
        default: false
        }
    }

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
        if model.purchases.isBasic, Self.needsPremium(wish) { throw Refusal(words: Premium.needed) }
        switch wish {
        case .orders(let commands):
            for stop in commands where stop.isStop { model.voice.obey(stop: stop) }
            // In the grid, a mark is for what is selected there, and not for the newest photo.
            let marks = commands.compactMap { if case .act(let action) = $0, action.marks { action } else { nil } }
            if actions.isGrid, !marks.isEmpty, marks.count == commands.count {
                guard !library.selection.isEmpty else { throw Refusal(words: loc("Select photos first")) }
                for mark in marks { library.run(mark, isExact: true) }
                break
            }
            report = await orders.carryOut(commands.filter { !$0.isStop })
        case .value(let setting, let value): report = await orders.set(setting, to: value)
        case .command(let command): try run(command, actions)
        case .turn(let command, let isOn): if actions.isOn(command) != isOn { try run(command, actions) }
        case .series(let plan):
            guard model.isConnected else { throw Refusal(words: loc("No camera is connected")) }
            guard !model.series.isRunning else { throw Refusal(words: loc("A series is running")) }
            if let problem = plan.problem(on: model.camera) { throw Refusal(words: problem) }
            // It is watched in the live view.
            library.isOpen = false
            model.series.planOnce(fitted(plan, model))
            model.startSeries(autofocus: nil)
            guard model.series.isRunning else {
                model.series.planAsBefore()
                throw Refusal(words: model.problem ?? loc("The camera is busy"))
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
            guard !model.series.isRunning else { throw Refusal(words: loc("A series is running")) }
            model.startShoot(model.shoot(named: name))
            report.add(loc("Shoot \u{201C}\(model.shoots.current?.title ?? name)\u{201D} started"), spoken: name)
        case .find(let text):
            library.isOpen = true
            library.stopCulling()
            library.source = .all
            var filter = PhotoFilter()
            filter.text = text
            library.filter = filter
        case .entry(let name):
            guard let entry = entries.first(where: { $0.entry.id == name.id }) else { break }
            if let obstacle = entry.entry.obstacle { throw Refusal(words: "\(name.title): \(obstacle)") }
            switch entry.deed {
            case .once(let run):
                run()
                // Nothing on screen says that these are done.
                if ["On Set", "Voice Control", "Client", "Focus", "Culling", "Files"].contains(entry.entry.detail), !name.title.hasSuffix("\u{2026}") { report.add(name.title, spoken: "") }
            case .tell: report.add(name.title, spoken: name.title)
            case .turn, .amount: break
            }
        case .turnEntry(let name, let isOn):
            guard let entry = entries.first(where: { $0.entry.id == name.id }), case .turn(let set) = entry.deed else { break }
            if let obstacle = entry.entry.obstacle { throw Refusal(words: "\(name.title): \(obstacle)") }
            set(isOn)
            // Most of these change nothing that is on screen.
            report.add("\(name.title): \(isOn ? loc("on") : loc("off"))", spoken: "")
        case .amount(let name, let percent):
            if case .amount(let set)? = entries.first(where: { $0.entry.id == name.id })?.deed { set(percent) }
        case .edit(let edit):
            guard actions.isLarge, !model.importer.isOpen else { throw Refusal(words: loc("Open a photo first")) }
            if let problem = await actions.shown.edit(edit) { throw Refusal(words: problem) }
            // It can be seen, and the sliders show the numbers.
            settings.choices.cull.showsAdjusting = true
        case .saveSetup(let name):
            settings.saveSetup(named: name, from: model)
            report.add(loc("Setup \u{201C}\(name)\u{201D} saved"), spoken: name)
        case .page(let id): settings.help.show(passage: id)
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
        // What opens from the toolbar of the shooting screen needs that screen first.
        guard [.series, .cameraSettings].contains(command), actions.library.isOpen else { return action() }
        actions.library.isOpen = false
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            action()
        }
    }
}

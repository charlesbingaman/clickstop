import AppKit
import Combine
import Manual
import Words
import os
import Shortcuts
import SwiftUI

/// Which page of the help is open, what someone mostly shoots, and what they have learned. The tour hangs on it too.
@MainActor
final class HelpDesk: ObservableObject {
    enum Page: Hashable {
        case start, practice
        case article(String)
    }

    /// The name of its window.
    static let window = "help"
    private static let useKey = "mainUse", learnedKey = "tourSteps", missedKey = "missedKeys"

    @Published private(set) var page = Page.start
    @Published private(set) var behind: [Page] = []
    @Published private(set) var ahead: [Page] = []
    @Published var search = ""
    /// The blocks of the open page that answer what was asked.
    @Published private(set) var found: ClosedRange<Int>?
    /// Nil until it was chosen.
    @Published var use: MainUse? { didSet { if use != oldValue { store.set(use?.rawValue, forKey: Self.useKey) } } }
    /// The steps of the tour that were done.
    @Published private(set) var learned: Set<String> = []
    /// Commands whose keys were not known, which come first in the next practice.
    @Published private(set) var missed: [KeyCommand] = []
    /// Whether the tour can use the camera that is connected.
    @Published private(set) var hasCamera = false
    /// Why the practice copy did not open.
    @Published var problem: String?

    let tour = TourGuide()
    var openWindow: OpenWindowAction?
    private let store: UserDefaults
    private var connection: AnyCancellable?
    private var practice: NSRunningApplication?
    private let menuSearch = HelpSearch()
    private weak var purchases: Purchases?
    private var isBasic: Bool { purchases?.isBasic == true }

    /// - Parameter store: where it keeps what was learned.
    init(store: UserDefaults = Storage.lessons) {
        self.store = store
        read()
        tour.help = self
    }

    private func read() {
        use = store.string(forKey: Self.useKey).flatMap(MainUse.init) ?? use
        learned = Set(store.stringArray(forKey: Self.learnedKey) ?? [])
        missed = (store.stringArray(forKey: Self.missedKey) ?? []).compactMap(KeyCommand.init)
    }

    func begin(_ model: ShootingModel, _ settings: ScreenSettings, _ input: InputMonitor) {
        connection = model.$cameraName.map { $0 != nil }.removeDuplicates().sink { [weak self] in self?.hasCamera = $0 }
        tour.follow(model, settings, input)
        purchases = model.purchases
        menuSearch.open = { [weak self] id in self?.show(passage: id) }
        menuSearch.openAll = { [weak self] words in
            self?.show(.start)
            self?.search = words
        }
        NSApp.registerUserInterfaceItemSearchHandler(menuSearch)
        // The practice copy may have added something in the meantime.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        let arguments = Sandbox.arguments
        func value(after name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        guard let use = value(after: "--tour").flatMap(MainUse.init) else { return }
        self.use = use
        // The question for a new shoot would stand in front of the first step.
        (model.shoots.isChoosing, model.shoots.isDue) = (false, false)
        let step = value(after: "--step")
        Task {
            // The window and the camera come a moment later.
            for _ in 0..<50 where input.window?.isVisible != true || !model.hasFrame { try? await Task.sleep(for: .milliseconds(100)) }
            tour.start(at: step ?? firstStep(for: use))
        }
    }

    // MARK: Pages

    func show(_ page: Page) {
        search = ""
        go(to: page)
        openWindow?(id: Self.window)
        NSApp.activate()
    }

    /// Opens a page at a passage: "series#5-7". Without one it opens at its top, and without a page at the start.
    func show(passage id: String) {
        let parts = id.split { $0 == "#" }.map(String.init), blocks = parts.count > 1 ? parts[1].split(separator: "-").compactMap { Int($0) } : []
        show(parts.first.map(Page.article) ?? .start)
        if let first = blocks.first, let last = blocks.last, first <= last { found = first...last }
    }

    /// - Parameter answer: what is marked there.
    func go(to page: Page, at answer: Answer? = nil) {
        found = answer.flatMap { $0.block < 0 ? nil : $0.block...$0.lastBlock }
        guard page != self.page else { return }
        behind.append(self.page)
        (self.page, ahead) = (page, [])
    }

    func goBack() {
        guard let last = behind.popLast() else { return }
        found = nil
        ahead.append(page)
        page = last
    }

    func goForward() {
        guard let next = ahead.popLast() else { return }
        found = nil
        behind.append(page)
        page = next
    }

    // MARK: Learning

    /// The one that is chosen, or else the most common one.
    var mainUse: MainUse { use ?? .products }

    func learn(_ step: String) {
        guard !learned.contains(step) else { return }
        // Together with what the practice copy has added.
        learned.formUnion(store.stringArray(forKey: Self.learnedKey) ?? [])
        learned.insert(step)
        store.set(learned.sorted(), forKey: Self.learnedKey)
    }

    func finish(_ drill: Drill, of commands: [KeyCommand]) {
        missed = drill.missed + missed.filter { !commands.contains($0) }
        store.set(missed.map(\.rawValue), forKey: Self.missedKey)
    }

    func learnedCount(in chapter: TourChapter) -> Int { chapter.steps.filter { learned.contains($0.id) }.count }

    /// Where the tour goes on: the first step that was not done yet, or the beginning if all of them were.
    func firstStep(for use: MainUse) -> String? {
        let steps = Tour.chapters(for: use).flatMap(\.steps).map(\.id)
        return steps.first { !learned.contains($0) } ?? steps.first
    }

    var hasBegun: Bool { Tour.chapters(for: mainUse).contains { learnedCount(in: $0) > 0 } }
    var hasFinished: Bool { Tour.chapters(for: mainUse).allSatisfy { learnedCount(in: $0) == $0.steps.count } }

    // MARK: The tour

    /// In this window, with the camera that is connected.
    func startHere(at step: String?) {
        tour.start(at: step ?? firstStep(for: mainUse))
    }

    /// In a second copy of the app with a simulated camera, where nothing can go wrong.
    func startPractice(at step: String?) {
        guard !Storage.isTryout else { return startHere(at: step) }
        problem = nil
        // The last practice, if it is still open. There is nothing in it to lose.
        practice?.forceTerminate()
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        options.arguments = ["--demo", "--practice", "--tour", mainUse.rawValue] + (step.map { ["--step", $0] } ?? [])
        Task {
            do {
                if Sandbox.isOn { try Sandbox.leave(options.arguments) }
                practice = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: options)
            } catch {
                problem = loc("The practice window could not be opened. \(error.localizedDescription)")
            }
        }
    }

    /// Shows a page's step in the app itself: here if there is a camera for it, or else in the practice copy.
    func showMe(_ step: String) {
        // The free version lacks much of what the tour shows.
        if Tour.step(step)?.needs != nil, !hasCamera || isBasic { startPractice(at: step) } else { startHere(at: step) }
    }
}

/// Lets the search field in the Help menu find the pages of the manual, and the answer to a question.
final class HelpSearch: NSObject, NSUserInterfaceItemSearching {
    @MainActor var open: (String) -> Void = { _ in }
    @MainActor var openAll: (String) -> Void = { _ in }
    private let index = Handbook.Index()
    /// Of what was found. The Mac asks for them on a thread of its own.
    private let titles = OSAllocatedUnfairLock(initialState: [String: String]())

    func searchForItems(withSearch searchString: String, resultLimit: Int, matchedItemHandler handleMatchedItems: @escaping ([Any]) -> Void) {
        let hits = index.search(searchString)
        titles.withLock { titles in for hit in hits { titles[hit.id] = hit.title } }
        handleMatchedItems(hits.prefix(max(resultLimit, 1)).map(\.id))
    }

    func localizedTitles(forItem item: Any) -> [String] {
        guard let id = item as? String, let title = titles.withLock({ $0[id] }) else { return [] }
        return [title]
    }

    func performAction(forItem item: Any) {
        guard let id = item as? String else { return }
        Task { @MainActor in open(id) }
    }

    func showAllHelpTopics(forSearch searchString: String) {
        Task { @MainActor in openAll(searchString) }
    }
}

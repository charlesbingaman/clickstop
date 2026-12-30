import Manual
import Shortcuts
import SwiftUI
import Words

/// Help > Clickstop Help: the manual, the way into the guided tour, and practice for the keys.
struct HelpWindow: View {
    @ObservedObject var help: HelpDesk
    @ObservedObject var settings: ScreenSettings

    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Layout"
    @ViewState private var index = Handbook.Index()
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            list.navigationSplitViewColumnWidth(min: 230, ideal: 285, max: 360)
        } detail: {
            detail.navigationTitle("Clickstop Help")
        }
        .searchable(text: $help.search, placement: .sidebar, prompt: "Search or ask a question")
        .modifier(FindKey())
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Back", systemImage: "chevron.left", action: help.goBack).disabled(help.behind.isEmpty).keyboardShortcut("[").help("Back (\u{2318}[)")
                Button("Forward", systemImage: "chevron.right", action: help.goForward).disabled(help.ahead.isEmpty).keyboardShortcut("]").help("Forward (\u{2318}])")
            }
        }
        .frame(minWidth: 780, minHeight: 520)
        .environment(\.keys, settings.keys)
        .environment(\.openURL, OpenURLAction { link in
            guard let id = ManualPage.article(of: link) else { return .systemAction }
            help.go(to: .article(id))
            return .handled
        })
        .onChange(of: settings.keys, initial: true) { index = Handbook.Index(settings.keys) }
    }

    // MARK: The list

    private func page(_ found: [Handbook.Index.Hit]) -> Binding<HelpDesk.Page?> {
        Binding(get: { help.page }, set: { new in
            guard let new else { return }
            help.go(to: new, at: found.first { .article($0.article.id) == new }?.answer)
        })
    }

    @ViewBuilder private var list: some View {
        let isSearching = !help.search.trimmingCharacters(in: .whitespaces).isEmpty
        let found = isSearching ? index.search(help.search) : []
        List(selection: page(found)) {
            if isSearching {
                ForEach(found) { hit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.answer?.title ?? hit.article.title)
                        // A passage is shown as it stands on its page, long enough to be the answer already.
                        Text(hit.answer?.text ?? hit.article.summary).font(.callout).foregroundStyle(.secondary).lineLimit(hit.answer == nil ? 2 : 5)
                        if let answer = hit.answer, answer.title != hit.article.title { Label(hit.article.title, systemImage: hit.article.symbol).font(.caption).foregroundStyle(.secondary).padding(.top, 2) }
                    }
                    .padding(.vertical, 2)
                    .tag(HelpDesk.Page.article(hit.article.id))
                }
            } else {
                Section {
                    ListLabel(title: loc("Guided Tour"), symbol: "signpost.right").tag(HelpDesk.Page.start)
                    ListLabel(title: loc("Practice Shortcuts"), symbol: "keyboard").tag(HelpDesk.Page.practice)
                }
                ForEach(Handbook.parts) { part in
                    Section(part.title) {
                        ForEach(part.articles) { ListLabel(title: $0.title, symbol: $0.symbol).tag(HelpDesk.Page.article($0.id)) }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .disclosureGroupStyle(.automatic)
        .overlay {
            if isSearching, found.isEmpty {
                ContentUnavailableView {
                    Label("No Answer in the Manual", systemImage: "questionmark.circle")
                } description: {
                    Text("Ask in other words, or look through the pages.")
                } actions: {
                    Button("Show All Pages") { help.search = "" }
                }
            }
        }
    }

    // MARK: The page

    @ViewBuilder private var detail: some View {
        switch help.page {
        case .practice:
            DrillView(help: help, settings: settings)
        case .start:
            ScrollView { StartPage(help: help) }
        case .article(let id):
            if let article = Handbook.article(id) {
                // Every page begins at its top.
                ScrollViewReader { scroller in
                    ScrollView { ManualPage(article: article, help: help, changeKeys: changeKeys) }
                        // Every page is laid out before it can go to a place on it.
                        .task(id: help.found) { if let found = help.found { scroller.scrollTo(found.lowerBound, anchor: UnitPoint(x: 0.5, y: 0.35)) } }
                }
                .id(id)
            } else {
                ContentUnavailableView("This Page Is Gone", systemImage: "questionmark.circle", description: Text("Look for it in the list."))
            }
        }
    }

    private func changeKeys() {
        pane = "Shortcuts"
        openSettings()
    }
}

/// Some symbols are wider than the column for them and would touch the words, such as the three people.
private struct ListLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: symbol).imageScale(isWide ? .small : .medium) }
    }

    private var isWide: Bool {
        guard let size = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.size else { return false }
        return size.width > size.height * 1.7
    }
}

/// What someone shoots, and the tour that fits.
private struct StartPage: View {
    @ObservedObject var help: HelpDesk

    var body: some View {
        VStack(spacing: 32) {
            PageHead(symbol: "signpost.right", title: loc("Guided Tour"),
                     text: loc("It walks you through the app while you use it, and goes on when you have done a step. Take it as often as you like.")) { EmptyView() }
            VStack(alignment: .leading, spacing: 12) {
                title(loc("What do you mostly shoot?"))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(MainUse.allCases) { use in UseButton(use: use, isChosen: help.mainUse == use) { help.use = use } }
                }
            }
            begin
            VStack(alignment: .leading, spacing: 12) {
                title(loc("What it covers"))
                chapters
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    title(loc("The keys for \(help.mainUse.title.startInSentence)"))
                    Spacer()
                    Button("Practice These") { help.go(to: .practice) }
                }
                KeyTable(commands: help.mainUse.keys)
            }
        }
        .frame(maxWidth: ManualPage.width)
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }

    private func title(_ words: String) -> some View { Text(words).font(.title3.bold()).accessibilityAddTraits(.isHeader) }

    // MARK: Starting

    private var word: String { help.hasFinished ? loc("Start Again") : help.hasBegun ? loc("Continue") : loc("Start") }

    @ViewBuilder private var begin: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                if Storage.isTryout {
                    Button(word) { help.startHere(at: nil) }.buttonStyle(.keyed(.borderedProminent)).keyboardShortcut(.defaultAction)
                } else {
                    Button(loc("\(word) with a Pretend Camera")) { help.startPractice(at: help.firstStep(for: help.mainUse)) }
                        .buttonStyle(.keyed(.borderedProminent)).keyboardShortcut(.defaultAction)
                    if help.hasCamera { Button(loc("\(word) with My Camera")) { help.startHere(at: nil) } }
                }
            }
            .controlSize(.large)
            if let problem = help.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
            } else if !Storage.isTryout {
                Text("The pretend camera opens in a window of its own. Your photos, your settings and your camera are left alone.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            }
        }
    }

    private func start(_ chapter: TourChapter) {
        let step = chapter.steps.first { !help.learned.contains($0.id) } ?? chapter.steps.first
        if Storage.isTryout || help.hasCamera { help.startHere(at: step?.id) } else { help.startPractice(at: step?.id) }
    }

    private var chapters: some View {
        let all = Tour.chapters(for: help.mainUse)
        return VStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.element.id) { index, chapter in
                if index > 0 { Divider().padding(.leading, 48) }
                ChapterRow(chapter: chapter, learned: help.learnedCount(in: chapter)) { start(chapter) }
            }
        }
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
    }
}

private struct ChapterRow: View {
    let chapter: TourChapter
    let learned: Int
    let start: () -> Void

    var body: some View {
        let isDone = learned == chapter.steps.count
        HStack(spacing: 12) {
            Image(systemName: chapter.symbol).font(.system(size: 15)).foregroundStyle(.tint).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(chapter.title).fontWeight(.medium)
                Text(chapter.summary).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if isDone {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Done")
            } else {
                Text(learned == 0 ? loc("\(chapter.steps.count) steps") : loc("\(learned) of \(chapter.steps.count)")).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            let word = isDone ? loc("Start Again") : learned > 0 ? loc("Continue") : loc("Start")
            Button(word, action: start).accessibilityLabel("\(word): \(chapter.title)")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .accessibilityElement(children: .contain)
    }
}

/// One kind of work, among the others.
struct UseButton: View {
    let use: MainUse
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                Image(systemName: use.symbol).font(.system(size: 22)).foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(height: 28)
                Text(use.title).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(.quaternary.opacity(isChosen ? 0.7 : 0.35), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), lineWidth: isChosen ? 2 : 1) }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.keyed(.plain, corner: 12))
        .keyChoice("use", isChosen: isChosen)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private extension String {
    /// In the middle of a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// Command-F goes to the search field, as in any window of the Mac that has one.
private struct FindKey: ViewModifier {
    @FocusState private var isSearching: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.searchFocused($isSearching).background {
                Button("Find") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
            }
        } else {
            content
        }
    }
}

import AppKit
import Cameras
import Ingest
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Shows the memory card as days and shoots. Each shoot takes a name, and the right side
/// shows which folders the import will make.
struct ImportView: View {
    @ObservedObject var importer: ImportModel
    @ObservedObject private var cull: CardCull
    @ObservedObject private var settings: ScreenSettings
    let input: InputMonitor
    @Environment(\.undoManager) private var undo

    @ViewState private var active: UInt32?
    /// Photos that were clicked, all in one shoot, and the two ends of the run: where it starts, and
    /// the photo that was reached last.
    @ViewState private var selected: Set<UInt32> = []
    @ViewState private var anchor: UInt32?
    @ViewState private var head: UInt32?
    @ViewState private var shown = Shown()
    @ViewState private var keys = CullKeys()
    @ViewState private var reader = KeyReader()
    @ViewState private var pauseFrame = CGRect.zero
    @FocusState private var naming: UInt32?

    init(importer: ImportModel, settings: ScreenSettings, input: InputMonitor) {
        self.importer = importer
        self.input = input
        cull = importer.cull
        self.settings = settings
    }

    private var isCopying: Bool { importer.phase == .copying }

    var body: some View {
        card
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                if importer.lockedCount > 0, importer.allCount > 0, !cull.isOpen { LockedPhotos(importer: importer, isAll: false) }
            }
            .inspector(isPresented: Binding { importer.showsInspector && !cull.isOpen } set: { if !cull.isOpen { importer.showsInspector = $0 } }) {
                ImportPlan(importer: importer, lightroom: importer.lightroom, pauseFrame: $pauseFrame)
                    .matchedPane(Theme.panel)
                    .inspectorColumnWidth(min: 320, ideal: 360, max: 460)
            }
            .navigationTitle(!cull.isOpen ? loc("Import") : isCopying || importer.shoots.allSatisfy { importer.advice[$0.id] == .copied } ? loc("Cull Photos") : loc("Cull Before Importing"))
            .navigationSubtitle(cull.isOpen ? cullOverview : overview)
            .toolbar { toolbar }
            .onAppear(perform: listen)
            .onChange(of: undo, initial: true) { _, undo in
                importer.undo = undo
                cull.marks.undo = undo
            }
            .onChange(of: importer.source?.id) {
                cull.close()
                importer.asksAboutDuplicates = false
            }
            .modifier(DuplicateQuestion(importer: importer))
            .onDisappear {
                cull.close()
                // On another screen, Undo would change marks and choices that are out of sight.
                importer.undo?.removeAllActions(withTarget: cull.marks)
                importer.undo?.removeAllActions(withTarget: importer)
            }
            .onChange(of: importer.shoots.map(\.id)) { _, ids in
                if selectedShots.isEmpty { selected = [] }
                if active.map({ !ids.contains($0) }) ?? true { active = importer.shoots.last(where: importer.isChosen)?.id ?? ids.last }
            }
    }

    private var cullOverview: String {
        let tally = cull.desk.tally, out = importer.leftOut.count
        return loc("\(tally.marked) of \(cull.desk.items.count) marked, \(tally.picked) picked\(out > 0 ? loc(", \(out) left out") : "")")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if cull.isOpen { cullToolbar } else { importToolbar }
    }

    @ToolbarContentBuilder private var cullToolbar: some ToolbarContent {
        MarkItem()
        ToolbarItem(placement: .navigation) {
            LeadingButton("Back to Shoots", systemImage: "chevron.left", action: stopCulling).help("Back to the shoots on the card (Esc)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu("Culling Options", systemImage: "ellipsis.circle") { CullOptions(settings: settings) }
                .help("Moving on, groups and suggestions")
            Button { importer.keepOnlyPicks(); stopCulling() } label: { Text("Keep Only Picks").toolbarWords() }
                .disabled(isCopying || cull.desk.tally.picked == 0)
                .help("Leave out every photo that is not picked, and go back to name the shoots")
            Button(action: stopCulling) { Text("Done").toolbarWords() }
                .prominentInToolbar()
                .help("Back to the shoots. Rejected photos are left out (Esc)")
        }
    }

    @ToolbarContentBuilder private var importToolbar: some ToolbarContent {
        MarkItem()
        ToolbarItem(placement: .navigation) {
            LeadingButton("Close", systemImage: "xmark") { importer.isOpen = false }
                .help(isCopying ? loc("Go back to shooting while the import goes on (Esc)") : loc("Go back to shooting (Esc)"))
        }
        ToolbarItem(placement: .primaryAction) {
            if isCopying {
                // The menu has the same shortcut, but can be a moment behind.
                Button(action: importer.stop) { Text("Stop").toolbarWords() }.menuKey(.stopImport, settings.keys).tip(loc("Stop here. The originals stay where they are"), .stopImport)
            } else {
                StartButton(importer: importer, isNaming: naming != nil)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button(importer.showsInspector ? loc("Hide Inspector") : loc("Show Inspector"), systemImage: "sidebar.right") { importer.showsInspector.toggle() }
                .tip(importer.showsInspector ? loc("Hide folders and options") : loc("Show folders and options"), .inspector)
        }
    }

    // MARK: The card

    private var overview: String {
        // Never left out: this is what people read before they erase the card.
        let locked = importer.lockedCount > 0 ? importer.allCount > 0 ? loc("\(importer.lockedCount.formatted()) more not imported") : loc("\(importer.lockedCount.formatted()) not imported") : ""
        guard importer.allCount > 0 else { return locked.isEmpty ? importer.sourceName : "\(importer.sourceName): \(locked)" }
        if isCopying { return loc("\(importer.progress.files.formatted()) of \(importer.progress.allFiles.formatted()) files copied") }
        let all = importer.allCount, left = importer.uncopiedCount, chosen = importer.chosenCount, gone = importer.goneCount
        // Everything that is only on the card, also what was left out: this is what people read before they erase it.
        let news = (left > 0 ? loc("\(left.formatted()) of \(all.formatted()) not copied yet") : loc("All \(all.formatted()) copied"))
            + (gone > 0 ? loc(", \(gone.formatted()) since moved or deleted") : "")
        // A long name must not push the numbers out of the window.
        let name = importer.sourceName, short = name.count > 26 ? "\(name.prefix(14))…\(name.suffix(10))" : name
        return "\(short): \(news)\(locked.isEmpty ? "" : ", \(locked)")\(chosen > 0 ? loc(", \(chosen.formatted()) to import") : "")"
    }

    /// A camera that is connected now would only wait.
    private var isAfterTrial: Bool { importer.limit(false).map { $0 != .distantPast } ?? false }

    @ViewBuilder private var card: some View {
        switch importer.phase {
        case .noSource where importer.shoots.isEmpty:
            ContentUnavailableView {
                Label("No Camera or Card", systemImage: "camera")
            } description: {
                Text(isAfterTrial ? loc("Put the memory card into a reader. Photos from your free trial can still be imported. Importing straight from the camera needs the full version.") : importer.cardlessCamera.map { loc("The \($0) hides its memory card while Clickstop controls it. Put the card into a reader, and the photos appear here by themselves.") }
                    ?? loc("Connect the camera by USB and turn it on, or put its memory card into a reader. The photos appear here by themselves."))
            } actions: {
                ForEach(importer.closedCards, id: \.self) { card in Button(loc("Open Card \(card.lastPathComponent)…")) { importer.openCard(card) } }
                Button("Choose Folder…", action: importer.chooseFolder)
            }
        case .reading:
            ProgressView(loc("Reading \(importer.sourceName)"))
        case .failed(let reason):
            ContentUnavailableView {
                Label("The Card Could Not Be Read", systemImage: "exclamationmark.triangle")
            } description: {
                Text(reason)
            } actions: {
                Button("Try Again", action: importer.read)
            }
        default:
            if importer.shoots.isEmpty, importer.movies == 0, importer.lockedCount > 0 {
                LockedPhotos(importer: importer, isAll: true)
            } else if importer.shoots.isEmpty, importer.movies > 0 {
                ContentUnavailableView {
                    Label("Only Movies Here", systemImage: "video")
                } description: {
                    Text(loc("Movies are turned off, so nothing would be imported from \(importer.sourceName)."))
                } actions: {
                    Button(loc("Include \(count(importer.movies, "Movie"))")) { importer.includesMovies = true }
                }
            } else if importer.shoots.isEmpty {
                ContentUnavailableView("No Photos Here", systemImage: "photo.on.rectangle",
                                       description: Text(loc("There are no photos from a camera on \(importer.sourceName).")))
            } else {
                ZStack {
                    // Stays there under the large photos, so that the way back leads to the same place.
                    Resting(isHidden: cull.isOpen) { days }.equatable()
                        .opacity(cull.isOpen ? 0 : 1).disabled(cull.isOpen).accessibilityHidden(cull.isOpen)
                    if cull.isOpen { CardCullView(importer: importer, cull: cull, desk: cull.desk, settings: settings) }
                }
            }
        }
    }

    private func shoot(with shot: CardShot) -> CardShoot? { importer.shoots.first { $0.shots.contains(shot) } }

    /// Shows the photos large, for judging them before they are copied.
    private func startCulling(at shot: CardShot?) {
        guard let shot, let source = importer.source else { return }
        cull.open(order.flatMap(\.shots), at: shot, from: source.photos)
    }

    private func stopCulling() {
        if let id = cull.current, let shoot = importer.shoots.first(where: { $0.shots.contains { $0.id == id } }) {
            active = shoot.id
            if !selected.contains(id) { (selected, anchor) = ([id], id) }
            head = id
            show(Line.place(of: shoot.id), photo: id)
        }
        cull.close()
    }

    private var days: some View {
        let lines = lines
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(lines) { line in
                        switch line {
                        case .day(let shoots): heading(shoots).padding(.top, line.id == lines.first?.id ? 0 : 24)
                        case .rest(let shoot, let previous): rest(before: shoot, after: previous)
                        case .shoot(let shoot): row(shoot)
                        }
                    }
                }
                .padding(24)
            }
            .onChange(of: shown) { _, shown in reader.scrollTo(shown.line) }
        }
    }

    /// What the keyboard moved to. It scrolls into view, but what is clicked stays where it is, or
    /// the second click of a double-click would meet the next photo.
    private struct Shown: Equatable {
        var line = ""
        var photo: UInt32?
        /// Makes the same place count again after someone has scrolled away from it.
        var turn = 0
    }

    private func show(_ line: String, photo: UInt32? = nil) {
        shown = Shown(line: line, photo: photo, turn: shown.turn + 1)
    }

    /// One flat list, because it can only scroll to lines that it knows before they are drawn.
    private enum Line: Identifiable {
        case day([CardShoot])
        case rest(before: CardShoot, after: CardShoot)
        case shoot(CardShoot)

        var id: String {
            switch self {
            case .day(let shoots): Self.place(of: shoots[0].day)
            case .rest(let shoot, _): "rest \(shoot.id)"
            case .shoot(let shoot): Self.place(of: shoot.id)
            }
        }

        /// A shoot has the number of its first photo, and the list must not scroll to that photo instead.
        static func place(of shoot: UInt32) -> String { "shoot \(shoot)" }
        static func place(of day: String) -> String { "day \(day)" }
    }

    private var lines: [Line] {
        let groups = Dictionary(grouping: importer.shoots, by: \.day)
        // The newest day is the one people come for.
        return groups.keys.sorted(by: >).flatMap { day -> [Line] in
            let shoots = groups[day]!
            return [.day(shoots)] + shoots.enumerated().flatMap { index, shoot -> [Line] in
                index > 0 ? [.rest(before: shoot, after: shoots[index - 1]), .shoot(shoot)] : [.shoot(shoot)]
            }
        }
    }

    private func heading(_ shoots: [CardShoot]) -> some View {
        let day = shoots[0].day
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Text(ClockText.day(shoots[0].start)).font(Theme.display(24)).accessibilityAddTraits(.isHeader)
                Spacer()
                let parts = importer.partCount(of: day)
                if parts > 1 {
                    Picker("Folders for this day", selection: Binding { importer.isWhole(day) } set: { importer.setWhole(day, $0) }) {
                        Text(loc("\(parts) Shoots")).tag(false)
                        Text("One for the Day").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.large)
                    .fixedSize()
                    .disabled(isCopying)
                }
            }
            // Keeps the day in place when the switch comes and goes.
            .frame(minHeight: 36)
            DayLine(shoots: shoots, isChosen: importer.isChosen) { activate($0); show(Line.place(of: $0)) }
        }
    }

    private func rest(before shoot: CardShoot, after previous: CardShoot) -> some View {
        HStack(spacing: 12) {
            Text(loc("\(ClockText.length(shoot.start.timeIntervalSince(previous.end))) without photos")).foregroundStyle(.secondary)
            Button("Join Shoots") { importer.join(shoot) }
                .disabled(isCopying)
                .accessibilityHint("Joins this shoot with the one before the break")
        }
        .padding(.leading, 56)
    }

    private func row(_ shoot: CardShoot) -> some View {
        let isChosen = importer.isChosen(shoot)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Toggle("Import this shoot", isOn: Binding { isChosen } set: { _ in activate(shoot.id); importer.toggle(shoot) })
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .frame(width: 44, height: 44)
                    .disabled(isCopying)
                TextField("Shoot name", text: name(of: shoot), prompt: Text(importer.suggestedName(of: shoot)))
                    .textFieldStyle(.roundedBorder)
                    .focused($naming, equals: shoot.id)
                    .onSubmit { nameNext(after: shoot) }
                    .onExitCommand { naming = nil }
                    .frame(maxWidth: 340)
                    .disabled(isCopying)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ClockText.range(shoot.start, shoot.end)).fontWeight(.semibold)
                    Text(note(on: shoot)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .monospacedDigit()
                .padding(.leading, 8)
                Spacer(minLength: 0)
                let known = importer.existingNames(on: shoot.day)
                if !known.isEmpty, importer.count(in: shoot) > 0 {
                    Menu("Add to Existing Shoot", systemImage: "folder.badge.plus") {
                        ForEach(known, id: \.self) { title in Button(title) { importer.choices.names[shoot.id] = title } }
                    }
                    .labelStyle(.iconOnly)
                    .fixedSize()
                    .disabled(isCopying)
                    .help("Add these photos to a shoot from this day that is already on the Mac")
                }
                Button("Cull Photos", systemImage: "eye") { startCulling(at: shoot.shots.first) }
                    .labelStyle(.iconOnly)
                    .tip(loc("Look at these photos large, and choose which to import"), .judgeCard)
            }
            ScrollViewReader { strip in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 4) {
                        ForEach(shoot.shots) { shot in
                            let isSelected = selected.contains(shot.id)
                            ShotPicture(importer: importer, shot: shot, shoot: shoot, isChosen: isChosen, isSelected: isSelected,
                                        together: isSelected ? selected.count : 1, stars: cull.marks(of: shot).stars,
                                        select: { select(shot, in: shoot) }, view: { startCulling(at: shot) }, toggle: { toggle(shot) })
                                .equatable()
                        }
                    }
                }
                .onChange(of: shown) { _, shown in
                    if active == shoot.id, let photo = shown.photo { strip.scrollTo(photo) }
                }
                // The side panel takes room from the strip when it comes back, for instance after culling.
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                    if active == shoot.id, let photo = shown.photo, photo == head { strip.scrollTo(photo) }
                }
            }
            .frame(height: 60)
            .padding(.leading, 52)
            // Only the photos step back, so that the checkbox and the name stay easy to read.
            .opacity(isChosen || active == shoot.id ? 1 : 0.5)
        }
        .controlSize(.large)
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
        .edged()
        .overlay {
            if active == shoot.id { RoundedRectangle(cornerRadius: Theme.panelCorner).strokeBorder(Theme.line, lineWidth: 1) }
        }
        .contentShape(Rectangle())
        .onTapGesture { activate(shoot.id) }
        .onChange(of: naming) { _, id in if id == shoot.id { activate(shoot.id) } }
    }

    private func name(of shoot: CardShoot) -> Binding<String> {
        Binding { importer.choices.names[shoot.id] ?? "" } set: { importer.choices.names[shoot.id] = $0 }
    }

    private func note(on shoot: CardShoot) -> String {
        let kept = shoot.shots.filter { !importer.choices.excluded.contains($0.id) }
        let all = contents(shoot.shots)
        let photos = kept.count == shoot.shots.count ? all : loc("\(kept.count.formatted()) of \(all)")
        let missing = shoot.shots.count(where: importer.isGone)
        let gone = missing == 0 ? "" : missing == shoot.shots.count ? loc(", since moved or deleted") : loc(", \(missing.formatted()) moved or deleted")
        switch importer.advice[shoot.id] {
        case .copied where !importer.duplicates(in: shoot).isEmpty: return loc("\(photos), already on this Mac")
        case .copied: return missing > 0 ? loc("\(all) copied") + gone : loc("\(all), all copied before")
        case .partlyCopied(let done, _) where importer.rawsOnCard(of: shoot) > 0:
            let raws = importer.rawsOnCard(of: shoot)
            return "\(all), " + (done > 0 ? loc("\(done.formatted()) copied, ") : "") + loc("\(raws.formatted()) without the RAW") + gone
        case .partlyCopied(let done, _): return missing > 0 ? loc("\(all), \(done.formatted()) copied") + gone : loc("\(all), \(done.formatted()) copied before")
        case .leftBehind: return loc("\(photos), not copied yet")
        default: return "\(photos), \(size(kept.reduce(0) { $0 + $1.size }))"
        }
    }

    // MARK: Keys and scrolling

    private func listen() {
        active = active ?? importer.shoots.last(where: importer.isChosen)?.id
        input.wantsScroll = { importer.showsInspector && pauseFrame.contains($0) && !isCopying && !cull.isOpen }
        input.onScroll = { steps, _ in
            importer.setPause(importer.pauseIndex + steps)
            return true
        }
        input.onKey = press
        input.onKeyUp = { keys.release($0, cull.desk) }
        input.start()
    }

    /// The order on the screen: newest day first, and each day from morning to evening.
    private var order: [CardShoot] {
        importer.shoots.sorted { $0.day == $1.day ? $0.start < $1.start : $0.day > $1.day }
    }

    private func nameNext(after shoot: CardShoot) {
        let chosen = order.filter { importer.isChosen($0) || $0.id == shoot.id }
        let next = chosen.firstIndex { $0.id == shoot.id }.map { $0 + 1 } ?? 0
        naming = chosen.indices.contains(next) ? chosen[next].id : nil
        if let naming { show(Line.place(of: naming)) }
    }

    // MARK: Selecting photos

    private var selectedShots: [CardShot] {
        selected.isEmpty ? [] : importer.shoots.flatMap(\.shots).filter { selected.contains($0.id) }
    }

    /// The keys go to this shoot from now on. Photos that are selected in another one would take them instead.
    private func activate(_ shoot: UInt32) {
        if active != shoot { selected = [] }
        active = shoot
    }

    /// As in Finder: a click selects one photo, with Command another one, and with Shift a run.
    private func select(_ shot: CardShot, in shoot: CardShoot) {
        let keys = NSEvent.modifierFlags
        if active != shoot.id || selected.isDisjoint(with: shoot.shots.map(\.id)) { (selected, anchor) = ([], nil) }
        active = shoot.id
        head = shot.id
        if keys.contains(.shift), let start = shoot.shots.firstIndex(where: { $0.id == anchor }), let end = shoot.shots.firstIndex(of: shot) {
            selected = Set(shoot.shots[min(start, end)...max(start, end)].map(\.id))
            return
        }
        if keys.contains(.command) { selected.formSymmetricDifference([shot.id]) } else { selected = [shot.id] }
        anchor = shot.id
    }

    /// The arrow keys. With Shift they make the run longer or shorter.
    private func move(_ step: Int, extends: Bool) {
        let shots = selectedShots
        let end = extends ? shots.first { $0.id == head } : nil
        guard let from = end ?? (step < 0 ? shots.first : shots.last), let shoot = shoot(with: from) else { return }
        let next = importer.shot(after: from, by: step, in: shoot) ?? from
        head = next.id
        show(Line.place(of: shoot.id), photo: next.id)
        if extends, let start = shoot.shots.firstIndex(where: { $0.id == anchor }), let end = shoot.shots.firstIndex(of: next) {
            selected = Set(shoot.shots[min(start, end)...max(start, end)].map(\.id))
        } else {
            (selected, anchor) = ([next.id], next.id)
        }
    }

    /// The check on a selected photo is for all that are selected, and does to them what it does to this one.
    private func toggle(_ shot: CardShot) {
        if let shoot = shoot(with: shot) { activate(shoot.id) }
        importer.leave(out: shoot(with: shot).map { importer.isIncluded(shot, in: $0) } ?? false, selected.contains(shot.id) ? selectedShots : [shot])
    }

    private func press(_ event: NSEvent) -> Bool {
        if cull.isOpen { return keys.press(event, in: .card, cull.desk, settings, close: stopCulling, otherwise: input.run) }
        let shoots = order, index = shoots.firstIndex { $0.id == active }, extends = event.modifierFlags.contains(.shift)
        switch event.plainKey {
        case "Esc" where !selected.isEmpty: selected = []
        case "Esc": importer.isOpen = false
        case "Left" where !selected.isEmpty: move(-1, extends: extends)
        case "Right" where !selected.isEmpty: move(1, extends: extends)
        case "Left": importer.setPause(importer.pauseIndex - 1)
        case "Right": importer.setPause(importer.pauseIndex + 1)
        case "Space" where !selected.isEmpty: if !event.isARepeat { importer.toggle(selectedShots) }
        case "Space": if !event.isARepeat, let index { importer.toggle(shoots[index]) }
        case "Up", "Down": go(event.plainKey == "Down" ? 1 : -1, from: index, in: shoots)
        default:
            guard case .command(let command) = reader.read(event, in: .importing, nil, settings) else { return false }
            return perform(command, on: index.map { shoots[$0] })
        }
        return true
    }

    /// On to the next shoot, or back to the one before.
    private func go(_ step: Int, from index: Int?, in shoots: [CardShoot]) {
        selected = []
        let next = index.map { $0 + step } ?? 0
        guard let shoot = shoots[safe: next] else { return }
        active = shoot.id
        // On the way up the day comes into view with its first shoot.
        let isFirst = step < 0 && shoots[safe: next - 1]?.day != shoot.day
        show(isFirst ? Line.place(of: shoot.day) : Line.place(of: shoot.id))
    }

    private func perform(_ command: KeyCommand, on shoot: CardShoot?) -> Bool {
        switch command {
        case .nameShoot:
            guard shoot != nil else { return false }
            naming = active
        case .judgeCard:
            guard let shoot else { return false }
            startCulling(at: selectedShots.first ?? shoot.shots.first)
        case .joinDay:
            guard let day = shoot?.day, importer.partCount(of: day) > 1 else { return false }
            importer.setWhole(day, !importer.isWhole(day))
        default: return input.run(command)
        }
        return true
    }
}

// MARK: Parts

/// Holds still while something covers it. A mark on a full card would otherwise draw every shoot again, unseen.
private struct Resting<Content: View>: View, Equatable {
    let isHidden: Bool
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    nonisolated static func == (old: Self, new: Self) -> Bool { old.isHidden && new.isHidden }
}

/// The side panel: what the import will do, how far it is, and what it did. It is a view of its own
/// so that selecting a photo does not draw it again.
private struct ImportPlan: View {
    @ObservedObject var importer: ImportModel
    @ObservedObject var lightroom: LightroomLink
    /// Where the break slider is.
    @Binding var pauseFrame: CGRect

    private var isCopying: Bool { importer.phase == .copying }

    var body: some View {
        Form {
            status
            if importer.sources.count > 1 || importer.canEject || importer.problem != nil || !importer.closedCards.isEmpty {
                Section("Import From") {
                    if importer.sources.count > 1 {
                        Picker("Source", selection: Binding { importer.source?.id } set: { importer.choose($0) }) {
                            ForEach(importer.sources) { Label($0.name, systemImage: $0.symbol).tag(String?.some($0.id)) }
                        }
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(importer.sourceName)
                        .disabled(isCopying)
                    }
                    ForEach(importer.closedCards, id: \.self) { card in
                        Button(loc("Open Card \(card.lastPathComponent)…"), systemImage: "sdcard") { importer.openCard(card) }.lineLimit(1).truncationMode(.middle).disabled(isCopying)
                    }
                    if importer.canEject {
                        Button(loc("Eject \(importer.sourceName)"), systemImage: "eject", action: importer.eject).lineLimit(1).truncationMode(.middle)
                    }
                    if let problem = importer.problem { warning(problem) }
                }
            }
            if importer.chosenCount > 0, !isCopying {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc("\(size(importer.chosenBytes)) to copy")).monospacedDigit()
                        let out = importer.leftOut
                        if !out.isEmpty { Label(loc("\(contents(out)) left out"), systemImage: "minus.circle").monospacedDigit() }
                        Text("The originals stay where they are. Every copy is checked against them.").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if !isCopying { stars }
            Section("Shoots") {
                PauseControl(importer: importer) { pauseFrame = $0 }.disabled(isCopying)
            }
            Section("Folders on This Mac") {
                LabeledContent {
                    Button("Change…", action: importer.chooseRoot)
                } label: {
                    Text(Sandbox.short(importer.options.root)).lineLimit(1).truncationMode(.middle)
                        .help(importer.options.root.path)
                }
                let folders = importer.destinations
                ForEach(folders, id: \.folder) { folder in
                    LabeledContent {
                        Text(folder.count.formatted()).monospacedDigit()
                    } label: {
                        Label(folder.title, systemImage: "folder").lineLimit(1).truncationMode(.middle).help(folder.title)
                    }
                }
                if folders.isEmpty { Text("Select a shoot to see its folder.").foregroundStyle(.secondary) }
                if importer.isDiskTooFull, importer.chosenCount > 0 {
                    warning(loc("There is not enough room on this disk. Choose another folder or fewer shoots."))
                }
            }
            .disabled(isCopying)
            Section("Second Copy") {
                LabeledContent {
                    HStack {
                        Button(importer.secondRoot == nil ? loc("Choose…") : loc("Change…"), action: importer.chooseSecondRoot)
                        if importer.secondRoot != nil { Button("Turn Off", action: importer.stopSecondCopies) }
                    }
                } label: {
                    Text(importer.secondRoot.map { Sandbox.short($0) } ?? loc("Off")).lineLimit(1).truncationMode(.middle)
                        .help(importer.secondRoot?.path ?? loc("Every photo is copied to one place only"))
                }
                if importer.isSecondDriveMissing {
                    warning(loc("This folder was not found. Check that its drive is connected."))
                } else if importer.isSecondOnSameDrive {
                    warning(loc("This folder is on the same drive. Choose another drive to be safe if one fails."))
                } else if importer.isSecondDiskTooFull {
                    warning(loc("There is not enough room on that drive."))
                }
            }
            .disabled(isCopying)
            Section("Options") {
                if importer.movies > 0 { Toggle(loc("Include \(count(importer.movies, "movie"))"), isOn: $importer.includesMovies) }
                Toggle("Send to Lightroom Classic", isOn: $importer.options.sendsToLightroom).disabled(!lightroom.isInstalled)
                if importer.options.sendsToLightroom { PresetPicker(preset: $importer.options.preset, lightroom: lightroom) }
                Toggle("Keep RAW and JPEG in separate folders", isOn: $importer.options.separatesRaw)
                if importer.source?.kind == .card { Toggle("Eject the card when everything is copied", isOn: $importer.ejects) }
            }
            .disabled(isCopying)
            Section("Photo Info") { PhotoNotesFields(notes: Binding(get: { importer.options.notes }, set: { importer.describe($0) }), year: importer.year) }
                .disabled(isCopying)
        }
        .formStyle(.grouped)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
    }

    /// Photos can be rated on the back of the camera while there is time.
    @ViewBuilder private var stars: some View {
        let rated = importer.rated, isLooking = importer.starsToFind > 0
        // Over a cable they are looked for only when asked. From a card it is a matter of moments.
        let isAsked = importer.source?.photos.isFast == false
        if !rated.isEmpty || isAsked && (isLooking || importer.canFindStars || importer.hasNoStars) {
            Section {
                if !rated.isEmpty {
                    LabeledContent {
                        // Until all are found, it would leave out photos that have stars.
                        Button("Keep Only These", action: importer.keepOnlyRated).help(loc("Selects the \(contents(rated)) with stars, in every shoot, and leaves out all others")).disabled(isLooking)
                    } label: {
                        Label(loc("\(contents(rated)) with stars"), systemImage: "star").monospacedDigit()
                    }
                }
                if isAsked, isLooking {
                    ProgressView(value: Double(importer.starsInAll - importer.starsToFind), total: Double(importer.starsInAll)) {
                        Text(loc("Looking for stars, \(count(importer.starsToFind, "photo")) to go")).monospacedDigit()
                    }
                } else if isAsked, importer.canFindStars {
                    Button("Find Photos Rated on the Camera", systemImage: "star", action: importer.findStars)
                        .help("Looks into each photo for the stars you gave it on the camera")
                } else if isAsked, importer.hasNoStars {
                    Label("No photos with stars", systemImage: "star").foregroundStyle(.secondary)
                }
            }
        }
    }

    /// How far the import is, and then what it did.
    @ViewBuilder private var status: some View {
        if isCopying {
            Section("Importing") {
                ProgressView(value: Double(importer.progress.bytes), total: Double(max(importer.progress.allBytes, 1))) {
                    Text(loc("\(importer.progress.files.formatted()) of \(importer.progress.allFiles.formatted()) files"))
                } currentValueLabel: {
                    Text(importer.progress.secondsLeft.map(ClockText.wait) ?? " ")
                }
                .monospacedDigit()
                Button("Start Culling", action: importer.cullImported).disabled(!importer.canCull)
                    .tip(loc("Cull the photos that are here already. The others join them as they arrive"), .cullImported)
            }
        } else if let summary = importer.summary {
            Section("Last Import") { result(summary) }
        }
    }

    @ViewBuilder private func result(_ summary: ImportModel.Summary) -> some View {
        let done = [summary.photos > 0 || summary.movies == 0 ? count(summary.photos, "photo") : nil,
                    summary.movies > 0 ? count(summary.movies, "movie") : nil].compactMap { $0 }.reduce("") { $0.isEmpty ? $1 : both([$0, $1]) }
        VStack(alignment: .leading, spacing: 4) {
            Text(loc("\(done) imported")).fontWeight(.semibold)
            if summary.left > 0 {
                // What is still on the card is counted below, unless the card is gone.
                Text(loc("\(importer.remaining.isEmpty ? loc("\(count(summary.left, "file")) not copied yet. ") : "")The originals are untouched.")).foregroundStyle(.secondary)
            }
            if !summary.leftOut.isEmpty { Label(loc("\(contents(summary.leftOut)) left out, not on this Mac"), systemImage: "minus.circle") }
            if summary.bytes > 0 {
                Text("Each copy was read back and checked.").foregroundStyle(.secondary)
                Text(loc("\(size(summary.bytes)) at \(size(Int(Double(summary.bytes) / max(summary.seconds, 0.001))))/s"))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if summary.secondCopies > 0 {
                    Label(summary.isOnTwoDrives ? loc("\(count(summary.secondCopies, "file")) safe on two drives") : loc("\(count(summary.secondCopies, "file")) copied twice"),
                          systemImage: summary.isOnTwoDrives ? "checkmark.shield" : "doc.on.doc").foregroundStyle(.secondary)
                }
            }
        }
        ForEach(Array(summary.problems.prefix(3).enumerated()), id: \.offset) { _, problem in
            warning(problem)
        }
        if summary.problems.count > 3 { Text(loc("And \(count(summary.problems.count - 3, "more problem")).")).foregroundStyle(Theme.alert) }
        let remaining = importer.remaining
        if !remaining.isEmpty {
            LabeledContent {
                if !importer.forgotten.isEmpty { Button("Select Them", action: importer.chooseForgotten) }
            } label: {
                Label(summary.leftOut.isEmpty ? loc("Not on this Mac: \(contents(remaining))") : loc("Also not on this Mac: \(contents(remaining))"), systemImage: "exclamationmark.circle").monospacedDigit()
            }
        }
        if importer.canCull || !summary.folders.isEmpty {
            HStack {
                if importer.canCull { Button("Cull These Photos", action: importer.cullImported).tip(loc("Look at them one by one"), .cullImported) }
                if !summary.folders.isEmpty { Button("Show in Finder", action: importer.showInFinder) }
            }
        }
    }
}

/// Asked before photos that are on the Mac already are copied once more.
private struct DuplicateQuestion: ViewModifier {
    @ObservedObject var importer: ImportModel
    @ViewState private var escape: Any?

    func body(content: Content) -> some View {
        let new = importer.question.new, twice = importer.question.twice.count
        content.alert(loc("\(contents(importer.question.twice)) already on this Mac"), isPresented: $importer.asksAboutDuplicates) {
            if new > 0 {
                Button("Import Only New Photos", action: importer.startWithoutDuplicates).keyboardShortcut(.defaultAction)
                Button("Import All Again", action: importer.start)
                Button("Cancel", role: .cancel) {}
            } else {
                Button("Import Again", action: importer.start)
                // Return must not make copies nobody wanted.
                Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
            }
        } message: {
            Text((new > 0 ? new == 1 ? loc("1 other is new. ") : loc("\(new.formatted()) others are new. ") : "") + place
                + (twice == 1 ? loc("Importing it again makes a second copy. The one you have stays as it is.")
                    : loc("Importing them again makes a second copy of each. The ones you have stay as they are.")))
        }
        // A button that Return presses does not get the Escape key as well.
        .onChange(of: importer.asksAboutDuplicates) { _, isOpen in
            if let escape { NSEvent.removeMonitor(escape) }
            escape = !isOpen ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.keyCode == 53 || event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "." else { return event }
                importer.asksAboutDuplicates = false
                return nil
            }
        }
    }

    private var place: String {
        let folders = importer.question.folders
        let start = importer.question.twice.count == 1 ? loc("The copy is in") : loc("The copies are in")
        return folders.isEmpty ? "" : "\(start) “\(folders[0])”" + (folders.count == 1 ? ". " : loc(" and \(count(folders.count - 1, "more folder")). "))
    }
}

/// Starts the import, and says how much it will copy.
private struct StartButton: View {
    @ObservedObject var importer: ImportModel
    let isNaming: Bool

    var body: some View {
        Button(action: importer.startOrAsk) { Text(label).toolbarWords() }
            .prominentInToolbar()
            // While a name is typed, Return goes to the next name, and the menu's ⌘↩ still imports.
            .keyboardShortcut(isNaming ? nil : .defaultAction)
            .disabled(!importer.canStart)
    }

    private var label: String {
        let all = importer.chosenCount, movies = importer.chosenMovies
        if all == 0 { return loc("Import") }
        let what = movies == 0 ? count(all, "Photo") : movies == all ? count(all, "Movie") : loc("\(all.formatted()) Items")
        let twice = importer.duplicates.count
        // The dots say that a question comes first.
        return loc("Import \(what)") + (twice == 0 ? "" : twice == all ? loc(" Again…") : "…")
    }
}

/// A day from midnight to midnight, with a bar for every ten minutes that has photos. The
/// empty stretches are the reason for each suggestion.
private struct DayLine: View {
    let shoots: [CardShoot]
    let isChosen: (CardShoot) -> Bool
    let choose: (UInt32) -> Void

    @Environment(\.looked) private var looked

    var body: some View {
        let midnight = CameraClock.calendar.startOfDay(for: shoots[0].start)
        // A shoot that runs past midnight makes the line longer.
        let hours = max(24, ((shoots.last!.end.timeIntervalSince(midnight)) / 3600).rounded(.up))
        VStack(spacing: 4) {
            GeometryReader { space in
                Canvas { context, size in
                    let width = size.width / (hours * 6)
                    context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(looked[.raised]))
                    let counts = shoots.map { shoot in
                        Dictionary(grouping: shoot.shots) { Int($0.taken.timeIntervalSince(midnight) / 600) }.mapValues(\.count)
                    }
                    let highest = counts.flatMap(\.values).max() ?? 1
                    for (shoot, bars) in zip(shoots, counts) {
                        for (slot, count) in bars {
                            // The root keeps a single photo visible next to a long burst.
                            let height = max(4, size.height * (Double(count) / Double(highest)).squareRoot())
                            context.fill(Path(CGRect(x: Double(slot) * width, y: size.height - height, width: max(width - 1, 2), height: height)),
                                         with: .color(looked[isChosen(shoot) ? .mark : .line]))
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { place in
                    let time = midnight.addingTimeInterval(place.x / space.size.width * hours * 3600)
                    let nearest = shoots.min { distance($0, time) < distance($1, time) }
                    if let nearest { choose(nearest.id) }
                }
            }
            .frame(height: 40)
            GeometryReader { space in
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    Text(ClockText.time(midnight.addingTimeInterval(Double(hour) * 3600)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .offset(x: space.size.width * Double(hour) / hours)
                }
            }
            .frame(height: 16)
        }
        .accessibilityHidden(true)
    }

    private func distance(_ shoot: CardShoot, _ time: Date) -> TimeInterval {
        max(shoot.start.timeIntervalSince(time), time.timeIntervalSince(shoot.end), 0)
    }
}

/// How long a break must be to start a new shoot. Changes by scrolling, by dragging or with
/// the left and right arrows.
private struct PauseControl: View {
    @ObservedObject var importer: ImportModel
    /// Told where the slider is. Only there does scrolling change it.
    let place: (CGRect) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("New shoot after a break of") { Text(title).monospacedDigit() }
            Slider(value: Binding { Double(importer.pauseIndex) } set: { importer.setPause(Int($0.rounded())) },
                   in: 0...Double(ImportModel.pauses.count - 1), step: 1) { Text("Break that starts a new shoot") }
                .labelsHidden()
                .accessibilityValue(title)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place($0) }
        }
    }

    private var title: String {
        ImportModel.pauses[importer.pauseIndex].map(ClockText.length) ?? loc("By Day Only")
    }
}

/// One photo. A click selects it, a double-click shows it large, and the check in its corner
/// says whether it is imported.
private struct ShotPicture: View, Equatable {
    @ObservedObject var importer: ImportModel
    let shot: CardShot
    let shoot: CardShoot
    /// Whether its shoot will be imported.
    let isChosen: Bool
    let isSelected: Bool
    /// How many photos the check and the menu act on.
    let together: Int
    let stars: Int
    let select: () -> Void
    let view: () -> Void
    let toggle: () -> Void

    @ViewState private var picture: CGImage?

    /// Selecting one photo must not draw the others again. What the actions need, they read when they run.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.shot == b.shot && a.shoot == b.shoot && a.isChosen == b.isChosen && a.isSelected == b.isSelected && a.together == b.together && a.stars == b.stars
    }

    var body: some View {
        let isOut = importer.choices.excluded.contains(shot.id), isIn = isChosen && !isOut
        let isOnMac = importer.isOnMac(shot)
        let isCopying = importer.phase == .copying
        let change = together > 1 ? (isIn ? loc("Leave \(together) Photos Out") : loc("Include \(together) Photos")) : isIn ? loc("Leave Photo Out") : loc("Include Photo")
        ZStack {
            Theme.raised
            if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit().opacity(isOut ? 0.3 : 1) }
        }
        .frame(width: 90, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: Theme.notch))
        .overlay { if isSelected { RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(Color.accentColor, lineWidth: 3) } }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 4) {
                if shot.isMovie { Image(systemName: "video.fill") }
                if isOnMac { Image(systemName: "internaldrive.fill").help("On this Mac") }
                if stars > 0 { HStack(spacing: 2) { Text(stars.formatted()); Image(systemName: "star.fill") } }
            }
            .font(.system(size: 10))
            // The same height for all, whatever they show.
            .frame(height: 12)
            .padding(4)
            .background { if shot.isMovie || isOnMac || stars > 0 { Capsule().fill(.regularMaterial) } }
            .padding(4)
        }
        .contentShape(Rectangle())
        // At the same time, so that selecting does not wait for a second click.
        .simultaneousGesture(TapGesture().onEnded(select))
        .simultaneousGesture(TapGesture(count: 2).onEnded(view))
        .overlay(alignment: .bottomTrailing) {
            if importer.canChoose(shot, in: shoot) || isOut {
                Button(action: toggle) {
                    Image(systemName: isIn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, isIn ? Color.accentColor : .white)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isCopying)
                .help(isIn ? loc("Leave out (Space)") : loc("Include (Space)"))
            }
        }
        .help("\(shot.name), \(ClockText.time(shot.taken))\(isOnMac ? loc(", on this Mac") : "")")
        .accessibilityElement()
        .accessibilityLabel(shot.name)
        .accessibilityValue((isOut ? loc("Left out") : isOnMac ? loc("On this Mac") : isChosen ? loc("Included") : loc("In a shoot that is not chosen"))
            + (stars > 0 ? ", \(count(stars, "star"))" : ""))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityAction(named: "View Large", view)
        .accessibilityAction(named: change, toggle)
        .contextMenu {
            Button("View Large", action: view)
            if shot.id != shoot.id { Button("Start New Shoot Here") { importer.startShoot(at: shot) }.disabled(isCopying) }
            Button(change, action: toggle).disabled(isCopying)
        }
        .task(id: shot.id) { picture = await importer.thumbnail(of: shot) }
    }
}

/// Opens the import from the toolbar. The badge counts new photos, or those still to copy.
struct ImportButton: View {
    @ObservedObject var importer: ImportModel
    @Environment(\.keys) private var keys

    var body: some View {
        let isCopying = importer.phase == .copying
        let waiting = isCopying ? importer.progress.allFiles - importer.progress.files : importer.suggestedCount + importer.unlistedRaws
        let raws = importer.unlistedRaws
        let left = importer.progress.secondsLeft.map { ". " + ClockText.wait($0) } ?? ""
        let symbol = importer.needsLook ? "exclamationmark.triangle" : "square.and.arrow.down"
        let button = Button("Import Photos", systemImage: symbol) { importer.isOpen = true }
            .help(isCopying && !importer.needsLook ? loc("Importing, \(count(waiting, "file")) to go\(left)")
                : keys.tip(importer.needsLook ? loc("Some photos were not copied. Click to see why")
                    : raws > 0 && raws == waiting ? loc("Import \(count(raws, "RAW file")) that are only on the card")
                    : waiting > 0 ? loc("Import \(count(waiting, "new photo"))") : loc("Import photos from the camera or a card"), .importPhotos))
        if #available(macOS 26, *) { button.badge(waiting) } else { button }
    }
}

/// Photos on the card that need the trial or the full version. They are said to be there, so that nobody erases them.
private struct LockedPhotos: View {
    @ObservedObject var importer: ImportModel
    let isAll: Bool
    @Environment(\.openWindow) private var openWindow

    private var isBefore: Bool { importer.limit(importer.source?.isDemo == true) == .distantPast }
    private var title: String { loc("\(count(importer.lockedCount, isAll ? "photo" : "more photo")) on \(importer.sourceName)") }
    private var text: String {
        isBefore ? loc("They are not on this Mac. Start your free trial to import them.")
            : loc("Taken after your free trial, and not on this Mac. Unlock Clickstop to import them, or copy them in Finder.")
    }
    private var button: some View { Button(isBefore ? loc("Free Trial\u{2026}") : loc("Unlock\u{2026}")) { openWindow(id: Purchases.window) } }

    var body: some View {
        if isAll {
            ContentUnavailableView { Label(title, systemImage: "lock") } description: { Text(text) } actions: { button }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "lock").foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium).monospacedDigit()
                    Text(text).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                button
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .background(Theme.panel)
        }
    }
}

/// Offers the import in the New Shoot sheet, where the app opens.
struct ImportRow: View {
    @ObservedObject var importer: ImportModel
    let close: () -> Void

    var body: some View {
        let waiting = importer.suggestedCount
        if waiting > 0 {
            Section {
                LabeledContent {
                    Button("Import…") { close(); importer.isOpen = true }
                } label: {
                    Text(loc("\(count(waiting, "new photo")) on \(importer.sourceName)")).monospacedDigit()
                    Text("Sort them into shoots by day and time.")
                }
            }
        }
    }
}

// MARK: Words

/// - Parameter word: in English, for one. The translations have "1 photo" and "%@ photos" for each word that is used here.
private func count(_ number: Int, _ word: String) -> String { number == 1 ? loc(key: "1 \(word)") : loc(key: "%@ \(word)s", number.formatted()) }

private func contents(_ shots: [CardShot]) -> String {
    let movies = shots.filter(\.isMovie).count
    if movies == 0 { return count(shots.count, "photo") }
    return movies == shots.count ? count(movies, "movie") : "\(count(shots.count - movies, "photo")), \(count(movies, "movie"))"
}

private func size(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file)) }

/// Times as the camera's clock shows them, in the form this Mac is set to.
private enum ClockText {
    static func day(_ date: Date) -> String { text(date, .init(date: .complete)) }
    static func time(_ date: Date) -> String { text(date, .init(time: .shortened)) }
    static func range(_ start: Date, _ end: Date) -> String {
        time(start) == time(end) ? time(start) : loc("\(time(start)) to \(time(end))")
    }

    private static func text(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = CameraClock.zone
        return date.formatted(style)
    }

    static func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours == 0 { return loc("\(rest) min") }
        return rest == 0 ? "\(hours) h" : loc("\(hours) h \(rest) min")
    }

    static func wait(_ seconds: TimeInterval) -> String {
        seconds < 60 ? loc("Less than a minute left") : loc("About \(length(seconds)) left")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

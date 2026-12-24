import AppKit
import CanonPTP
import Ingest
import Shoots
import SwiftUI

/// Shows the memory card as days and shoots. Each shoot takes a name, and the right side
/// shows which folders the import will make.
struct ImportView: View {
    @ObservedObject var importer: ImportModel
    @ObservedObject private var lightroom: LightroomLink
    let input: InputMonitor

    @ViewState private var active: UInt32?
    @ViewState private var pauseFrame = CGRect.zero
    @FocusState private var naming: UInt32?

    init(importer: ImportModel, input: InputMonitor) {
        self.importer = importer
        self.input = input
        lightroom = importer.lightroom
    }

    private var isCopying: Bool { importer.phase == .copying }

    var body: some View {
        card
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inspector(isPresented: .constant(true)) { plan.inspectorColumnWidth(min: 320, ideal: 360, max: 460) }
            .navigationTitle("Import")
            .navigationSubtitle(overview)
            .toolbar { toolbar }
            .onAppear(perform: listen)
            .onChange(of: importer.shoots.map(\.id)) { _, ids in
                if active.map({ !ids.contains($0) }) ?? true { active = importer.shoots.last(where: importer.isChosen)?.id ?? ids.last }
            }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button("Close", systemImage: "xmark") { importer.isOpen = false }
                .help(isCopying ? "Go back to shooting while the import goes on (Esc)" : "Go back to shooting (Esc)")
        }
        ToolbarItem(placement: .primaryAction) {
            if isCopying {
                Button("Stop", action: importer.stop).help("Stop after the photo that is being copied (⌘.)")
            } else {
                Button(importLabel, action: importer.start)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    // While a name is typed, Return goes to the next name, and the menu's ⌘↩ still imports.
                    .keyboardShortcut(naming == nil ? .defaultAction : nil)
                    .disabled(!importer.canStart)
            }
        }
    }

    // MARK: The card

    private var overview: String {
        guard !importer.shoots.isEmpty else { return importer.cameraName }
        let all = importer.shoots.reduce(0) { $0 + $1.shots.count }
        let new = importer.suggestedCount
        return "\(importer.cameraName): \(new == 0 ? "nothing new" : "\(new.formatted()) new"), \(all.formatted()) on the card"
    }

    @ViewBuilder private var card: some View {
        switch importer.phase {
        case .noCamera where importer.shoots.isEmpty:
            ContentUnavailableView("No Camera", systemImage: "camera", description: Text("Connect the camera by USB and turn it on. Its photos appear here by themselves."))
        case .reading:
            ProgressView("Reading the card")
        case .failed(let reason):
            ContentUnavailableView {
                Label("The Card Could Not Be Read", systemImage: "exclamationmark.triangle")
            } description: {
                Text(reason)
            } actions: {
                Button("Try Again", action: importer.read)
            }
        default:
            if importer.shoots.isEmpty {
                ContentUnavailableView("No Photos on the Card", systemImage: "photo.on.rectangle", description: Text("Photos you take now go to your current shoot."))
            } else {
                days
            }
        }
    }

    private var days: some View {
        let groups = Dictionary(grouping: importer.shoots, by: \.day)
        return ScrollViewReader { reader in
            ScrollView {
                // The newest day is the one people come for.
                LazyVStack(alignment: .leading, spacing: 36) {
                    ForEach(groups.keys.sorted(by: >), id: \.self) { day in section(day, groups[day]!) }
                }
                .padding(24)
            }
            .onChange(of: active) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo(id) } }
            }
        }
    }

    private func section(_ day: String, _ shoots: [CardShoot]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Text(ClockText.day(shoots[0].start)).font(Theme.display(24)).accessibilityAddTraits(.isHeader)
                Spacer()
                let parts = importer.partCount(of: day)
                if parts > 1 {
                    Picker("Folders for this day", selection: Binding { importer.isWhole(day) } set: { importer.setWhole(day, $0) }) {
                        Text("\(parts) Shoots").tag(false)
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
            DayLine(shoots: shoots, isChosen: importer.isChosen) { active = $0 }
            ForEach(Array(shoots.enumerated()), id: \.element.id) { index, shoot in
                if index > 0 { rest(before: shoot, after: shoots[index - 1]) }
                row(shoot).id(shoot.id)
            }
        }
    }

    private func rest(before shoot: CardShoot, after previous: CardShoot) -> some View {
        HStack(spacing: 12) {
            Text("\(ClockText.length(shoot.start.timeIntervalSince(previous.end))) without photos").foregroundStyle(.secondary)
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
                Toggle("Import this shoot", isOn: Binding { isChosen } set: { _ in active = shoot.id; importer.toggle(shoot) })
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .frame(width: 44, height: 44)
                TextField("Shoot name", text: name(of: shoot), prompt: Text(importer.suggestedName(of: shoot)))
                    .textFieldStyle(.roundedBorder)
                    .focused($naming, equals: shoot.id)
                    .onSubmit { nameNext(after: shoot) }
                    .onExitCommand { naming = nil }
                    .frame(maxWidth: 340)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ClockText.range(shoot.start, shoot.end)).fontWeight(.semibold)
                    Text(note(on: shoot)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .monospacedDigit()
                .padding(.leading, 8)
                Spacer(minLength: 0)
                let known = importer.existingNames(on: shoot.day)
                if !known.isEmpty {
                    Menu("Add to Existing Shoot", systemImage: "folder.badge.plus") {
                        ForEach(known, id: \.self) { title in Button(title) { importer.names[shoot.id] = title } }
                    }
                    .labelStyle(.iconOnly)
                    .fixedSize()
                    .help("Add these photos to a shoot from this day that is already on the Mac")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) {
                    ForEach(shoot.shots) { ShotPicture(importer: importer, shot: $0, isFirst: $0.id == shoot.id) }
                }
            }
            .frame(height: 60)
            .padding(.leading, 52)
            // Only the photos step back, so that the checkbox and the name stay easy to read.
            .opacity(isChosen || active == shoot.id ? 1 : 0.5)
        }
        .controlSize(.large)
        .disabled(isCopying)
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
        .overlay {
            if active == shoot.id { RoundedRectangle(cornerRadius: Theme.panelCorner).strokeBorder(Theme.line, lineWidth: 1) }
        }
        .contentShape(Rectangle())
        .onTapGesture { active = shoot.id }
        .onChange(of: naming) { _, id in if id == shoot.id { active = id } }
    }

    private func name(of shoot: CardShoot) -> Binding<String> {
        Binding { importer.names[shoot.id] ?? "" } set: { importer.names[shoot.id] = $0 }
    }

    private func note(on shoot: CardShoot) -> String {
        let kept = shoot.shots.filter { !importer.excluded.contains($0.id) }
        let all = count(shoot.shots.count, "photo")
        let photos = kept.count == shoot.shots.count ? all : "\(kept.count.formatted()) of \(all)"
        switch importer.advice[shoot.id] {
        case .copied: return "\(all), all copied before"
        case .partlyCopied(let done, _): return "\(done.formatted()) of \(all) copied before"
        case .leftBehind: return "\(photos), not copied yet"
        default: return "\(photos), \(size(kept.reduce(0) { $0 + $1.size }))"
        }
    }

    // MARK: What will happen

    private var plan: some View {
        Form {
            status
            Section("Shoots") {
                PauseControl(importer: importer)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pauseFrame = $0 }
                    .disabled(isCopying)
            }
            Section {
                LabeledContent {
                    Button("Change…", action: importer.chooseRoot)
                } label: {
                    Text((importer.options.root.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                }
                ForEach(importer.chosenShoots) { shoot in
                    LabeledContent {
                        Text(importer.count(in: shoot).formatted()).monospacedDigit()
                    } label: {
                        Label(importer.target(of: shoot).folderTitle, systemImage: "folder").lineLimit(2)
                    }
                }
                if importer.chosenShoots.isEmpty { Text("Select a shoot to see its folder.").foregroundStyle(.secondary) }
            } header: {
                Text("Folders on This Mac")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if importer.chosenCount > 0 { Text("\(size(importer.chosenBytes)) to copy. The photos stay on the card.") }
                    if importer.movies > 0 { Text("\(count(importer.movies, "movie")) on the card cannot be imported yet.") }
                    if importer.isDiskTooFull, importer.chosenCount > 0 {
                        Label("There is not enough room on this disk. Choose another folder or fewer shoots.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Theme.alert)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(isCopying)
            Section {
                Toggle("Send to Lightroom Classic", isOn: $importer.options.sendsToLightroom).disabled(!lightroom.isInstalled)
                Toggle("Keep RAW and JPEG in separate folders", isOn: $importer.options.separatesRaw)
            }
            .disabled(isCopying)
        }
        .formStyle(.grouped)
    }

    /// How far the import is, and then what it did.
    @ViewBuilder private var status: some View {
        if isCopying {
            Section("Importing") {
                ProgressView(value: Double(importer.progress.bytes), total: Double(max(importer.progress.allBytes, 1))) {
                    Text("\(importer.progress.files.formatted()) of \(importer.progress.allFiles.formatted()) files")
                } currentValueLabel: {
                    Text(importer.progress.secondsLeft.map(ClockText.wait) ?? " ")
                }
                .monospacedDigit()
            }
        } else if let summary = importer.summary {
            Section("Last Import") { result(summary) }
        }
    }

    private var importLabel: String {
        let photos = importer.chosenCount
        return photos == 0 ? "Import" : "Import \(count(photos, "Photo"))"
    }

    @ViewBuilder private func result(_ summary: ImportModel.Summary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.left > 0 ? "Stopped after \(count(summary.photos, "photo"))" : "\(count(summary.photos, "photo")) imported")
                .fontWeight(.semibold)
            if summary.left > 0 {
                Text("\(count(summary.left, "file")) not copied yet. They are still on the card.").foregroundStyle(.secondary)
            }
        }
        ForEach(Array(summary.problems.prefix(3).enumerated()), id: \.offset) { _, problem in
            Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
        }
        if summary.problems.count > 3 { Text("And \(summary.problems.count - 3) more problems.").foregroundStyle(Theme.alert) }
        if !summary.folders.isEmpty { Button("Show in Finder", action: importer.showInFinder) }
    }

    // MARK: Keys and scrolling

    private func listen() {
        active = active ?? importer.shoots.last(where: importer.isChosen)?.id
        input.wantsScroll = { pauseFrame.contains($0) && !isCopying }
        input.onScroll = { steps, _ in
            importer.setPause(importer.pauseIndex + steps)
            return true
        }
        input.onKey = press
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
    }

    private func press(_ event: NSEvent) -> Bool {
        let shoots = order
        let index = shoots.firstIndex { $0.id == active }
        switch event.keyCode {
        case 53: importer.isOpen = false // escape
        case 125: active = shoots[safe: index.map { $0 + 1 } ?? 0]?.id ?? active // down
        case 126: active = shoots[safe: index.map { $0 - 1 } ?? 0]?.id ?? active // up
        case 123: importer.setPause(importer.pauseIndex - 1) // left
        case 124: importer.setPause(importer.pauseIndex + 1) // right
        case 49: if !event.isARepeat, let index { importer.toggle(shoots[index]) } // space
        default:
            let key = event.charactersIgnoringModifiers?.uppercased()
            if key == "N", active != nil { naming = active; return true }
            guard let index, key == "D" else { return false }
            let day = shoots[index].day
            if !event.isARepeat, importer.partCount(of: day) > 1 { importer.setWhole(day, !importer.isWhole(day)) }
        }
        return true
    }
}

// MARK: Parts

/// A day from midnight to midnight, with a bar for every ten minutes that has photos. The
/// empty stretches are the reason for each suggestion.
private struct DayLine: View {
    let shoots: [CardShoot]
    let isChosen: (CardShoot) -> Bool
    let choose: (UInt32) -> Void

    var body: some View {
        let midnight = CameraClock.calendar.startOfDay(for: shoots[0].start)
        // A shoot that runs past midnight makes the line longer.
        let hours = max(24, ((shoots.last!.end.timeIntervalSince(midnight)) / 3600).rounded(.up))
        VStack(spacing: 4) {
            GeometryReader { space in
                Canvas { context, size in
                    let width = size.width / (hours * 6)
                    context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(Theme.raised))
                    let counts = shoots.map { shoot in
                        Dictionary(grouping: shoot.shots) { Int($0.taken.timeIntervalSince(midnight) / 600) }.mapValues(\.count)
                    }
                    let highest = counts.flatMap(\.values).max() ?? 1
                    for (shoot, bars) in zip(shoots, counts) {
                        for (slot, count) in bars {
                            // The root keeps a single photo visible next to a long burst.
                            let height = max(4, size.height * (Double(count) / Double(highest)).squareRoot())
                            context.fill(Path(CGRect(x: Double(slot) * width, y: size.height - height, width: max(width - 1, 2), height: height)),
                                         with: .color(isChosen(shoot) ? Theme.accent : Theme.line))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("New shoot after a break of") { Text(title).monospacedDigit() }
            Slider(value: Binding { Double(importer.pauseIndex) } set: { importer.setPause(Int($0.rounded())) },
                   in: 0...Double(ImportModel.pauses.count - 1), step: 1) { Text("Break that starts a new shoot") }
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityValue(title)
        }
        .contentShape(Rectangle())
    }

    private var title: String {
        ImportModel.pauses[importer.pauseIndex].map(ClockText.length) ?? "By Day Only"
    }
}

/// One photo. A click leaves it out, and another takes it back in.
private struct ShotPicture: View {
    @ObservedObject var importer: ImportModel
    let shot: CardShot
    let isFirst: Bool

    @ViewState private var picture: CGImage?

    var body: some View {
        let isOut = importer.excluded.contains(shot.id)
        Button { importer.toggle(shot) } label: {
            ZStack {
                Theme.raised
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit() }
            }
            .opacity(isOut ? 0.25 : 1)
            .frame(width: 90, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: Theme.notch))
            .overlay(alignment: .bottomTrailing) {
                if isOut || importer.wasCopied(shot) {
                    Image(systemName: isOut ? "xmark" : "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 18, height: 18)
                        .background(.regularMaterial, in: Circle())
                        .padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(shot.name), \(ClockText.time(shot.taken))")
        .accessibilityLabel(shot.name)
        .accessibilityValue(isOut ? "Left out" : "Included")
        .contextMenu {
            if !isFirst { Button("Start New Shoot Here") { importer.startShoot(at: shot) } }
            Button(isOut ? "Include Photo" : "Leave Photo Out") { importer.toggle(shot) }
        }
        .task(id: shot.id) { picture = await importer.thumbnail(of: shot) }
    }
}

/// Opens the import from the toolbar. The badge counts new photos, or those still to copy.
struct ImportButton: View {
    @ObservedObject var importer: ImportModel

    var body: some View {
        let isCopying = importer.phase == .copying
        let waiting = isCopying ? importer.progress.allFiles - importer.progress.files : importer.suggestedCount
        let symbol = importer.needsLook ? "exclamationmark.triangle" : "square.and.arrow.down"
        let button = Button("Import from Camera", systemImage: symbol) { importer.isOpen = true }
            .help(importer.needsLook ? "Some photos were not copied. Click to see why (⇧⌘I)" : isCopying ? "Importing, \(count(waiting, "file")) left"
                : waiting > 0 ? "Import \(count(waiting, "new photo")) from the camera (⇧⌘I)" : "Import photos from the camera (⇧⌘I)")
        if #available(macOS 26, *) { button.badge(waiting) } else { button }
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
                    Text("\(count(waiting, "new photo")) on the card").monospacedDigit()
                    Text("Sort them into shoots by day and time.")
                }
            }
        }
    }
}

// MARK: Words

private func count(_ number: Int, _ word: String) -> String { "\(number.formatted()) \(word)\(number == 1 ? "" : "s")" }

private func size(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file)) }

/// Times as the camera's clock shows them, in the form this Mac is set to.
private enum ClockText {
    static func day(_ date: Date) -> String { text(date, .init(date: .complete)) }
    static func time(_ date: Date) -> String { text(date, .init(time: .shortened)) }
    static func range(_ start: Date, _ end: Date) -> String {
        time(start) == time(end) ? time(start) : "\(time(start)) to \(time(end))"
    }

    private static func text(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = CameraClock.zone
        return date.formatted(style)
    }

    static func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    static func wait(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "Less than a minute left" : "About \(length(seconds)) left"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

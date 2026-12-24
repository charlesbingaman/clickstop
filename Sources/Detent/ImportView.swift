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
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                heading.padding(.horizontal, 32).padding(.top, 56).padding(.bottom, 20)
                card
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(spacing: 0) {
                ScrollView { plan.padding(.horizontal, 28).padding(.top, 56).padding(.bottom, 24) }
                    .scrollBounceBehavior(.basedOnSize)
                action.padding(.horizontal, 28).padding(.vertical, 20)
            }
            .frame(width: 400)
            .background(Theme.panel)
        }
        .font(Theme.text(15))
        .onAppear(perform: listen)
        .onChange(of: importer.shoots.map(\.id)) { _, ids in
            if active.map({ !ids.contains($0) }) ?? true { active = importer.shoots.last(where: importer.isChosen)?.id ?? ids.last }
        }
    }

    // MARK: The card

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Import from \(importer.cameraName)").font(Theme.display(36)).lineLimit(1).minimumScaleFactor(0.7)
            Text(overview).foregroundStyle(Theme.soft).monospacedDigit()
        }
    }

    private var overview: String {
        guard !importer.shoots.isEmpty else { return "Photos stay on the card and are copied to this Mac." }
        let all = importer.shoots.reduce(0) { $0 + $1.shots.count }
        let new = importer.suggestedCount
        var text = new == 0 ? "Nothing new" : "\(count(new, "new photo"))"
        text += ", \(all.formatted()) on the card."
        if importer.movies > 0 { text += " \(count(importer.movies, "movie")) cannot be imported yet." }
        return text
    }

    @ViewBuilder private var card: some View {
        switch importer.phase {
        case .noCamera where importer.shoots.isEmpty:
            message("Connect the camera by USB and turn it on.", detail: "Its photos appear here by themselves.")
        case .reading:
            VStack(spacing: 14) { ProgressView(); Text("Reading the card").foregroundStyle(Theme.soft) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            VStack(spacing: 20) {
                message("The card could not be read.", detail: reason).frame(maxHeight: 90)
                Button("Try again", action: importer.read).buttonStyle(SmallButton())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            if importer.shoots.isEmpty {
                message("There are no photos on the card.", detail: "Photos you take now go to your current shoot.")
            } else {
                days
            }
        }
    }

    private func message(_ title: String, detail: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(Theme.text(20, .medium))
            Text(detail).foregroundStyle(Theme.soft).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var days: some View {
        let groups = Dictionary(grouping: importer.shoots, by: \.day)
        return ScrollViewReader { reader in
            ScrollView {
                // The newest day is the one people come for.
                LazyVStack(alignment: .leading, spacing: 36) {
                    ForEach(groups.keys.sorted(by: >), id: \.self) { day in section(day, groups[day]!) }
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 32)
            }
            .onChange(of: active) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo(id) } }
            }
        }
    }

    private func section(_ day: String, _ shoots: [CardShoot]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Text(ClockText.day(shoots[0].start)).font(Theme.display(24))
                Spacer()
                let parts = importer.partCount(of: day)
                if parts > 1 {
                    HStack(spacing: 4) {
                        choice("\(parts) shoots", isOn: !importer.isWhole(day)) { importer.setWhole(day, false) }
                        choice("One for the day", isOn: importer.isWhole(day)) { importer.setWhole(day, true) }
                    }
                    .padding(3)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.control))
                    .disabled(isCopying)
                }
            }
            DayLine(shoots: shoots, isChosen: importer.isChosen) { active = $0 }
            ForEach(Array(shoots.enumerated()), id: \.element.id) { index, shoot in
                if index > 0 { rest(before: shoot, after: shoots[index - 1]) }
                row(shoot).id(shoot.id)
            }
        }
    }

    private func choice(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.text(15, isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Theme.ink : Theme.soft)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(isOn ? Theme.key : .clear, in: RoundedRectangle(cornerRadius: Theme.control))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func rest(before shoot: CardShoot, after previous: CardShoot) -> some View {
        HStack(spacing: 12) {
            Text("\(ClockText.length(shoot.start.timeIntervalSince(previous.end))) without photos").foregroundStyle(Theme.soft)
            Button("Join") { importer.join(shoot) }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.ink)
                .underline()
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .disabled(isCopying)
                .accessibilityLabel("Join with the shoot before")
        }
        .padding(.leading, 60)
    }

    private func row(_ shoot: CardShoot) -> some View {
        let isChosen = importer.isChosen(shoot)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { active = shoot.id; importer.toggle(shoot) } label: {
                    Image(systemName: isChosen ? "checkmark.square.fill" : "square")
                        .font(.system(size: 24))
                        .symbolRenderingMode(isChosen ? .palette : .monochrome)
                        .foregroundStyle(isChosen ? Theme.onAccent : Theme.line, Theme.accent)
                        .frame(width: 48, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Import this shoot")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                LargeField(title: "Shoot name", text: name(of: shoot), prompt: importer.suggestedName(of: shoot))
                    .focused($naming, equals: shoot.id)
                    .onSubmit { nameNext(after: shoot) }
                    .onExitCommand { naming = nil }
                    .frame(maxWidth: 380)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ClockText.range(shoot.start, shoot.end)).font(Theme.text(15, .semibold))
                    Text(note(on: shoot)).foregroundStyle(Theme.soft)
                }
                .lineLimit(1)
                .monospacedDigit()
                .padding(.leading, 8)
                Spacer(minLength: 0)
            }
            let known = importer.existingNames(on: shoot.day)
            if isChosen, !known.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Already there:").foregroundStyle(Theme.soft)
                        ForEach(known, id: \.self) { title in
                            Button("Add to \(title)") { importer.names[shoot.id] = title }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(Theme.key, in: RoundedRectangle(cornerRadius: Theme.control))
                        }
                    }
                }
                .padding(.leading, 56)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) {
                    ForEach(shoot.shots) { ShotPicture(importer: importer, shot: $0, isFirst: $0.id == shoot.id) }
                }
            }
            .frame(height: 60)
            .padding(.leading, 56)
        }
        .disabled(isCopying)
        .padding(12)
        .opacity(isChosen || active == shoot.id ? 1 : 0.6)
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
        let photos = count(shoot.shots.count, "photo")
        switch importer.advice[shoot.id] {
        case .copied: return "\(photos), all copied before"
        case .partlyCopied(let done, _): return "\(done.formatted()) of \(photos) copied before"
        case .leftBehind: return "\(photos), not copied yet"
        default: return "\(photos), \(size(shoot.size))"
        }
    }

    // MARK: What will happen

    private var plan: some View {
        VStack(alignment: .leading, spacing: 28) {
            PauseControl(importer: importer)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pauseFrame = $0 }
                .disabled(isCopying)
            VStack(alignment: .leading, spacing: 6) {
                Text("Folders on this Mac").font(Theme.text(17, .medium))
                HStack(spacing: 10) {
                    Image(systemName: "folder").frame(width: 22)
                    Text((importer.options.root.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Change", action: importer.chooseRoot).buttonStyle(SmallButton())
                }
                .foregroundStyle(Theme.soft)
                ForEach(importer.chosenShoots) { shoot in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "folder.fill").frame(width: 22)
                        Text(importer.target(of: shoot).folderTitle).font(Theme.text(15, .semibold)).lineLimit(2)
                        Spacer()
                        Text(importer.count(in: shoot).formatted()).foregroundStyle(Theme.soft).monospacedDigit()
                    }
                    .padding(.leading, 20)
                    .frame(minHeight: 36)
                }
                if importer.chosenShoots.isEmpty {
                    Text("Tick a shoot to see its folder.").foregroundStyle(Theme.soft).padding(.leading, 20).frame(minHeight: 36)
                }
            }
            VStack(spacing: 0) {
                Theme.key.frame(height: 1)
                toggle("Send to Lightroom Classic", isOn: $importer.options.sendsToLightroom).disabled(!lightroom.isInstalled)
                Theme.key.frame(height: 1)
                toggle("Keep RAW and JPEG in separate folders", isOn: $importer.options.separatesRaw)
                Theme.key.frame(height: 1)
            }
            .disabled(isCopying)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            Text(title)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { isOn.wrappedValue.toggle() }
                .accessibilityHidden(true)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }

    @ViewBuilder private var action: some View {
        if isCopying {
            VStack(alignment: .leading, spacing: 12) {
                ProgressView(value: Double(importer.progress.bytes), total: Double(max(importer.progress.allBytes, 1))).tint(Theme.accent)
                HStack {
                    Text("\(importer.progress.files.formatted()) of \(importer.progress.allFiles.formatted()) files")
                        .font(Theme.text(17, .semibold))
                    Spacer()
                    if let left = importer.progress.secondsLeft { Text(ClockText.wait(left)).foregroundStyle(Theme.soft) }
                }
                .monospacedDigit()
                HStack(spacing: 8) {
                    Button("Stop", action: importer.stop).buttonStyle(WideButton())
                    Button("Keep shooting") { importer.isOpen = false }.buttonStyle(WideButton())
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if let summary = importer.summary { result(summary) }
                if importer.isDiskTooFull, importer.chosenCount > 0 {
                    Text("There is not enough room on this disk. Choose another folder or fewer shoots.").foregroundStyle(Theme.alert)
                }
                Button(action: importer.start) {
                    VStack(spacing: 1) {
                        let photos = importer.chosenCount
                        Text(photos == 0 ? "Nothing chosen" : "Import \(count(photos, "photo"))").font(Theme.text(17, .semibold))
                        if photos > 0 { Text(size(importer.chosenBytes)).font(Theme.text(13)) }
                    }
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.control))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return)
                .disabled(!canStart)
                .opacity(canStart ? 1 : 0.4)
                .help("Command-Return")
                Button { importer.isOpen = false } label: {
                    HStack(spacing: 8) { Text("Close"); KeyCap(key: "Esc") }
                }
                .buttonStyle(WideButton())
            }
        }
    }

    private var canStart: Bool { importer.phase == .ready && importer.chosenCount > 0 && !importer.isDiskTooFull }

    @ViewBuilder private func result(_ summary: ImportModel.Summary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(summary.left > 0 ? "Stopped after \(count(summary.photos, "photo"))" : "\(count(summary.photos, "photo")) imported")
                .font(Theme.text(17, .semibold))
            if summary.left > 0 {
                Text("\(count(summary.left, "file")) not copied yet. They are still on the card.").foregroundStyle(Theme.soft)
            }
            ForEach(Array(summary.problems.prefix(3).enumerated()), id: \.offset) { Text($1).foregroundStyle(Theme.alert) }
            if summary.problems.count > 3 { Text("And \(summary.problems.count - 3) more problems.").foregroundStyle(Theme.alert) }
            if !summary.folders.isEmpty { Button("Show in Finder", action: importer.showInFinder).buttonStyle(WideButton()) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 8)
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
        case 36: naming = active // return
        default:
            guard let index, event.charactersIgnoringModifiers?.uppercased() == "D" else { return false }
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
                    context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(Theme.key))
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
                        .font(Theme.text(12))
                        .foregroundStyle(Theme.faint)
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

/// How long a break must be to start a new shoot. Changes by scrolling, dragging, tapping a
/// notch or with the left and right arrows.
private struct PauseControl: View {
    @ObservedObject var importer: ImportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Start a new shoot after a break of").font(Theme.text(17, .medium))
            Text(title).font(Theme.display(32)).monospacedDigit()
            GeometryReader { space in
                let step = space.size.width / CGFloat(ImportModel.pauses.count)
                HStack(spacing: 0) {
                    ForEach(ImportModel.pauses.indices, id: \.self) { index in
                        let isOn = index == importer.pauseIndex
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(isOn ? Theme.accent : Theme.line)
                            .frame(width: isOn ? 5 : 2, height: isOn ? 32 : 18)
                            .frame(width: step, height: 44)
                    }
                }
                .background(Theme.ground, in: RoundedRectangle(cornerRadius: Theme.control))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { importer.setPause(Int($0.location.x / step)) })
            }
            .frame(height: 44)
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("Break that starts a new shoot")
        .accessibilityValue(title)
        .accessibilityAdjustableAction { importer.setPause(importer.pauseIndex + ($0 == .increment ? 1 : -1)) }
    }

    private var title: String {
        ImportModel.pauses[importer.pauseIndex].map(ClockText.length) ?? "By day only"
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
                        .background(Theme.glass, in: RoundedRectangle(cornerRadius: Theme.notch))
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
            if !isFirst { Button("Start a new shoot here") { importer.startShoot(at: shot) } }
            Button(isOut ? "Include this photo" : "Leave this photo out") { importer.toggle(shot) }
        }
        .task(id: shot.id) { picture = await importer.thumbnail(of: shot) }
    }
}

/// Opens the import from the shooting screen, and shows how far it is when it runs behind it.
struct ImportButton: View {
    @ObservedObject var importer: ImportModel

    var body: some View {
        let isCopying = importer.phase == .copying
        let waiting = importer.suggestedCount
        Button { importer.isOpen = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 17))
                if isCopying {
                    Text("\(importer.progress.files) of \(importer.progress.allFiles)").monospacedDigit()
                } else if waiting > 0 {
                    Text("\(waiting) new").monospacedDigit()
                }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(waiting > 0 || isCopying ? Theme.ink : Theme.soft)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Import photos from the camera (Shift-Command-I)")
        .accessibilityLabel("Import from the camera")
    }
}

/// Offers the import on the New shoot screen, where the app opens.
struct ImportRow: View {
    @ObservedObject var importer: ImportModel

    var body: some View {
        let waiting = importer.suggestedCount
        if waiting > 0 {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(count(waiting, "new photo")) on the card").font(Theme.text(17, .medium)).monospacedDigit()
                    Text("Sort them into shoots by day and time.").foregroundStyle(Theme.soft)
                }
                Spacer()
                Button("Import") { importer.isOpen = true }.buttonStyle(SmallButton())
            }
            .padding(16)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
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

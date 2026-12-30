import Assist
import Cameras
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Something that was noticed, in words, and what can be done about it.
struct NoteRow: View {
    let note: OnSet.Note
    @ObservedObject var onSet: OnSet
    /// The photo it is shown beside. Nil in the panel, where no photo has to be open.
    var photo: URL?
    /// The panel gives way to what a button shows.
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(note.words).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: note.symbol).foregroundStyle(note.isAlert ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(.secondary))
            }
            if hasButtons {
                // Below each other where the column is narrow.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { buttons }
                    VStack(alignment: .leading, spacing: 8) { buttons }
                }
            }
        }
    }

    private var hasButtons: Bool {
        switch note.kind {
        case .set: note.isAlert
        case .group: note.isAlert || onSet.cast != nil
        case .flaws: note.isAlert || !note.areas.isEmpty
        }
    }

    /// Nil if the photo is on show already and has no single place to point at.
    private var showTitle: String? {
        if note.kind == .flaws { return note.areas.count > 1 ? loc("Go Through Them") : loc("Show Where") }
        if !note.areas.isEmpty { return loc("Show Where") }
        return photo == nil ? loc("Open Photo") : nil
    }

    @ViewBuilder private var buttons: some View {
        if let showTitle {
            Button(showTitle) {
                onSet.show(note.kind)
                close()
            }
        }
        if note.kind == .set, note.isAlert {
            Button(onSet.isFlipped ? loc("Show Photo") : loc("Show Reference")) {
                onSet.flip()
                close()
            }
            .tip(loc("Go back and forth between the two"), .flipReference)
            Button("Use as Reference") { onSet.use(note.photo) }.help("Compare the next photos with this one")
        }
        if note.kind == .group, let cast = onSet.cast { FacesButton(cast: cast.people, photos: cast.photos, onSet: onSet) }
    }
}

/// At the foot of the column beside a photo, where nothing above it moves when it comes: what changed on the set, and the
/// way from flaw to flaw. It is not there while there is nothing to tell.
struct OnSetCard: View {
    @ObservedObject var onSet: OnSet
    let photo: URL
    /// Along the bottom of the window there is little height.
    var isRow = false

    var body: some View {
        let alerts = onSet.alerts(on: photo)
        if let stop = onSet.stop, onSet.stops.indices.contains(stop) {
            card { tour(stop) }
        } else if !alerts.isEmpty {
            card { ForEach(alerts) { NoteRow(note: $0, onSet: onSet, photo: photo) } }
        }
    }

    @ViewBuilder private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if isRow {
            ScrollView { ground(content) }.scrollIndicators(.never).frame(maxWidth: 280)
        } else {
            ground(content)
        }
    }

    private func ground<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .font(Theme.text(13))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
            .edged()
    }

    // MARK: From flaw to flaw

    private func tour(_ stop: Int) -> some View {
        let all = onSet.stops, flaw = all[stop]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                HStack(spacing: 2) {
                    Button("Previous", systemImage: "chevron.left") { onSet.go(to: stop - 1) }.help("Previous place (Left)")
                    Text(loc("\(stop + 1) of \(all.count)")).monospacedDigit().frame(minWidth: 54)
                    Button("Next", systemImage: "chevron.right") { onSet.go(to: stop + 1) }.help("Next place (Right)")
                }
                .labelStyle(.iconOnly)
                .disabled(all.count < 2)
                Spacer(minLength: 8)
                Button("Done", action: onSet.endTour).help("Back to the whole photo (Esc)")
            }
            // As high with one line as with two, so that the buttons stay under the pointer.
            Label(flaw.words, systemImage: flaw.symbol).lineLimit(2, reservesSpace: true)
            Button("Ignore This Spot", action: onSet.dismissStop).help("Take it off the list, also for the next photos of this set (Delete)")
        }
    }
}

// MARK: Faces of a group

private struct FacesButton: View {
    let cast: GroupCast
    let photos: [CullItem]
    let onSet: OnSet
    @ViewState private var isOpen = false

    var body: some View {
        Button("Faces") { isOpen.toggle() }
            .help("Everyone in every photo of the group")
            .matchedPopover(isPresented: $isOpen, arrowEdge: .leading) {
                if let desk = onSet.model?.desk { GroupFaces(cast: cast, photos: photos, desk: desk) { (isOpen, onSet.isOpen) = (false, false) } }
            }
    }
}

/// While culling: everyone of the photos taken in one go.
struct GroupFacesButton: View {
    @ObservedObject var desk: PhotoDesk
    let photo: URL
    @ViewState private var isOpen = false

    var body: some View {
        Button("Compare Faces of the Group", systemImage: "person.crop.rectangle.stack") { isOpen.toggle() }
            .help("Everyone in every photo of this group, side by side")
            .matchedPopover(isPresented: $isOpen, arrowEdge: .leading) {
                // The oldest on the left, whichever way the photos are sorted.
                let photos = desk.group(of: photo).sorted { ($0.record.date, $0.name) < ($1.record.date, $1.name) }
                GroupFaces(cast: GroupCast(photos.map { item in desk.checks[item.id].map { $0.faces.map(GroupCast.Face.init) } }), photos: photos, desk: desk) { isOpen = false }
            }
    }
}

/// Everyone in every photo: a row for each person, a column for each photo. Whoever looks away or blinks is dim.
struct GroupFaces: View {
    let cast: GroupCast
    let photos: [CullItem]
    let desk: PhotoDesk
    let close: () -> Void

    private static let side: CGFloat = 72

    var body: some View {
        // The newest are the ones to decide about, and more than eight do not fit.
        let columns = Array(photos.indices.suffix(8))
        VStack(alignment: .leading, spacing: 0) {
            faces(columns)
            Text("Outlined: the best of each person. Dimmed: eyes closed, or looking away.").font(Theme.text(11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).padding([.horizontal, .bottom], 16)
        }
        .frame(width: max(min(CGFloat(columns.count) * (Self.side + 6) + 32, 680), 250))
    }

    private func faces(_ columns: [Int]) -> some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Array(cast.people.enumerated()), id: \.offset) { _, person in
                    GridRow { ForEach(columns, id: \.self) { column in face(person, column) } }
                }
                GridRow {
                    ForEach(columns, id: \.self) { column in
                        VStack(spacing: 1) {
                            Text(OnSet.number(photos[column].name)).fontWeight(column == cast.best ? .semibold : .regular)
                            Text(loc("\(cast.people.count { $0.isGood[column] }) of \(cast.people.count)")).foregroundStyle(.secondary)
                        }
                        .font(Theme.text(11)).monospacedDigit()
                    }
                }
            }
            .padding(16)
        }
        .frame(height: min(CGFloat(cast.people.count) * (Self.side + 6) + 72, 560))
    }

    @ViewBuilder private func face(_ person: GroupCast.Person, _ column: Int) -> some View {
        let item = photos[column], isGood = person.isGood[column]
        if let index = person.faces[column], let check = desk.checks[item.id], check.faces.indices.contains(index) {
            Button {
                desk.show(item.id)
                close()
            } label: {
                FaceCrop(item: item, area: check.faces[index].area, turn: desk.marks.turn(of: item.id), loader: desk.loader)
                    .frame(width: Self.side, height: Self.side)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.control))
                    .opacity(isGood ? 1 : 0.4)
                    .overlay(alignment: .bottomTrailing) {
                        if !isGood { Image(systemName: "eye.slash.fill").font(.system(size: 11)).foregroundStyle(.white).padding(4).background(.black.opacity(0.6), in: Circle()).padding(4) }
                    }
                    .overlay { if person.best == column { RoundedRectangle(cornerRadius: Theme.control).strokeBorder(.tint, lineWidth: 3) } }
            }
            .buttonStyle(.keyed(.plain))
            .help("\(OnSet.number(item.name)): \(check.words(for: check.faces[index]))")
            .accessibilityLabel(loc("Person \(person.place), \(OnSet.number(item.name)), \(isGood ? loc("good") : loc("not good"))"))
        } else {
            RoundedRectangle(cornerRadius: Theme.control).fill(.quaternary).frame(width: Self.side, height: Self.side)
                .overlay { Image(systemName: "person.slash").foregroundStyle(.secondary) }
                .accessibilityLabel(loc("Person \(person.place) not found in \(OnSet.number(item.name))"))
        }
    }
}

/// A face, cut from the preview that is quick to open.
private struct FaceCrop: View {
    let item: CullItem
    let area: PhotoFacts.Area
    let turn: LiveTurn
    let loader: PhotoLoader

    @ViewState private var picture: Picture?

    var body: some View {
        ZStack {
            Theme.panel
            if let picture {
                let pixels = max(area.width * picture.size.width, area.height * picture.size.height) * 1.35
                let width = min(pixels / picture.size.width, 1), height = min(pixels / picture.size.height, 1)
                PictureCrop(picture: picture, area: CGRect(x: min(max(area.centerX - width / 2, 0), 1 - width), y: min(max(area.centerY - height / 2, 0), 1 - height), width: width, height: height), turn: turn)
            }
        }
        .task(id: item.id) { picture = await loader.load(item, .preview) }
    }
}

// MARK: The panel

/// The toolbar button. It says by itself that something changed on the set, and that the microphone is on and hears something.
struct OnSetButton: View {
    let model: ShootingModel
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl

    var body: some View {
        // Everything there is to look at. What it is stands on the photo, below the name of the shoot, and in the panel.
        let count = onSet.notes.count(where: \.isAlert) + (voice.needsHelp ? 1 : 0)
        let button = Button { onSet.isOpen.toggle() } label: {
            Label { Text("On Set") } icon: { icon }
        }
        .tip(loc("Watch the set, look for dust, follow a group, and voice control"), .onSet)
        .accessibilityValue(count > 0 ? loc("\(count) to look at") : voice.isOn ? loc("Listening") : "")
        .matchedPopover(isPresented: $onSet.isOpen, arrowEdge: .bottom) { OnSetPanel(model: model, onSet: onSet, voice: voice, marks: model.marks) }
        if #available(macOS 26, *) { button.badge(count) } else { button }
    }

    @ViewBuilder private var icon: some View {
        if voice.isOn {
            HStack(spacing: 5) {
                Image(systemName: "microphone.fill")
                SoundBars(meter: voice.meter, count: 4)
            }
        } else {
            Image(systemName: onSet.choices.isOn ? "binoculars.fill" : "binoculars")
        }
    }
}

/// What the toolbar button opens: what is watched during the shoot, and the microphone.
struct OnSetPanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl
    @ObservedObject var marks: MarkBook

    var body: some View {
        Form {
            if onSet.isLooking || !onSet.notes.isEmpty { news }
            Section {
                Toggle("Watch the set", isOn: $onSet.choices.watchesSet)
                if onSet.choices.watchesSet {
                    ReferenceRow(onSet: onSet, desk: model.desk)
                    LabeledContent("Watch for") {
                        HStack(spacing: 6) {
                            ForEach(SetCheck.Change.allCases, id: \.self) { change in
                                Toggle(change.title, isOn: Binding(get: { onSet.choices.watching.contains(change) }, set: { isOn in
                                    if isOn { onSet.choices.watching.insert(change) } else { onSet.choices.watching.remove(change) }
                                }))
                                .toggleStyle(.button)
                            }
                        }
                    }
                    Picker("Mention", selection: $onSet.choices.care) { ForEach(SetCheck.Care.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                }
            } footer: {
                Text("Compares each new photo with the approved one. People are left out.").formFooter()
            }
            Section {
                Toggle("Look for dust and hair in new photos", isOn: $onSet.choices.findsFlaws)
                Toggle("Follow everyone in group shots", isOn: $onSet.choices.followsGroups)
                Picker("Tell me", selection: $onSet.choices.signal) { ForEach(OnSet.Choices.Signal.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
            }
            VoiceSection(voice: voice)
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .frame(maxHeight: 720)
        .fixedSize(horizontal: false, vertical: true)
        // Why it stopped has been read then, and need not stand below the name of the shoot any longer.
        .onDisappear { if case .failed = voice.state { voice.stop() } }
    }

    private var news: some View {
        Section("Newest Photo") {
            ForEach(onSet.notes) { note in NoteRow(note: note, onSet: onSet) { onSet.isOpen = false } }
            if onSet.isLooking {
                Label { Text("Looking at it").foregroundStyle(.secondary) } icon: { ProgressView().controlSize(.small) }
            }
        }
    }
}

/// The photo that new ones are compared with.
private struct ReferenceRow: View {
    @ObservedObject var onSet: OnSet
    @ObservedObject var desk: PhotoDesk

    var body: some View {
        let reference = onSet.reference
        LabeledContent {
            HStack(spacing: 8) {
                Button(desk.current == nil ? loc("Use Newest") : loc("Use This Photo")) { onSet.useShown() }.disabled(desk.items.isEmpty)
                if onSet.chosen != nil { Button("Use Picks") { onSet.use(nil) }.help("Go back to the newest pick of the set") }
            }
        } label: {
            HStack(spacing: 10) {
                if let reference {
                    PhotoThumb(item: reference, loader: desk.loader).id(reference.id).frame(width: 66, height: 44).clipShape(RoundedRectangle(cornerRadius: Theme.notch))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(reference.map { OnSet.number($0.name) } ?? loc("No reference yet"))
                    Text(onSet.chosen != nil ? loc("Chosen by you") : reference != nil ? loc("Newest pick of this set") : loc("Pick a photo, or choose one")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct PhraseList: View {
    let name: String?

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(SpokenCommand.examples, id: \.title) { title, phrases in
                GridRow {
                    Text(title).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Text(phrases.enumerated().map { place, phrase in place == 0 && title == SpokenCommand.examples[0].title ? "\u{201C}\(name.map { "\($0), " } ?? "")\(phrase)\u{201D}" : "\u{201C}\(phrase)\u{201D}" }.joined(separator: ", ")).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
        }
        .font(Theme.text(12))
        .padding(.vertical, 4)
    }
}

extension SetCheck.Change {
    var title: String {
        switch self {
        case .camera: loc("Camera")
        case .light: loc("Light")
        case .color: loc("Color")
        case .things: loc("Props")
        }
    }
}

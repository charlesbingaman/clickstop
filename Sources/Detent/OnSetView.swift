import Assist
import Cameras
import Library
import LiveTools
import Shoots
import SwiftUI

/// One line under the picture that says how the newest photo compares, what to check, and what the microphone heard.
/// It lies beside the photo and never on it.
struct OnSetLine: View {
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl
    /// Where the flaws of the photo on show are kept.
    @ObservedObject private var flaws: FlawFinder

    static let height: CGFloat = 40

    init(onSet: OnSet, voice: VoiceControl) {
        (self.onSet, self.voice) = (onSet, voice)
        flaws = onSet.flaws
    }

    /// It keeps its place while something is watched, so that the live view does not jump with each photo.
    private var isNeeded: Bool { onSet.choices.isOn || !onSet.notes.isEmpty || voice.state != .off }

    var body: some View {
        if isNeeded { line.padding(.top, Theme.gap) }
    }

    private var line: some View {
        HStack(spacing: 14) {
            if let stop = onSet.stop, onSet.stops.indices.contains(stop) { tour(stop) } else { notes }
            Spacer(minLength: 0)
            if voice.state != .off { VoiceStatus(voice: voice).layoutPriority(-1) }
        }
        .font(Theme.text(13))
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: Self.height)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
        .edged(10)
    }

    // MARK: Notes

    @ViewBuilder private var notes: some View {
        if onSet.notes.isEmpty {
            if onSet.choices.isOn { Text(onSet.isLooking ? "Looking at the new photo" : waiting).foregroundStyle(Theme.soft) }
        } else {
            // With little room, the first and most urgent keeps its words.
            ViewThatFits(in: .horizontal) {
                row(isShort: false)
                row(isShort: true)
            }
        }
        if onSet.isLooking { ProgressView().controlSize(.small) }
    }

    private var waiting: String {
        onSet.choices.watchesSet && onSet.reference == nil ? "Pick a photo, and the next ones are compared with it" : "Watching the next photo"
    }

    private func row(isShort: Bool) -> some View {
        HStack(spacing: 14) {
            ForEach(Array(onSet.notes.enumerated()), id: \.element.id) { index, note in
                if index > 0 { Divider().frame(height: 20) }
                NoteButton(note: note, hasWords: !isShort || index == 0) { onSet.show(note.kind) }
                if note.kind == .set, note.isAlert, index == 0 {
                    Button(onSet.isFlipped ? "Show Photo" : "Show Reference", action: onSet.flip).help("Go back and forth between the two (\\)")
                    Button("Use as Reference") { onSet.use(note.photo) }.help("Compare the next photos with this one")
                }
                if note.kind == .group, let cast = onSet.cast { FacesButton(cast: cast.people, photos: cast.photos, onSet: onSet) }
            }
        }
        .controlSize(.regular)
    }

    // MARK: From flaw to flaw

    private func tour(_ stop: Int) -> some View {
        let all = onSet.stops, flaw = all[stop]
        return HStack(spacing: 14) {
            HStack(spacing: 2) {
                Button("Previous", systemImage: "chevron.left") { onSet.go(to: stop - 1) }.help("Previous place (Left)")
                Text("\(stop + 1) of \(all.count)").monospacedDigit().frame(minWidth: 54)
                Button("Next", systemImage: "chevron.right") { onSet.go(to: stop + 1) }.help("Next place (Right)")
            }
            .labelStyle(.iconOnly)
            .disabled(all.count < 2)
            Label(flaw.words, systemImage: flaw.symbol)
            Button("Ignore This Spot", action: onSet.dismissStop).help("Take it off the list, also for the next photos of this set (Delete)")
            Button("Done", action: onSet.endTour).help("Back to the whole photo (Esc)")
        }
    }
}

/// What was noticed, in words. A click shows the place.
private struct NoteButton: View {
    let note: OnSet.Note
    let hasWords: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: note.symbol).foregroundStyle(note.isAlert ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(Theme.soft))
                if hasWords { Text(note.words).foregroundStyle(note.isAlert ? Theme.ink : Theme.soft).truncationMode(.tail) }
            }
            .frame(height: OnSetLine.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(note.isAlert ? "\(note.words). Click to see it." : note.words)
        .accessibilityLabel(note.words)
    }
}

/// The microphone is on, and what it heard. Always visible while it listens.
private struct VoiceStatus: View {
    @ObservedObject var voice: VoiceControl

    var body: some View {
        HStack(spacing: 8) {
            Group {
                switch voice.state {
                case .failed(let reason): Text(reason).foregroundStyle(Theme.alert).help(reason)
                case .starting: Text("Turning on the microphone").foregroundStyle(Theme.soft)
                default:
                    if !voice.hearing.isEmpty {
                        Text("\u{201C}\(voice.hearing)\u{201D}")
                    } else if let answer = voice.answer {
                        Text(answer.words).foregroundStyle(answer.isDone ? Theme.ink : Theme.alert)
                    } else {
                        Text(voice.choices.needsName ? "Say \u{201C}\(voice.choices.ownName), next set\u{201D}" : "Say \u{201C}Next set\u{201D}").foregroundStyle(Theme.soft)
                    }
                }
            }
            .truncationMode(.head)
            Button(action: voice.toggle) {
                Image(systemName: voice.isOn ? "microphone.fill" : "microphone.slash").foregroundStyle(voice.isOn ? Theme.ink : Theme.alert)
                    .frame(width: OnSetLine.height, height: OnSetLine.height).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(voice.isOn ? "Stop listening (⇧⌘V)" : "Listen again (⇧⌘V)")
            .accessibilityLabel(voice.isOn ? "Stop listening" : "Listen again")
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
            .popover(isPresented: $isOpen, arrowEdge: .top) {
                if let desk = onSet.model?.desk { GroupFaces(cast: cast, photos: photos, desk: desk) { isOpen = false } }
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
            .popover(isPresented: $isOpen, arrowEdge: .leading) {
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
                // The line it opens from allows only one.
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true).padding([.horizontal, .bottom], 16)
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
                            Text("\(cast.people.count { $0.isGood[column] }) of \(cast.people.count)").foregroundStyle(.secondary)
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
            .buttonStyle(.plain)
            .help("\(OnSet.number(item.name)): \(check.words(for: check.faces[index]))")
            .accessibilityLabel("Person \(person.place), \(OnSet.number(item.name)), \(isGood ? "good" : "not good")")
        } else {
            RoundedRectangle(cornerRadius: Theme.control).fill(.quaternary).frame(width: Self.side, height: Self.side)
                .overlay { Image(systemName: "person.slash").foregroundStyle(.secondary) }
                .accessibilityLabel("Person \(person.place) not found in \(OnSet.number(item.name))")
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

/// The toolbar button, filled while something is watched or heard.
struct OnSetButton: View {
    let model: ShootingModel
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl

    var body: some View {
        Button("On Set", systemImage: onSet.choices.isOn || voice.isOn ? "binoculars.fill" : "binoculars") { onSet.isOpen.toggle() }
            .help("Watch the set, look for dust, follow a group, and voice control (⇧⌘O)")
            .popover(isPresented: $onSet.isOpen, arrowEdge: .bottom) { OnSetPanel(model: model, onSet: onSet, voice: voice, marks: model.marks) }
    }
}

/// What the toolbar button opens: what is watched during the shoot, and the microphone.
struct OnSetPanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var onSet: OnSet
    @ObservedObject var voice: VoiceControl
    @ObservedObject var marks: MarkBook

    @ViewState private var showsPhrases = false

    var body: some View {
        Form {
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
                    Picker("Mention", selection: $onSet.choices.care) { ForEach(SetCheck.Care.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                }
            } footer: {
                Text("Compares each new photo with the approved one. People are left out.").formFooter()
            }
            Section {
                Toggle("Look for dust and hair in new photos", isOn: $onSet.choices.findsFlaws)
                Toggle("Follow everyone in group shots", isOn: $onSet.choices.followsGroups)
                Picker("Tell me", selection: $onSet.choices.signal) { ForEach(OnSet.Choices.Signal.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            }
            Section {
                Toggle("Voice control", isOn: Binding(get: { voice.isOn }, set: { $0 ? voice.start() : voice.stop() })).disabled(!VoiceControl.isAvailable)
                if case .failed(let reason) = voice.state { Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert) }
                if voice.isOn {
                    Toggle(isOn: $voice.choices.needsName) {
                        Text("Begin with \u{201C}\(voice.choices.ownName)\u{201D}")
                        Text("Without it, talk on the set can set something off.")
                    }
                    if voice.choices.needsName {
                        TextField("Name to listen for", text: $voice.choices.name, prompt: Text(SpokenCommand.usualName))
                    }
                    Picker("\u{201C}Two stops down\u{201D} changes", selection: $voice.choices.stops) {
                        ForEach([CameraSetting.aperture, .shutterSpeed, .iso], id: \.self) { Text($0.title).tag($0) }
                    }
                    .help("In manual exposure. Otherwise it changes the exposure compensation.")
                    Picker("Answer with", selection: $voice.choices.answer) { ForEach(VoiceControl.Choices.Answer.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                }
                DisclosureGroup("What you can say", isExpanded: $showsPhrases) { PhraseList(name: voice.choices.needsName ? voice.choices.ownName : nil) }
            } footer: {
                Text("Everything here happens on this Mac. Sound is not kept, and no photo is ever marked or changed for you.").formFooter()
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .frame(maxHeight: 720)
        .fixedSize(horizontal: false, vertical: true)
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
                Button(desk.current == nil ? "Use Newest" : "Use This Photo") { onSet.useShown() }.disabled(desk.items.isEmpty)
                if onSet.chosen != nil { Button("Use Picks") { onSet.use(nil) }.help("Go back to the newest pick of the set") }
            }
        } label: {
            HStack(spacing: 10) {
                if let reference {
                    PhotoThumb(item: reference, loader: desk.loader).id(reference.id).frame(width: 66, height: 44).clipShape(RoundedRectangle(cornerRadius: Theme.notch))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(reference.map { OnSet.number($0.name) } ?? "No reference yet")
                    Text(onSet.chosen != nil ? "Chosen by you" : reference != nil ? "Newest pick of this set" : "Pick a photo, or choose one").font(.subheadline).foregroundStyle(.secondary)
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
                    Text(phrases.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            GridRow {
                Text("Together").foregroundStyle(.secondary)
                Text("\u{201C}\(name.map { "\($0), next" } ?? "Next") set, two stops down, mark that one\u{201D}").fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(Theme.text(12))
        .padding(.vertical, 4)
    }
}

extension SetCheck.Change {
    var title: String {
        switch self {
        case .camera: "Camera"
        case .light: "Light"
        case .color: "Color"
        case .things: "Props"
        }
    }
}

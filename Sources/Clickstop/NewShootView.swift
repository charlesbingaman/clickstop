import AppKit
import Ingest
import Manual
import Shoots
import SwiftUI
import Words

/// Asks for the name of a shoot, and for nothing else. Everything that can be set for it waits below, and beside it is then shown
/// exactly where the next photo will go.
struct NewShootView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var help: HelpDesk
    @ObservedObject var shoots: ShootBook
    @ObservedObject var lightroom: LightroomLink

    @ViewState private var draft: Shoot
    /// When the sheet opened, for a folder that is named after the time.
    @ViewState private var began = CameraClock.now
    @ViewState private var showsNaming = false
    /// Stays while the sheet is open, so that the answer can be changed.
    @ViewState private var asksUse: Bool
    /// Someone who needs the options needs them for every shoot.
    @AppStorage("showsShootOptions", store: Storage.defaults) private var showsOptions = false
    @FocusState private var isNaming: Bool

    init(model: ShootingModel, help: HelpDesk) {
        (self.model, self.help) = (model, help)
        _asksUse = ViewState(initialValue: help.use == nil)
        shoots = model.shoots
        lightroom = model.lightroom
        _draft = .init(initialValue: model.shoots.draft(sendsToLightroom: model.lightroom.isInstalled))
    }

    var body: some View {
        HStack(spacing: 0) {
            // Without the options it is as high as what is in it.
            form.fixedSize(horizontal: false, vertical: !showsOptions).frame(width: 480)
            if showsOptions {
                Divider()
                ScrollView { result.padding(28) }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: showsOptions ? 900 : 480, height: showsOptions ? 580 : nil)
        .navigationTitle("New Shoot")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(shoots.current == nil ? loc("Skip") : loc("Cancel")) { shoots.isChoosing = false }
                    .help(shoots.current == nil ? loc("Photos go to a folder for today, named by the date and the camera's number.") : "")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Start Shooting", action: start).buttonStyle(.keyed(.borderedProminent))
            }
        }
        .onAppear { isNaming = true }
        // The sheet that comes by itself can be there before the window takes the keyboard, and the field loses it again.
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, draft.name.isEmpty, !(NSApp.keyWindow?.firstResponder is NSText) else { return }
            isNaming = false
            await Task.yield()
            isNaming = true
        }
        .allowsQuitting()
    }

    // MARK: Choices

    private var form: some View {
        Form {
            Section {
                HintField(title: loc("Shoot name"), text: $draft.name, hint: loc("Untitled shoot"), focus: $isNaming)
                if asksUse {
                    Picker("You mostly shoot", selection: $help.use) {
                        Text("Choose").tag(MainUse?.none)
                        ForEach(MainUse.allCases.filter { $0 != .importing }) { Text($0.title).tag(MainUse?.some($0)) }
                    }
                }
            } header: {
                Text("New Shoot")
            } footer: {
                if !showsOptions { Text(loc("Photos go to \(Sandbox.short(named.folder)).")).formFooter() }
            }
            if !shoots.recent.isEmpty {
                Section("Continue a Shoot") {
                    ForEach(shoots.recent.prefix(3)) { shoot in
                        LabeledContent {
                            Button("Continue") { model.startShoot(shoot) }.accessibilityLabel(loc("Continue \(shoot.title)"))
                        } label: {
                            Text(shoot.title).lineLimit(1)
                            Text(Shoot.folderDate(shoot.day)).monospacedDigit()
                        }
                    }
                }
            }
            // Below the name: it comes once the card has been read, and above, it would take the cursor from someone who is typing.
            ImportRow(importer: model.importer) { shoots.isChoosing = false }
            Section {
                Toggle("More options", isOn: $showsOptions)
                if showsOptions { HintField(title: loc("First set"), text: $draft.set, hint: loc("Optional: a look, a product, a scene")) }
            }
            if showsOptions { options }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var options: some View {
        Section("Files") {
            Toggle("Keep RAW and JPEG in separate folders", isOn: $draft.separatesRaw)
            LabeledContent("Keep shoots in") {
                HStack {
                    Text(Sandbox.short(draft.root)).lineLimit(1).truncationMode(.middle)
                    Button("Choose…", action: chooseRoot)
                }
            }
        }
        Section { PhotoNotesFields(notes: $draft.notes, isInForm: true) } header: { Text("Photo Info") } footer: {
            Text("The photographer and copyright stay for every shoot until you change them. They are written beside RAW files, into every photo you export, and into Lightroom. {shoot}, {set} and {year} are filled in.")
                .formFooter()
        }
        Section("Lightroom Classic") {
            Toggle("Send photos as I shoot", isOn: $draft.sendsToLightroom).disabled(!lightroom.isInstalled)
            if draft.sendsToLightroom { PresetPicker(preset: $draft.preset, lightroom: lightroom) }
        }
    }

    /// The new shoot, with its folder named the way it is set.
    private var named: Shoot {
        var shoot = draft
        shoot.nameFolder(by: shoots.naming, began: began, camera: model.cameraName)
        return shoot
    }

    private func start() {
        shoots.keepCredit(of: draft.notes)
        model.startShoot(named)
    }

    private func chooseRoot() {
        if let folder = ImportModel.pickFolder(from: draft.root, message: loc("Choose where shoots are kept.")) { draft.root = folder }
    }

    // MARK: Result

    private var result: some View {
        let shoot = named, name = model.nextName(in: shoot)
        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your next photo will be").foregroundStyle(.secondary)
                Text("\(name).\(model.rawEnding)").font(Theme.display(26)).fixedSize(horizontal: false, vertical: true)
                if shoots.naming.file.contains(.number) { Text("The number is the camera’s own.").foregroundStyle(.secondary) }
                Button("Change Names…") { showsNaming = true }
                    .matchedPopover(isPresented: $showsNaming, arrowEdge: .leading) {
                        Form { Section("Names") { NameFormatRows(shoots: shoots) } }.formStyle(.grouped).frame(width: 560, height: 530)
                    }
                    .padding(.top, 6)
            }
            VStack(alignment: .leading, spacing: 0) {
                folder(draft.root.lastPathComponent, level: 0)
                folder(shoot.folderTitle, level: 1, isNew: true)
                let level = draft.setTitle.isEmpty ? 1 : 2
                if level == 2 { folder(draft.setTitle, level: 2, isNew: true) }
                if draft.separatesRaw {
                    folder(loc("RAW"), level: level + 1)
                    file("\(name).\(model.rawEnding)", level: level + 2)
                    folder(loc("JPEG"), level: level + 1)
                    file(name + ".JPG", level: level + 2)
                } else {
                    file("\(name).\(model.rawEnding)", level: level + 1)
                    file(name + ".JPG", level: level + 1)
                }
            }
            if draft.sendsToLightroom {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("In Lightroom Classic").foregroundStyle(.secondary)
                    Text("\(shoot.folderTitle) / \(draft.setTitle.isEmpty ? loc("All photos") : draft.setTitle)")
                        .fontWeight(.semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    LightroomStatus(lightroom: lightroom).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func folder(_ name: String, level: Int, isNew: Bool = false) -> some View {
        Label { Text(name).fontWeight(isNew ? .semibold : .regular).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: "folder") }
            .frame(minHeight: 28)
            .padding(.leading, CGFloat(level) * 20)
    }

    private func file(_ name: String, level: Int) -> some View {
        Text(name).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            .frame(minHeight: 24)
            .padding(.leading, CGFloat(level) * 20 + 8)
    }
}

/// A row of a form with a text field. The form itself draws the prompt of an empty field like typed text,
/// so this one draws its own in gray.
struct HintField: View {
    let title: String
    @Binding var text: String
    let hint: String
    var focus: FocusState<Bool>.Binding?

    var body: some View {
        LabeledContent(title) {
            if let focus { field.focused(focus) } else { field }
        }
    }

    private var field: some View {
        TextField(title, text: $text, prompt: Text(verbatim: ""))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            // A long name would otherwise move to a line of its own.
            .frame(idealWidth: 280, maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                if text.isEmpty { Text(hint).foregroundStyle(.secondary).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
            }
            .accessibilityHint(hint)
    }
}

/// What is written into every photo of the shoot.
struct PhotoNotesFields: View {
    @Binding var notes: PhotoNotes?
    /// For the copyright line that is made from the name.
    var year = String(Shoot.day(of: Date()).prefix(4))
    var isInForm = false

    private var usualCopyright: String {
        let line = PhotoNotes.copyrightLine(creator: notes?.creator ?? "", year: year)
        return line.isEmpty ? loc("Made from name and year") : line
    }

    var body: some View {
        field(loc("Photographer"), \.creator, loc("Name"))
        field(loc("Copyright"), \.copyright, usualCopyright)
        field(loc("Caption"), \.caption, loc("Optional: {set} for {shoot}"))
        field(loc("Keywords"), \.keywords, loc("Optional: fruit, still life"))
    }

    @ViewBuilder private func field(_ title: String, _ path: WritableKeyPath<PhotoNotes, String>, _ hint: String) -> some View {
        let text = Binding(get: { notes?[keyPath: path] ?? "" }, set: { (text: String) in
            var new = notes ?? PhotoNotes()
            new[keyPath: path] = text
            notes = new.isEmpty ? nil : new
        })
        if isInForm { HintField(title: title, text: text, hint: hint) } else { TextField(title, text: text, prompt: Text(hint)) }
    }
}

/// The sets of the current shoot, where a new one takes a name and Return.
struct ShootMenu: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var shoots: ShootBook
    @ObservedObject var lightroom: LightroomLink
    @ObservedObject var codes: CodeReader

    @ViewState private var newSet = ""
    @ViewState private var showsNotes = false
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if shoots.current != nil {
                Text("Next Set").font(.headline)
                HStack(spacing: 8) {
                    TextField("Next set", text: $newSet, prompt: Text("Name"))
                        .textFieldStyle(.roundedBorder).labelsHidden().focused($isNaming).onSubmit(startSet)
                    Button("Start", action: startSet).buttonStyle(.keyed(.borderedProminent)).disabled(newSet.isEmpty)
                }
                let sets = shoots.sets()
                if !sets.isEmpty {
                    ScrollView {
                        VStack(spacing: 0) { ForEach(sets, id: \.self, content: setButton) }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(CGFloat(sets.count) * 36, 216))
                }
                Toggle("Name sets from barcodes", isOn: $codes.isOn)
                    // Outside a form it is a checkbox, which the Mac leaves out of Tab.
                    .pressedByKeys { codes.isOn.toggle() }
                    .help("Hold a barcode or QR code into the live view to start a set with its name")
                Divider()
                DisclosureGroup("Photo Info", isExpanded: $showsNotes) {
                    VStack(spacing: 8) {
                        PhotoNotesFields(notes: Binding(get: { shoots.current?.notes }, set: { shoots.describe($0) }), year: String(shoots.current?.day.prefix(4) ?? ""))
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(.top, 8)
                    // Otherwise the group cuts off the lower edge of the last field.
                    .padding(.bottom, 2)
                }
                .help("Copyright, caption and keywords for the next photos")
                Divider()
            }
            HStack(spacing: 8) {
                Button("New Shoot…") { close(); shoots.isChoosing = true }
                Button("Show in Finder") { close(); model.showFolder() }
            }
        }
        .controlSize(.large)
        .padding(20)
        .frame(width: 320)
        .task {
            // The popover takes the keyboard only once it is on screen.
            try? await Task.sleep(for: .milliseconds(50))
            isNaming = true
        }
    }

    private func setButton(_ set: String) -> some View {
        let isCurrent = set == shoots.current?.setTitle
        return Button { shoots.start(set: set); close() } label: {
            HStack {
                Text(set).lineLimit(1)
                Spacer()
                if isCurrent { Image(systemName: "checkmark") }
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func startSet() {
        guard !newSet.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        shoots.start(set: newSet)
        close()
    }

    private func close() {
        newSet = ""
        model.isChoosingSet = false
    }
}

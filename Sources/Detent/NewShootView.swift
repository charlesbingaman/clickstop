import AppKit
import Shoots
import SwiftUI

/// Names a shoot. The right side shows exactly where the next photo will go.
struct NewShootView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var shoots: ShootBook
    @ObservedObject var lightroom: LightroomLink

    @ViewState private var draft: Shoot
    @FocusState private var isNaming: Bool

    init(model: ShootingModel) {
        self.model = model
        shoots = model.shoots
        lightroom = model.lightroom
        _draft = .init(initialValue: model.shoots.draft(sendsToLightroom: model.lightroom.isInstalled))
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView { form.padding(.horizontal, 48).padding(.top, 72).padding(.bottom, 24) }
                .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
                .frame(maxWidth: 640)
            ScrollView { result.padding(.horizontal, 56).padding(.top, 72).padding(.bottom, 40) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.panel)
        }
        .font(Theme.text(15))
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { isNaming = true }
    }

    // MARK: Choices

    private var form: some View {
        VStack(alignment: .leading, spacing: 24) {
            BrandPicture(name: "detent-wordmark-white").frame(height: 24)
            Text("New shoot").font(Theme.display(44))
            ImportRow(importer: model.importer)
            field("Shoot name", text: $draft.name, prompt: "Untitled shoot").focused($isNaming)
            field("First set (optional)", text: $draft.set, prompt: "A look, a product, a scene")
            VStack(alignment: .leading, spacing: 8) {
                Text("Name files by").foregroundStyle(Theme.soft)
                HStack(spacing: 8) {
                    ForEach(Shoot.NamePart.allCases, id: \.self, content: partButton)
                    Text("Number").foregroundStyle(Theme.soft).padding(.horizontal, 6)
                }
            }
            VStack(spacing: 0) {
                line
                toggle("Send to Lightroom Classic as I shoot", isOn: $draft.sendsToLightroom).disabled(!lightroom.isInstalled)
                line
                toggle("Keep RAW and JPEG in separate folders", isOn: $draft.separatesRaw)
                line
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep shoots in").font(Theme.text(17))
                        Text((draft.root.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button("Change", action: chooseRoot).buttonStyle(SmallButton())
                }
                .frame(minHeight: 64)
                line
            }
            if !shoots.recent.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Or continue").foregroundStyle(Theme.soft)
                    ForEach(shoots.recent.prefix(3)) { shoot in
                        Button { model.startShoot(shoot) } label: {
                            HStack {
                                Text(shoot.title).lineLimit(1)
                                Spacer()
                                Text(Shoot.folderDate(shoot.day)).foregroundStyle(Theme.soft).monospacedDigit()
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.control))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            Button { model.startShoot(draft) } label: {
                Text("Start shooting")
                    .font(Theme.text(17, .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 32)
                    .frame(height: 60)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.control))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            Button { shoots.isChoosing = false } label: {
                Text(shoots.current == nil ? "Skip" : "Cancel")
                    .font(Theme.text(17)).padding(.horizontal, 24).frame(height: 60).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help(shoots.current == nil ? "Photos go to a folder for today, with the camera's own file names." : "")
            Spacer()
        }
        .padding(.horizontal, 48)
        .padding(.vertical, 20)
        .background(Theme.ground)
    }

    private var line: some View { Theme.key.frame(height: 1) }

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).foregroundStyle(Theme.soft)
            LargeField(title: title, text: text, prompt: prompt)
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            // Only the words take a tap here. The switch handles its own, so one click is one change.
            Text(title).font(Theme.text(17))
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { isOn.wrappedValue.toggle() }
                .accessibilityHidden(true)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.large)
        }
    }

    private func partButton(_ part: Shoot.NamePart) -> some View {
        let isOn = draft.nameParts.contains(part)
        return Button {
            if isOn { draft.nameParts.removeAll { $0 == part } } else { draft.nameParts.append(part) }
        } label: {
            Text(part.rawValue)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .foregroundStyle(isOn ? Theme.ground : Theme.ink)
                .background(isOn ? Theme.ink : .clear, in: RoundedRectangle(cornerRadius: Theme.control))
                .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(isOn ? .clear : Theme.line, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = draft.root
        panel.prompt = "Keep shoots here"
        if panel.runModal() == .OK, let folder = panel.url { draft.root = folder }
    }

    // MARK: Result

    private var result: some View {
        let name = shoots.nextName(in: draft, camera: model.cameraName)
        return VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your next photo will be").foregroundStyle(Theme.soft)
                Text(name + ".CR3").font(Theme.display(32))
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                folder(draft.root.lastPathComponent, level: 0)
                folder(draft.folderTitle, level: 1, isNew: true)
                let level = draft.setTitle.isEmpty ? 1 : 2
                if level == 2 { folder(draft.setTitle, level: 2, isNew: true) }
                if draft.separatesRaw {
                    folder("RAW", level: level + 1)
                    file(name + ".CR3", level: level + 2)
                    folder("JPEG", level: level + 1)
                    file(name + ".JPG", level: level + 2)
                } else {
                    file(name + ".CR3", level: level + 1)
                    file(name + ".JPG", level: level + 1)
                }
            }
            .font(Theme.text(17))
            if draft.sendsToLightroom {
                Theme.line.frame(height: 1)
                VStack(alignment: .leading, spacing: 8) {
                    Text("In Lightroom Classic").foregroundStyle(Theme.soft)
                    Text("\(draft.folderTitle) / \(draft.setTitle.isEmpty ? "All photos" : draft.setTitle)")
                        .font(Theme.text(17, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    LightroomStatus(lightroom: lightroom).foregroundStyle(Theme.soft)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func folder(_ name: String, level: Int, isNew: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder").frame(width: 24)
            Text(name).fontWeight(isNew ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
        }
        .frame(minHeight: 40)
        .padding(.leading, CGFloat(level) * 24)
    }

    private func file(_ name: String, level: Int) -> some View {
        Text(name).foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.middle)
            .frame(minHeight: 32)
            .padding(.leading, CGFloat(level) * 24 + 12)
    }
}

/// The current shoot in the header. Opens the sets, where a new one takes a name and Return.
struct ShootMenu: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var shoots: ShootBook
    @ObservedObject var lightroom: LightroomLink
    @Binding var isOpen: Bool

    @ViewState private var newSet = ""
    @FocusState private var isNaming: Bool

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(shoots.current?.title ?? "No shoot").font(Theme.text(15, .semibold))
                    if let set = shoots.current?.setTitle, !set.isEmpty { Text(set).font(Theme.text(13)).foregroundStyle(Theme.soft) }
                }
                .lineLimit(1)
                .foregroundStyle(Theme.ink)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: 230, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .help("Change the set or start a new shoot")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { menu }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 14) {
            if shoots.current != nil {
                Text("Next set").foregroundStyle(Theme.soft)
                HStack(spacing: 8) {
                    LargeField(title: "Next set", text: $newSet, prompt: "Name").focused($isNaming).onSubmit(startSet)
                    Button("Start", action: startSet).buttonStyle(SmallButton()).disabled(newSet.isEmpty)
                }
                let sets = shoots.sets()
                if !sets.isEmpty {
                    ScrollView {
                        VStack(spacing: 0) { ForEach(sets, id: \.self, content: setButton) }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(CGFloat(sets.count) * 44, 220))
                }
            }
            HStack(spacing: 8) {
                Button("New shoot") { close(); shoots.isChoosing = true }.buttonStyle(WideButton())
                Button("Show in Finder") { close(); model.showFolder() }.buttonStyle(WideButton())
            }
            if shoots.current?.sendsToLightroom == true {
                LightroomStatus(lightroom: lightroom).foregroundStyle(Theme.soft)
            }
        }
        .font(Theme.text(15))
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(width: 360)
        .onAppear { isNaming = true }
    }

    private func setButton(_ set: String) -> some View {
        let isCurrent = set == shoots.current?.setTitle
        return Button { shoots.start(set: set); close() } label: {
            HStack {
                Text(set).fontWeight(isCurrent ? .semibold : .regular).lineLimit(1)
                Spacer()
                if isCurrent { Image(systemName: "checkmark") }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func startSet() {
        guard !newSet.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        shoots.start(set: newSet)
        close()
    }

    private func close() {
        newSet = ""
        isOpen = false
    }
}

struct LargeField: View {
    let title: String
    @Binding var text: String
    let prompt: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(Theme.text(17))
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(Theme.ground, in: RoundedRectangle(cornerRadius: Theme.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct SmallButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(configuration.isPressed ? Theme.line : Theme.key, in: RoundedRectangle(cornerRadius: Theme.control))
            .contentShape(Rectangle())
    }
}

import Cameras
import Ingest
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

struct SettingsView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let events: AutomationEvents

    /// The last pane comes back the next time.
    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Appearance"

    var body: some View {
        TabView(selection: $pane) {
            AppearancePane(looks: settings.looks).tabItem { Label("Appearance", systemImage: "circle.lefthalf.filled") }.tag("Appearance")
            tab("Layout", "rectangle.split.2x1") {
                Section {
                    LazyVGrid(columns: [GridItem(spacing: 10), GridItem(spacing: 10)], spacing: 10) {
                        ForEach(PanelLayout.allCases, id: \.self, content: layoutButton)
                    }
                    LabeledContent("Panel sizes") { Button("Reset") { settings.choices.sizes = PanelSizes() } }
                }
                Section("After a Shot") {
                    Toggle(isOn: $settings.choices.showsNewPhotos) {
                        Text("Show the new photo large for two seconds")
                        Text("Any key or click ends it. Only when the camera is set to single shots, and not in a series or a zoomed live view.")
                    }
                }
                Section {
                    Toggle("Rotate the live view with the camera", isOn: Binding(get: { settings.choices.rotatesWithCamera }, set: { settings.rotate(model, to: $0 ? nil : model.turn) }))
                    Toggle(isOn: $settings.choices.movesPhotosAside) {
                        Text("Give a vertical picture the whole height")
                        Text("The filmstrip moves to the side opposite the controls, for the live view and for photos.")
                    }
                } header: {
                    Text("Vertical Shooting")
                } footer: {
                    Text("Rotating by hand wins until you turn the camera. Looking straight down or up, the picture stays as it was.").formFooter()
                }
                ControlSections(settings: settings, values: model.camera.values)
            }
            tab("Files", "folder", note: loc("Saving photos on this Mac needs Premium.")) {
                Section {
                    ShootsFolderRow(model: model, shoots: model.shoots)
                } footer: {
                    Text("For new shoots. The ones you have stay where they are, and in the library.").formFooter()
                }
                Section("Names of Folders and Photos") { NameFormatRows(shoots: model.shoots, example: nameExample) }
                Section {
                    Toggle("Copy only the JPEG of a RAW and JPEG pair", isOn: $model.copiesOnlyJPEG)
                } header: {
                    Text("While Shooting")
                } footer: {
                    Text("The RAW stays on the memory card, and Import brings it in later under the same name. A RAW without a JPEG is always copied.").formFooter()
                }
                Section("Safety") { SecondCopyStatus(copies: model.copies, importer: model.importer) }
            }
            MarkingSettings(settings: settings).tabItem { Label("Marking", systemImage: "flag") }.tag("Marking")
            ShortcutsPane(model: model, settings: settings).tabItem { Label("Shortcuts", systemImage: "keyboard") }.tag("Shortcuts")
            SetupsPane(model: model, settings: settings).premiumNote(model.purchases, loc("Setups need Premium. The ones you have saved are kept.")).tabItem { Label("Setups", systemImage: "bookmark") }.tag("Setups")
            SuggestionsPane(model: model, library: model.library).tabItem { Label("Suggestions", systemImage: "sparkles") }.tag("Suggestions")
            AutomationPane(events: events, help: settings.help).premiumNote(model.purchases, loc("Shortcuts and scripts need Premium.")).tabItem { Label("Automation", systemImage: "gearshape.2") }.tag("Automation")
            tab("Lightroom", "photo.stack") {
                Section("Lightroom Classic") { LightroomStatus(lightroom: model.lightroom) }
                Section { SendsWords(describer: model.library.describer) }
            }
            tab("Camera", "camera") {
                Section("Shutter Count") {
                    switch model.camera.shutterCount {
                    case .exact(let count):
                        LabeledContent("Shutter count", value: count.formatted())
                    case .upTo(let mechanical, let total):
                        LabeledContent("Mechanical shutter", value: range(mechanical))
                        if model.photoTotal == nil { LabeledContent("All photos", value: range(total)) }
                    case nil:
                        Text(model.isConnected ? loc("This camera has not given its shutter count.") : loc("Connect a camera to see its shutter count."))
                            .foregroundStyle(.secondary)
                    }
                    if let total = model.photoTotal {
                        LabeledContent("All photos, at your last shot", value: total.formatted())
                    }
                    if model.canRequestShutterCount {
                        Button("Read Shutter Count", action: model.readShutterCount)
                    }
                }
                .monospacedDigit()
            }
        }
        // Longer words above the pages. Ten of them have to fit.
        .frame(width: WordTable.shared.isEnglish ? 720 : 820)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.keys, settings.keys)
    }

    /// A shoot that began now would get these names.
    private func nameExample() -> String {
        var shoot = Shoot(name: model.shoots.current?.name ?? "", set: model.shoots.current?.set ?? "", root: model.shoots.root)
        if shoot.name.isEmpty { shoot.name = loc("Pears") }
        shoot.nameFolder(by: model.shoots.naming, began: CameraClock.now, camera: model.cameraName)
        return "\(shoot.folderTitle) / \(model.nextName(in: shoot)).\(model.rawEnding)"
    }

    private func tab<Content: View>(_ name: String, _ symbol: String, note: String = "", @ViewBuilder _ content: () -> Content) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .modifier(PaneNote(purchases: model.purchases, text: note))
            // The longest one is higher than the display of a laptop.
            .atMost(height: 700)
            .tabItem { Label(loc(key: name), systemImage: symbol) }
            .tag(name)
    }

    private func layoutButton(_ layout: PanelLayout) -> some View {
        let isOn = settings.choices.layout == layout
        return Button {
            settings.choices.layout = layout
        } label: {
            HStack(spacing: 12) {
                LayoutPicture(layout: layout).frame(width: 84, height: 54)
                Text(layout.title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(.quinary, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
            .overlay(RoundedRectangle(cornerRadius: Theme.panelCorner).strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain, corner: Theme.panelCorner))
        .keyChoice("layout", isChosen: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The camera rounds up to the next thousand, so the true number lies in a range.
    private func range(_ upper: UInt32) -> String {
        upper < 1000 ? upper.formatted() : loc("\((upper - 999).formatted()) to \(upper.formatted())")
    }
}

/// Where new shoots go.
private struct ShootsFolderRow: View {
    let model: ShootingModel
    @ObservedObject var shoots: ShootBook

    var body: some View {
        LabeledContent {
            Button("Choose…") {
                if let folder = ImportModel.pickFolder(from: shoots.root, message: loc("Choose where new shoots are kept.")) { model.keepShoots(in: folder) }
            }
        } label: {
            Text("Shoots are kept in")
            Text(Sandbox.short(shoots.root)).lineLimit(1).truncationMode(.middle)
        }
    }
}

/// A small map of a layout: photos light, controls in the accent color.
private struct LayoutPicture: View {
    let layout: PanelLayout

    var body: some View {
        let photos = RoundedRectangle(cornerRadius: Theme.notch).fill(.secondary)
        let controls = RoundedRectangle(cornerRadius: Theme.notch).fill(.tint)
        let picture = HStack(spacing: 4) {
            if layout.photos == .left { photos.frame(width: 12) }
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: Theme.notch).fill(.tertiary)
                if layout.photos == .bottom { photos.frame(height: 12) }
            }
            if layout.photos == .right { photos.frame(width: 12) }
        }
        switch layout.controls {
        case .left: HStack(spacing: 4) { controls.frame(width: 20); picture }
        case .right: HStack(spacing: 4) { picture; controls.frame(width: 20) }
        case .bottom: VStack(spacing: 4) { picture; controls.frame(height: 16) }
        }
    }
}

/// Only where there is something to say.
private struct PaneNote: ViewModifier {
    let purchases: Purchases
    let text: String

    @ViewBuilder func body(content: Content) -> some View { if text.isEmpty { content } else { content.premiumNote(purchases, text) } }
}

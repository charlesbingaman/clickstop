import Cameras
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// A way of working under one name: how the camera is set, what lies over the picture, how the
/// screen is laid out, what one press does and how files are kept. Each part can be left out.
struct Setup: Codable, Equatable, Identifiable {
    enum Part: String, Codable, CaseIterable {
        case camera = "Camera settings", overlays = "Overlays and assistants", layout = "Layout and dials"
        case series = "Series", files = "File names and photo info"

        /// The names above are in saved setups.
        var title: String {
            switch self {
            case .files: return loc("Files and photo info")
            case .overlays: return loc("Grid lines and assistants")
            default: return rawValue
            }
        }
    }

    struct Files: Codable, Equatable {
        /// Only for versions of the app from when names could be put together. They cannot read a setup without it.
        var nameParts: [String]? = Shoot.oldNameParts
        /// Nil in setups from before names could be put together.
        var naming: Naming?
        var separatesRaw: Bool
        var sendsToLightroom: Bool
        var notes: PhotoNotes?
        var preset: LightroomPreset?
    }

    private(set) var id = UUID()
    var name: String
    var parts: Set<Part>
    var camera: [CameraSetting: SettingValue] = [:]
    var screen: ScreenChoices
    var series: SeriesPlan
    var files: Files?

    @MainActor
    init(_ name: String, parts: Set<Part> = Set(Part.allCases), from model: ShootingModel, _ settings: ScreenSettings) {
        self.name = name
        self.parts = parts
        screen = settings.choices
        series = model.series.plan
        update(from: model, settings)
    }

    /// Takes over how everything is now. Without a camera, its saved settings stay.
    @MainActor
    mutating func update(from model: ShootingModel, _ settings: ScreenSettings) {
        screen = settings.choices
        series = model.series.plan
        if model.isConnected { camera = CameraRecall.values(of: model.camera) }
        if let shoot = model.shoots.current {
            files = Files(naming: model.shoots.naming, separatesRaw: shoot.separatesRaw, sendsToLightroom: shoot.sendsToLightroom, notes: shoot.notes, preset: shoot.preset)
        }
    }

    /// The camera settings in words, for the list.
    var summary: String {
        [CameraSetting.mode, .shutterSpeed, .aperture, .iso, .whiteBalance, .kelvin].compactMap { setting in
            guard let value = camera[setting] else { return nil }
            let name = value.title
            switch setting {
            case .iso: return loc("ISO \(name)")
            // The temperature follows.
            case .whiteBalance: return value.name == "Kelvin" ? nil : loc("\(name) white balance")
            default: return name
            }
        }.joined(separator: ", ")
    }
}

extension ScreenSettings {
    /// - Returns: the camera taking its settings, if it is told any.
    @discardableResult
    func use(_ setup: Setup, on model: ShootingModel) -> Task<Void, Never>? {
        change(loc("Use Setup")) { now in
            let saved = setup.screen
            if setup.parts.contains(.overlays) {
                now.tools = saved.tools
                now.showsHistogram = saved.showsHistogram
                now.scopes = saved.scopes
                now.showsScopeDetails = saved.showsScopeDetails
                now.histogramCorner = saved.histogramCorner
                now.showsGuides = saved.showsGuides
                now.showsLastPhoto = saved.showsLastPhoto
                now.picture = saved.picture
                now.isMirrored = saved.isMirrored
                (now.rotatesWithCamera, now.turn) = (saved.rotatesWithCamera, saved.turn)
                now.showsFocus = saved.showsFocus
                // The set may have been changed or deleted since.
                if let index = now.overlaySets.firstIndex(where: { $0.id == saved.overlaySet.id }) {
                    now.overlaySets[index] = saved.overlaySet
                    now.overlayIndex = index
                } else {
                    now.overlaySets.append(saved.overlaySet)
                    now.overlayIndex = now.overlaySets.count - 1
                }
            }
            if setup.parts.contains(.layout) {
                (now.layout, now.sizes, now.dials, now.tiles) = (saved.layout, saved.sizes, saved.dials, saved.tiles)
                (now.movesPhotosAside, now.showsAllControls) = (saved.movesPhotosAside, saved.showsAllControls)
            }
        }
        if setup.parts.contains(.series), !model.series.isRunning { model.series.plan = setup.series }
        if setup.parts.contains(.files), let files = setup.files {
            if let naming = files.naming { model.shoots.use(naming, loc("Use Setup"), undo: undo) }
            model.shoots.change {
                $0.separatesRaw = files.separatesRaw
                $0.sendsToLightroom = files.sendsToLightroom
                $0.notes = files.notes
                $0.preset = files.preset
            }
        }
        guard setup.parts.contains(.camera), !setup.camera.isEmpty, model.isConnected else { return nil }
        return Task {
            let missed = await model.recall(setup.camera)
            guard !missed.isEmpty else { return }
            let names = missed.map { "\($0.title.inSentence) \(setup.camera[$0]?.name ?? "")" }.formatted()
            model.report(loc("“\(setup.name)” is on. This camera does not have \(names), so check that in Camera Settings."))
        }
    }

    func saveSetup(named name: String, from model: ShootingModel) {
        let name = name.trimmingCharacters(in: .whitespaces)
        setups.append(Setup(name.isEmpty ? loc("Setup \(setups.count + 1)") : name, from: model, self))
    }

    /// - Parameter undo: the manager of the window it was done in.
    func changeSetups(_ name: String, undo: UndoManager?, _ body: (inout [Setup]) -> Void) {
        let before = setups
        body(&setups)
        guard setups != before else { return }
        undo?.registerUndo(withTarget: self) { settings in
            MainActor.assumeIsolated { settings.changeSetups(name, undo: undo) { $0 = before } }
        }
        undo?.setActionName(name)
    }
}

/// The saved setups as menu items.
struct SetupItems: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    /// Only one place may own the keys, and that is the menu bar.
    var hasKeys = false
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Layout"

    var body: some View {
        ForEach(Array(settings.setups.enumerated()), id: \.element.id) { index, setup in
            let button = Button(setup.name) { settings.use(setup, on: model) }
            if hasKeys, index < 9 {
                button.menuKey(KeyCommand.setups[index], settings.keys)
            } else {
                button
            }
        }
        if !settings.setups.isEmpty { Divider() }
        let save = Button("Save Current Setup…") { settings.isNamingSetup = true }
        if hasKeys { save.menuKey(.saveSetup, settings.keys) } else { save }
        Button("Edit Setups…") { pane = "Setups"; openSettings() }.disabled(settings.setups.isEmpty)
    }
}

/// Asks for the name of a new setup.
struct SetupNaming: ViewModifier {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ViewState private var name = ""

    func body(content: Content) -> some View {
        content.alert("Save Current Setup", isPresented: $settings.isNamingSetup) {
            TextField("Name", text: $name, prompt: Text(loc("Setup \(settings.setups.count + 1)")))
            Button("Save") {
                settings.saveSetup(named: name, from: model)
                name = ""
            }
            Button("Cancel", role: .cancel) { name = "" }
        } message: {
            Text("Keeps the camera settings, grid lines, layout, series and how files are kept. Choose what it brings back in Settings.")
        }
    }
}

struct SetupsPane: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ViewState private var chosen: UUID?
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        Form {
            if settings.setups.isEmpty {
                Section {
                    Text("No Setups").font(.headline)
                    Text("Set the camera and the screen as you like them, then save them under a name. One key brings them back.")
                        .foregroundStyle(.secondary)
                    Button("Save Current Setup") { settings.saveSetup(named: "", from: model) }
                }
            } else {
                Section {
                    Picker("Setup", selection: Binding(get: { index }, set: { chosen = settings.setups[$0].id })) {
                        ForEach(Array(settings.setups.enumerated()), id: \.element.id) { index, setup in Text(setup.name).tag(index) }
                    }
                    TextField("Name", text: $settings.setups[index].name)
                    LabeledContent("Shortcut", value: (index < 9 ? settings.keys.shortcut(for: KeyCommand.setups[index])?.title : nil) ?? loc("None"))
                }
                Section("Brings Back") {
                    ForEach(Setup.Part.allCases, id: \.self) { part in
                        Toggle(isOn: includes(part)) {
                            Text(part.title)
                            if part == .camera { Text(current.summary.isEmpty ? loc("Nothing saved. Connect the camera and update.") : current.summary) }
                        }
                    }
                }
                Section {
                    HStack {
                        Button("Update to Current") { settings.changeSetups(loc("Update Setup"), undo: undoManager) { $0[index].update(from: model, settings) } }
                            .help("Replaces what is saved with how everything is set now")
                        Button("Move Up") { move(-1) }.disabled(index == 0)
                        Button("Move Down") { move(1) }.disabled(index == settings.setups.count - 1)
                        Spacer()
                        Button("New") { settings.saveSetup(named: "", from: model); chosen = settings.setups.last?.id }
                        Button("Delete", role: .destructive) {
                            settings.changeSetups(loc("Delete Setup"), undo: undoManager) { $0.remove(at: index) }
                            chosen = nil
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var index: Int { settings.setups.firstIndex { $0.id == chosen } ?? 0 }
    private var current: Setup { settings.setups[index] }

    private func includes(_ part: Setup.Part) -> Binding<Bool> {
        Binding(get: { current.parts.contains(part) }, set: { isOn in
            if isOn { settings.setups[index].parts.insert(part) } else { settings.setups[index].parts.remove(part) }
        })
    }

    /// The order decides the keys.
    private func move(_ by: Int) {
        let id = current.id
        settings.changeSetups(loc("Move Setup"), undo: undoManager) { $0.swapAt(index, index + by) }
        chosen = id
    }
}

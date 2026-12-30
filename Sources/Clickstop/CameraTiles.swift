import Cameras
import Shortcuts
import SwiftUI
import Words

extension CameraSetting {
    /// What can have a button beside the dials. These are words and change rarely, so they are chosen from a grid.
    static let forTiles: [CameraSetting] = [.quality, .whiteBalance, .drive, .metering, .focusMode, .focusArea, .pictureStyle, .aspectRatio, .shutterType,
                                            .silentShutter, .continuousFocus, .colorSpace, .noiseReduction, .autoLighting]
    static let standardTiles: [CameraSetting] = [.quality, .whiteBalance, .drive, .metering, .focusMode, .focusArea]

    func symbol(for value: SettingValue?) -> String {
        let name = value?.name ?? ""
        switch self {
        case .quality: return "photo"
        case .whiteBalance:
            return ["Auto": "a.circle", "White Priority": "w.circle", "Daylight": "sun.max", "Shade": "cloud.sun", "Cloudy": "cloud",
                    "Tungsten": "lightbulb", "Fluorescent": "light.panel", "Flash": "bolt", "Kelvin": "thermometer.medium"][name]
                ?? (name.hasPrefix("Fluorescent") ? "light.panel" : "square.dashed")
        case .drive:
            if name.contains("Timer") { return "timer" }
            return name.contains("Continuous") ? "square.stack.3d.down.right" : "square"
        case .metering:
            return ["Spot": "camera.metering.spot", "Partial": "camera.metering.partial", "Evaluative": "camera.metering.matrix", "Multi": "camera.metering.matrix",
                    "Center-Weighted": "camera.metering.center.weighted"][name] ?? "camera.metering.center.weighted.average"
        case .focusMode: return ["One Shot": "scope", "AF-S": "scope", "Servo": "figure.run", "AF-C": "figure.run", "Manual": "hand.draw", "DMF": "hand.draw"][name] ?? "sparkles"
        case .focusArea:
            if name.contains("Zone") { return "rectangle.dashed" }
            if name.hasPrefix("Flexible Spot") { return "smallcircle.filled.circle" }
            return ["Spot": "smallcircle.filled.circle", "1 Point": ToolSymbol.focusPoint, "Expand Cross": "plus", "Expand Around": "square.grid.3x3",
                    "Face and Tracking": "face.dashed"][name] ?? "viewfinder"
        case .pictureStyle: return "camera.filters"
        case .aspectRatio: return "aspectratio"
        case .colorSpace: return "paintpalette"
        case .noiseReduction: return "aqi.medium"
        case .autoLighting: return "circle.lefthalf.filled"
        case .silentShutter: return "speaker.slash"
        case .continuousFocus: return "repeat"
        default: return "camera.shutter.button"
        }
    }
}

extension [CameraSetting] {
    /// The file format has the longest name. In a narrow panel it takes a whole line where it comes first.
    var hasWideTile: Bool { first == .quality }
}

/// How dials, buttons and shutter share a row. What has no room to be read is left out, not squeezed.
struct ControlRow {
    private static let dial: CGFloat = 112, tile: CGFloat = 136

    /// With the button beside the shutter.
    let shutter: CGFloat
    /// Columns of two buttons.
    let columns: Int
    /// How many settings have a button. Where that is not all, one place is for "More".
    let shown: Int
    var tiles: CGFloat { CGFloat(columns) * (Self.tile + CameraTiles.gap) - CameraTiles.gap }

    init(width: CGFloat, dials: Int, tiles count: Int) {
        func room(_ shutter: CGFloat) -> Int {
            let left = width - shutter - CGFloat(dials) * (Self.dial + Theme.gap) - Theme.gap
            return max(1, Int((left + CameraTiles.gap) / (Self.tile + CameraTiles.gap)))
        }
        let wanted = max(1, (count + 1) / 2)
        shutter = [ShutterPanel.width, ShutterPanel.tight].first { room($0) >= wanted } ?? ShutterPanel.tight
        columns = min(wanted, room(shutter))
        shown = columns == wanted ? count : columns * 2 - 1
    }
}

/// The same for a column, where the dials would become too low.
struct ControlColumn {
    let shown: Int

    /// - Parameter hasWide: whether one of the buttons has a line to itself.
    init(height: CGFloat, dials: Int, tiles count: Int, hasWide: Bool) {
        let extra = hasWide ? 1 : 0, line = CameraTiles.height + CameraTiles.gap
        let wanted = (count + extra + 1) / 2
        let left = height - 164 - CGFloat(dials) * (64 + Theme.gap) - Theme.gap + CameraTiles.gap
        let lines = min(wanted, max(2, Int(left / line)))
        shown = lines == wanted ? count : lines * 2 - extra - 1
    }
}

/// The settings that are words: one button each, which opens all values at once.
struct CameraTiles: View {
    @ObservedObject var model: ShootingModel
    let settings: [CameraSetting]
    /// The tile whose values are open.
    @Binding var open: CameraSetting?
    /// Beside a row of dials. Nil below a column of them.
    let row: ControlRow?
    /// How many have a button. "More" leads to the others.
    let count: Int
    /// Opens the choice of what is beside the live view.
    let customize: () -> Void
    fileprivate static let height: CGFloat = 48
    fileprivate static let gap: CGFloat = 6

    var body: some View {
        // The longest name has a row to itself where the panel is narrow.
        let wide = row == nil && settings.hasWideTile ? [CameraSetting.quality] : []
        let shown = settings.prefix(count)
        VStack(spacing: Self.gap) {
            ForEach(wide, id: \.self, content: tile)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: row?.columns ?? 2), spacing: Self.gap) {
                ForEach(shown.filter { !wide.contains($0) }, id: \.self, content: tile)
                if shown.count < settings.count { more }
            }
        }
        .frame(width: row?.tiles)
        .disabled(!model.isConnected)
    }

    /// Leads to the settings whose buttons have no room.
    private var more: some View {
        Button { model.showsCameraSettings = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Theme.soft).frame(width: 20)
                Text("More").font(Theme.text(13, .medium)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .edged(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .tip(loc("All Camera Settings"), .cameraSettings)
        .contextMenu { customizeItem }
        .accessibilityLabel("More Camera Settings")
    }

    private var customizeItem: some View { Button("Customize Dials and Buttons…", action: customize) }

    /// The name of a value where there is little room.
    private func shortName(_ value: SettingValue, of setting: CameraSetting) -> String {
        switch setting {
        // As on the camera's own screen: L, M and S1.
        case .quality where row != nil || !settings.hasWideTile:
            PhotoFormat(value).shortName
        case .quality: PhotoFormat(value).name
        case .shutterType: value.name == "Elec. 1st Curtain" ? loc("1st Curtain") : value.title
        default: value.title
        }
    }

    private func tile(_ setting: CameraSetting) -> some View {
        let value = model.value(of: setting)
        return Button { open = open == setting ? nil : setting } label: {
            HStack(spacing: 8) {
                Image(systemName: setting.symbol(for: value)).font(.system(size: 15)).foregroundStyle(Theme.soft).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(setting.shortTitle).font(Theme.text(11)).foregroundStyle(Theme.soft).minimumScaleFactor(0.8)
                    Text(value.map { shortName($0, of: setting) } ?? "–")
                        .font(Theme.text(13, .medium)).foregroundStyle(Theme.ink).minimumScaleFactor(0.77)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
            .background(open == setting ? Theme.raised : Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .edged(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .modifier(SettingTip(setting: setting))
        .contextMenu { customizeItem }
        .accessibilityLabel(setting.title)
        .accessibilityValue(value?.title ?? "")
        .matchedPopover(isPresented: Binding(get: { open == setting }, set: { if !$0, open == setting { open = nil } }), arrowEdge: row != nil ? .top : .leading) {
            ChoicePopover(model: model, setting: setting) { open = nil }
        }
    }
}

private struct SettingTip: ViewModifier {
    let setting: CameraSetting

    @ViewBuilder func body(content: Content) -> some View {
        if let command = KeyCommand(setting) { content.tip(setting.title, command) } else { content.help(setting.title) }
    }
}

/// All values of one setting, open at once.
private struct ChoicePopover: View {
    @ObservedObject var model: ShootingModel
    let setting: CameraSetting
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(setting.title).font(.headline)
            if setting == .quality {
                FormatGrid(model: model)
            } else if (model.camera.choices[setting] ?? []).isEmpty {
                Text("The camera does not let the computer change this now.").foregroundStyle(.secondary)
            } else {
                ChoiceGrid(model: model, setting: setting)
            }
            if setting == .whiteBalance {
                if model.value(of: .whiteBalance)?.name == "Kelvin" { SettingPicker(model: model, setting: .kelvin) }
                Button {
                    guard model.purchases.allows() else { return }
                    model.neutral.begin()
                    close()
                } label: {
                    HStack(spacing: 6) {
                        Label("Pick Something Gray in Live View", systemImage: "eyedropper")
                        if model.purchases.isBasic { PremiumLabel() }
                    }
                }
                .disabled(!model.hasFrame || model.neutral.isWorking)
            }
        }
        .padding(16)
        .frame(width: 348)
    }
}

private struct ChoiceGrid: View {
    @ObservedObject var model: ShootingModel
    let setting: CameraSetting

    var body: some View {
        LazyVGrid(columns: ChoiceButton.columns, spacing: 8) {
            ForEach(model.camera.choices[setting] ?? [], id: \.self) { value in
                ChoiceButton(title: value.title, symbol: setting.symbol(for: value), group: setting.title, isChosen: model.value(of: setting) == value) { model.set(setting, to: value) }
            }
        }
    }
}

/// RAW and JPEG are two choices, though the camera has one list of all their pairs.
struct FormatGrid: View {
    @ObservedObject var model: ShootingModel

    var body: some View {
        let offered = model.camera.choices[.quality] ?? []
        if let value = model.value(of: .quality), !offered.isEmpty {
            let format = PhotoFormat(value)
            VStack(alignment: .leading, spacing: 8) {
                Text("RAW").font(.subheadline).foregroundStyle(.secondary)
                grid(loc("RAW"), [nil] + PhotoFormat.raws(in: offered), now: format.raw) { format.with(raw: $0, in: offered) }
                Text("JPEG").font(.subheadline).foregroundStyle(.secondary).padding(.top, 4)
                grid(loc("JPEG"), [nil] + PhotoFormat.jpegs(in: offered), now: format.jpeg) { format.with(jpeg: $0, in: offered) }
            }
        } else {
            Text("The camera did not say which formats it has.").foregroundStyle(.secondary)
        }
    }

    private func grid(_ title: String, _ names: [String?], now: String?, choose: @escaping (String?) -> SettingValue?) -> some View {
        LazyVGrid(columns: ChoiceButton.columns, spacing: 8) {
            ForEach(names, id: \.self) { name in
                let value = choose(name)
                ChoiceButton(title: name.map { loc(key: $0) } ?? loc("Off"), symbol: nil, group: title, isChosen: name == now) {
                    if let value { model.set(.quality, to: value) }
                }
                .dimmed(value == nil)
                .help(value == nil ? loc("This camera has no JPEG of this size together with a RAW.") : "")
            }
        }
    }
}

struct ChoiceButton: View {
    static let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    let title: String
    let symbol: String?
    /// The values among which it is one.
    let group: String
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 17)).frame(height: 22) }
                Text(title).font(Theme.text(12, isChosen ? .semibold : .regular)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: symbol == nil ? 44 : 62)
            .foregroundStyle(isChosen ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
            .background(isChosen ? AnyShapeStyle(Theme.mark) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain, corner: 8))
        // Not each value on the way goes to the camera.
        .keyChoice(group, isChosen: isChosen, follows: false)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Every camera setting the computer can change, apart from the dials.
struct CameraSettingsPanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var neutral: NeutralPicker
    let close: () -> Void

    var body: some View {
        Form {
            Section("File Format") {
                let offered = model.camera.choices[.quality] ?? []
                if let value = model.value(of: .quality), !offered.isEmpty {
                    let format = PhotoFormat(value)
                    Picker("RAW", selection: choice(format.raw) { format.with(raw: $0, in: offered) }) {
                        ForEach([nil] + PhotoFormat.raws(in: offered), id: \.self) { Text($0.map { loc(key: $0) } ?? loc("Off")).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("JPEG", selection: choice(format.jpeg) { format.with(jpeg: $0, in: offered) }) {
                        ForEach([nil] + PhotoFormat.jpegs(in: offered), id: \.self) { Text($0.map { loc(key: $0) } ?? loc("Off")).tag($0) }
                    }
                } else {
                    SettingPicker(model: model, setting: .quality)
                }
                pickers(.aspectRatio, .colorSpace)
            }
            Section("Color") {
                pickers(.whiteBalance)
                if model.value(of: .whiteBalance)?.name == "Kelvin" { pickers(.kelvin) }
                LabeledContent("From something gray") {
                    if model.purchases.isBasic { PremiumLabel() }
                    Button("Pick in Live View", systemImage: "eyedropper") {
                        guard model.purchases.allows() else { return }
                        neutral.begin()
                        close()
                    }
                    .disabled(!model.hasFrame || neutral.isWorking)
                }
                pickers(.pictureStyle, .autoLighting, .noiseReduction)
            }
            Section("Shooting") { pickers(.drive, .metering, .shutterType, .silentShutter) }
            Section("Focus") { pickers(.focusMode, .focusArea, .continuousFocus) }
            Section("Camera Body") { pickers(.reviewTime, .autoPowerOff) }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 640)
        .disabled(!model.isConnected)
    }

    private func pickers(_ settings: CameraSetting...) -> some View {
        ForEach(settings, id: \.self) { SettingPicker(model: model, setting: $0) }
    }

    private func choice(_ now: String?, _ find: @escaping (String?) -> SettingValue?) -> Binding<String?> {
        Binding(get: { now }, set: { if let value = find($0) { model.set(.quality, to: value) } })
    }
}

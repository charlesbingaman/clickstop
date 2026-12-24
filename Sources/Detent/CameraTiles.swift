import Cameras
import SwiftUI

extension CameraSetting {
    /// What can have a button beside the dials. These are words and change rarely, so they are chosen from a grid.
    static let forTiles: [CameraSetting] = [.quality, .whiteBalance, .drive, .metering, .focusMode, .focusArea, .pictureStyle, .aspectRatio, .shutterType]
    static let standardTiles: [CameraSetting] = [.quality, .whiteBalance, .drive, .metering, .focusMode, .focusArea]

    func symbol(for value: SettingValue?) -> String {
        let name = value?.name ?? ""
        switch self {
        case .quality: return "photo"
        case .whiteBalance:
            return ["Auto": "a.circle", "White Priority": "w.circle", "Daylight": "sun.max", "Shade": "cloud.sun", "Cloudy": "cloud",
                    "Tungsten": "lightbulb", "Fluorescent": "light.panel", "Flash": "bolt", "Kelvin": "thermometer.medium"][name] ?? "square.dashed"
        case .drive:
            if name.contains("Timer") { return "timer" }
            return name.contains("Continuous") ? "square.stack.3d.down.right" : "square"
        case .metering:
            return ["Spot": "camera.metering.spot", "Partial": "camera.metering.partial", "Evaluative": "camera.metering.matrix",
                    "Center-Weighted": "camera.metering.center.weighted"][name] ?? "camera.metering.center.weighted.average"
        case .focusMode: return ["One Shot": "scope", "Servo": "figure.run", "Manual": "hand.draw"][name] ?? "sparkles"
        case .focusArea:
            if name.contains("Zone") { return "rectangle.dashed" }
            return ["Spot": "smallcircle.filled.circle", "1 Point": "square", "Expand Cross": "plus", "Expand Around": "square.grid.3x3",
                    "Face and Tracking": "face.dashed"][name] ?? "viewfinder"
        case .pictureStyle: return "camera.filters"
        case .aspectRatio: return "aspectratio"
        default: return "camera.shutter.button"
        }
    }
}

/// The settings that are words: one button each, which opens all values at once.
struct CameraTiles: View {
    @ObservedObject var model: ShootingModel
    let settings: [CameraSetting]
    /// The tile whose values are open.
    @Binding var open: CameraSetting?
    /// Beside a row of dials, or below a column of them.
    let isRow: Bool
    private static let height: CGFloat = 48, gap: CGFloat = 6

    var body: some View {
        // The longest name has a row to itself where the panel is narrow.
        let wide = isRow ? [] : settings.filter { $0 == .quality }
        let columns = isRow ? (settings.count + 1) / 2 : 2
        VStack(spacing: Self.gap) {
            ForEach(wide, id: \.self, content: tile)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: columns), spacing: Self.gap) {
                ForEach(settings.filter { !wide.contains($0) }, id: \.self, content: tile)
            }
        }
        .frame(minWidth: isRow ? CGFloat(columns) * 92 : nil, maxWidth: isRow ? CGFloat(columns) * 136 : nil)
        .disabled(!model.isConnected)
    }

    private func tile(_ setting: CameraSetting) -> some View {
        let value = model.value(of: setting)
        return Button { open = open == setting ? nil : setting } label: {
            HStack(spacing: 8) {
                Image(systemName: setting.symbol(for: value)).font(.system(size: 15)).foregroundStyle(Theme.soft).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(setting.shortTitle).font(Theme.text(11)).foregroundStyle(Theme.soft)
                    Text(value.map { setting == .quality ? PhotoFormat($0).name : $0.name } ?? "–")
                        .font(Theme.text(13, .medium)).foregroundStyle(Theme.ink).minimumScaleFactor(0.75)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(open == setting ? Theme.raised : Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(setting.key.map { "\(setting.title) (\($0))" } ?? setting.title)
        .accessibilityLabel(setting.title)
        .accessibilityValue(value?.name ?? "")
        .popover(isPresented: Binding(get: { open == setting }, set: { if !$0, open == setting { open = nil } }), arrowEdge: isRow ? .top : .leading) {
            ChoicePopover(model: model, setting: setting) { open = nil }
        }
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
                Button("Pick Something Gray in Live View", systemImage: "eyedropper") {
                    model.neutral.begin()
                    close()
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
                ChoiceButton(title: value.name, symbol: setting.symbol(for: value), isChosen: model.value(of: setting) == value) { model.set(setting, to: value) }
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
                grid([nil] + PhotoFormat.raws(in: offered), now: format.raw) { format.with(raw: $0, in: offered) }
                Text("JPEG").font(.subheadline).foregroundStyle(.secondary).padding(.top, 4)
                grid([nil] + PhotoFormat.jpegs(in: offered), now: format.jpeg) { format.with(jpeg: $0, in: offered) }
            }
        } else {
            Text("The camera did not say which formats it has.").foregroundStyle(.secondary)
        }
    }

    private func grid(_ names: [String?], now: String?, choose: @escaping (String?) -> SettingValue?) -> some View {
        LazyVGrid(columns: ChoiceButton.columns, spacing: 8) {
            ForEach(names, id: \.self) { name in
                let value = choose(name)
                ChoiceButton(title: name ?? "Off", symbol: nil, isChosen: name == now) {
                    if let value { model.set(.quality, to: value) }
                }
                .dimmed(value == nil)
                .help(value == nil ? "This camera has no JPEG of this size together with a RAW." : "")
            }
        }
    }
}

struct ChoiceButton: View {
    static let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    let title: String
    let symbol: String?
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
            .background(isChosen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                        ForEach([nil] + PhotoFormat.raws(in: offered), id: \.self) { Text($0 ?? "Off").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("JPEG", selection: choice(format.jpeg) { format.with(jpeg: $0, in: offered) }) {
                        ForEach([nil] + PhotoFormat.jpegs(in: offered), id: \.self) { Text($0 ?? "Off").tag($0) }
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
                    Button("Pick in Live View", systemImage: "eyedropper") {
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

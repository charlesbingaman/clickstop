import Cameras
import LiveTools
import Manual
import Shortcuts
import SwiftUI
import UniformTypeIdentifiers
import Words

extension CameraSetting {
    /// The dials on screen: the chosen ones, and those that the camera needs now.
    static func dials(_ chosen: [CameraSetting], for camera: CameraStatus) -> [CameraSetting] {
        var dials = chosen
        // It is how the light is changed wherever the camera chooses, so it comes by itself, after what it changes.
        if camera.usesCompensation, !dials.contains(.exposureCompensation) {
            dials.insert(.exposureCompensation, at: dials.lastIndex(where: CameraStatus.exposure.contains).map { $0 + 1 } ?? 0)
        }
        // The temperature appears while the white balance uses it.
        if camera.values[.whiteBalance]?.name == "Kelvin", !dials.contains(.kelvin) { dials.append(.kelvin) }
        return dials
    }

    /// What every photo needs: the exposure, the format, the focus, and one more that depends on the subject.
    static let simpleDials: [CameraSetting] = [.shutterSpeed, .aperture, .iso]

    static func simpleTiles(for use: MainUse) -> [CameraSetting] {
        let own: CameraSetting = switch use {
        case .products, .food, .artwork: .whiteBalance
        // People do not hold still.
        case .portraits, .groups, .importing: .drive
        }
        return [.quality, .focusMode, own]
    }

    /// Everything there is to choose from, what is on screen first. The last order stays for as long as it fits, so that
    /// nothing jumps away from the pointer when it is switched off.
    static func arranged(_ all: [CameraSetting], shown: [CameraSetting], last: [CameraSetting] = []) -> [CameraSetting] {
        Set(last) == Set(all) && last.filter(shown.contains) == shown ? last : shown + all.filter { !shown.contains($0) }
    }

    /// When a dial is there although it is switched off.
    fileprivate var comesByItself: String? {
        switch self {
        case .exposureCompensation: loc("Always there in automatic modes")
        case .kelvin: loc("Always there on Kelvin")
        default: nil
        }
    }
}

/// The shutter in the middle, and beside it the button that opens the choice of dials and buttons.
struct ShutterPanel: View {
    @ObservedObject var model: ShootingModel
    let series: SeriesControl
    @ObservedObject var settings: ScreenSettings
    /// Beside a row of dials. Nil below a column of them.
    let row: ControlRow?
    /// How many of the chosen buttons have room.
    let fits: Int
    /// Where the controls are.
    let side: PanelLayout.Side
    /// While photo info is in the place of the dials, there is nothing to see of a change.
    let canCustomize: Bool

    /// In a row, with the shutter in the middle, and with it at the left where every point counts.
    static let width: CGFloat = 236, tight: CGFloat = 148
    private static let face: CGFloat = 116

    var body: some View {
        let isTight = row?.shutter == Self.tight
        let size: CGFloat = isTight ? 32 : 44
        ShutterButton(model: model, series: series)
            .frame(width: isTight ? Self.face : nil)
            .frame(maxWidth: .infinity, alignment: isTight ? .leading : .center)
            // Laid over, so that it never moves the shutter. At half its height, or in the corner that the circle leaves free.
            .overlay(alignment: isTight ? .topTrailing : .top) {
                if canCustomize { button(size).offset(x: isTight ? 0 : Self.face / 2 + 16 + size / 2, y: isTight ? 0 : (Self.face - size) / 2) }
            }
            .frame(maxHeight: .infinity)
            // From the whole panel, so that it opens over the live view and what it changes stays in sight.
            .matchedPopover(isPresented: Binding(get: { settings.isChoosingControls && canCustomize }, set: { settings.isChoosingControls = $0 }), arrowEdge: edge) {
                ControlChooser(settings: settings, values: model.camera.values, fits: fits)
            }
            .onDisappear { settings.isChoosingControls = false }
    }

    private var edge: Edge {
        switch side {
        case .left: .trailing
        case .right: .leading
        case .bottom: .top
        }
    }

    private func button(_ size: CGFloat) -> some View {
        Button { settings.isChoosingControls.toggle() } label: {
            Image(systemName: "switch.2")
                .font(.system(size: size * 0.38))
                .foregroundStyle(settings.isChoosingControls ? Theme.ink : Theme.soft)
                .frame(width: size, height: size)
                .background(settings.isChoosingControls ? Theme.raised : Theme.panel, in: Circle())
                .edged(size / 2)
                .contentShape(Circle())
        }
        .buttonStyle(.keyed(.plain))
        .tip(loc("Customize Dials and Buttons"), .customizeControls)
        .accessibilityLabel("Customize Dials and Buttons")
    }
}

/// Which dials and buttons are beside the live view, and in which order. Each change shows there at once.
private struct ControlChooser: View {
    static let order = loc("Drag to change the order, or hold Option and press an arrow key.")

    @ObservedObject var settings: ScreenSettings
    let values: [CameraSetting: SettingValue]
    let fits: Int
    @ViewState private var dragged: CameraSetting?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if settings.choices.beganSimple || !settings.choices.showsAllControls {
                AllControlsSwitch(settings: settings).toggleStyle(.switch)
                    .padding(.bottom, settings.choices.showsAllControls ? 14 : 0)
            }
            if settings.choices.showsAllControls { grids }
        }
        .padding(16)
        .frame(width: 384)
    }

    @ViewBuilder private var grids: some View {
        let tiles = settings.choices.tiles
        Group {
            HStack {
                Text("Dials").font(.headline)
                Spacer()
                Button("Reset", action: settings.resetControls)
                    .disabled(settings.hasStandardControls)
                    .help("Shutter, aperture, ISO and compensation, and the six buttons the app comes with")
            }
            ControlGrid(settings: settings, values: values, all: CameraSetting.forDials, path: \.dials, columns: 1, dragged: $dragged).padding(.top, 8)
            Text("Buttons").font(.headline).padding(.top, 18)
            ControlGrid(settings: settings, values: values, all: CameraSetting.forTiles, path: \.tiles, columns: 2, dragged: $dragged).padding(.top, 8)
            Text(fits < tiles.count ? loc("\(Self.order) There is room for the first \(fits) buttons, and More leads to the others.") : Self.order)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
    }
}

/// Few controls, or all of them.
private struct AllControlsSwitch: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        Toggle(isOn: $settings.choices.showsAllControls) {
            Text("All controls")
            Text(settings.choices.showsAllControls ? loc("Off, the screen has only what every photo needs.") : loc("The screen has only what every photo needs. Turn this on to choose dials and buttons yourself."))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The same choice in Settings.
struct ControlSections: View {
    @ObservedObject var settings: ScreenSettings
    let values: [CameraSetting: SettingValue]
    @ViewState private var dragged: CameraSetting?

    var body: some View {
        Section { AllControlsSwitch(settings: settings) }
        if settings.choices.showsAllControls { grids }
    }

    @ViewBuilder private var grids: some View {
        Section("Dials") { ControlGrid(settings: settings, values: values, all: CameraSetting.forDials, path: \.dials, columns: 1, dragged: $dragged) }
        Section {
            ControlGrid(settings: settings, values: values, all: CameraSetting.forTiles, path: \.tiles, columns: 2, dragged: $dragged)
            LabeledContent("Dials and buttons") { Button("Reset", action: settings.resetControls).disabled(settings.hasStandardControls) }
        } header: {
            Text("Buttons")
        } footer: {
            Text(loc("\(ControlChooser.order) All settings are in Camera Settings and in the Camera menu.")).formFooter()
        }
    }
}

extension ScreenSettings {
    fileprivate var hasStandardControls: Bool { choices.dials == CameraSetting.standardDials && choices.tiles == CameraSetting.standardTiles }

    fileprivate func resetControls() {
        change(loc("Reset Dials and Buttons"), isStep: true) { ($0.dials, $0.tiles) = (CameraSetting.standardDials, CameraSetting.standardTiles) }
    }
}

/// Settings that can be switched on and off and dragged into another order.
private struct ControlGrid: View {
    @ObservedObject var settings: ScreenSettings
    /// What the camera is set to, so that a setting has the same symbol here as on its button.
    let values: [CameraSetting: SettingValue]
    let all: [CameraSetting]
    /// Where the chosen ones are kept.
    let path: WritableKeyPath<ScreenChoices, [CameraSetting]>
    let columns: Int
    /// Shared by the grids that are on screen together, so that each knows whether a drag is its own.
    @Binding var dragged: CameraSetting?

    @ViewState private var last: [CameraSetting] = []
    /// Where the dragged one would land.
    @ViewState private var target: Int?
    @ViewState private var width: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private static let height: CGFloat = 36, gap: CGFloat = 6

    private var isDials: Bool { path == \.dials }
    private var shown: [CameraSetting] { settings.choices[keyPath: path] }
    private var order: [CameraSetting] { CameraSetting.arranged(all, shown: shown, last: last) }

    var body: some View {
        let order = order
        let preview = target.flatMap { place in dragged.map { Self.moving($0, to: place, in: order) } } ?? order
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: columns), spacing: Self.gap) {
            ForEach(preview, id: \.self, content: item)
        }
        .animation(reducesMotion ? nil : .snappy(duration: 0.2), value: preview)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
        .onDrop(of: [.utf8PlainText], delegate: GridDrop(
            isOwn: { dragged.map(all.contains) == true },
            moved: { point in target = point.map(place) },
            dropped: {
                if let dragged, let target { keep(Self.moving(dragged, to: target, in: order)) }
                (dragged, target) = (nil, nil)
            }))
    }

    private func item(_ setting: CameraSetting) -> some View {
        let isOn = shown.contains(setting)
        // The camera must stay adjustable.
        let isLast = isDials && shown == [setting]
        return HStack(spacing: 8) {
            Toggle(setting.title, isOn: Binding(get: { isOn }, set: { _ in toggle(setting) })).toggleStyle(.checkbox).labelsHidden()
            if !isDials {
                Image(systemName: setting.symbol(for: values[setting])).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 18)
            }
            Text(setting.shortTitle).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading)
            if let note = setting.comesByItself { Text(note).font(.caption).foregroundStyle(.primary.opacity(0.7)).fixedSize() }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
        .background(isOn ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
        .overlay { if !isOn { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) } }
        .contentShape(Rectangle())
        .onTapGesture { if !isLast { toggle(setting) } }
        .pressedByKeys(corner: 8) { arrow, isMoving in
            guard isMoving else { return false }
            let step = arrow == .up ? -columns : arrow == .down ? columns : arrow.step
            if canMove(setting, step) { move(setting, step) }
            return true
        } press: { toggle(setting) }
        .disabled(isLast)
        .help(isLast ? loc("One dial always stays.") : "")
        .opacity(target != nil && dragged == setting ? 0.4 : 1)
        .onDrag {
            dragged = setting
            let provider = NSItemProvider()
            // Only this app has a use for it.
            provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .ownProcess) { done in
                done(Data(setting.rawValue.utf8), nil)
                return nil
            }
            return provider
        }
        .contextMenu {
            Button("Move Up") { move(setting, -columns) }.disabled(!canMove(setting, -columns))
            Button("Move Down") { move(setting, columns) }.disabled(!canMove(setting, columns))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Move Up") { if canMove(setting, -columns) { move(setting, -columns) } }
        .accessibilityAction(named: "Move Down") { if canMove(setting, columns) { move(setting, columns) } }
    }

    private func toggle(_ setting: CameraSetting) {
        let order = order
        last = order
        let name = shown.contains(setting) ? loc("Hide \(setting.title)") : loc("Show \(setting.title)")
        settings.change(name, isStep: true) { choices in
            let shown = choices[keyPath: path]
            choices[keyPath: path] = order.filter { shown.contains($0) != ($0 == setting) }
        }
    }

    private func canMove(_ setting: CameraSetting, _ by: Int) -> Bool {
        order.firstIndex(of: setting).map { order.indices.contains($0 + by) } == true
    }

    private func move(_ setting: CameraSetting, _ by: Int) {
        guard let place = order.firstIndex(of: setting) else { return }
        keep(Self.moving(setting, to: place + by, in: order))
    }

    private func keep(_ order: [CameraSetting]) {
        last = order
        settings.change(isDials ? loc("Move Dial") : loc("Move Button"), isStep: true) { choices in
            let shown = choices[keyPath: path]
            choices[keyPath: path] = order.filter(shown.contains)
        }
    }

    private static func moving(_ setting: CameraSetting, to place: Int, in order: [CameraSetting]) -> [CameraSetting] {
        var order = order.filter { $0 != setting }
        order.insert(setting, at: min(max(place, 0), order.count))
        return order
    }

    private func place(at point: CGPoint) -> Int {
        let column = min(max(Int(point.x / width * CGFloat(columns)), 0), columns - 1)
        return min(max(Int(point.y / (Self.height + Self.gap)), 0) * columns + column, all.count - 1)
    }
}

/// Follows a drag over the whole grid, because the parts below the pointer move away while it goes on.
private struct GridDrop: DropDelegate {
    let isOwn: () -> Bool
    let moved: (CGPoint?) -> Void
    let dropped: () -> Void

    func validateDrop(info: DropInfo) -> Bool { isOwn() }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isOwn() else { return DropProposal(operation: .forbidden) }
        moved(info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { moved(nil) }

    func performDrop(info: DropInfo) -> Bool {
        guard isOwn() else { return false }
        dropped()
        return true
    }
}

import AppKit
import CanonPTP
import LiveTools
import SwiftUI

/// The shooting screen: live view in the middle, photos and camera controls around it.
struct ShootingView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor
    @ObservedObject private var shoots: ShootBook
    @ObservedObject private var lightroom: LightroomLink
    @ObservedObject private var importer: ImportModel

    @ViewState private var active = CanonProperty.shutterSpeed
    /// Where each dial is, so that scrolling changes the one under the pointer.
    @ViewState private var dialFrames: [CanonProperty: CGRect] = [:]
    @ViewState private var showsTools = false
    @ViewState private var showsSets = false
    @ViewState private var viewerFrame = CGRect.zero

    init(model: ShootingModel, settings: ScreenSettings, input: InputMonitor) {
        self.model = model
        self.settings = settings
        self.input = input
        shoots = model.shoots
        lightroom = model.lightroom
        importer = model.importer
    }

    private var layout: PanelLayout { settings.choices.layout }

    /// In manual exposure the camera ignores compensation, so its place goes to white balance alone.
    private var dials: [CanonProperty] {
        let isManual = model.state.values[.exposureMode] == 3
        return CanonProperty.exposureControls.filter { !(isManual && $0 == .exposureCompensation) }
    }

    var body: some View {
        Group {
            if importer.isOpen {
                ImportView(importer: importer, input: input).onDisappear(perform: listen)
            } else if shoots.isChoosing {
                NewShootView(model: model)
            } else {
                VStack(spacing: 0) {
                    header
                    panels
                        .padding(.horizontal, Theme.gap)
                        .padding(.bottom, Theme.gap)
                }
            }
        }
        .background(Theme.ground)
        .foregroundStyle(Theme.ink)
        .ignoresSafeArea()
        .onAppear(perform: listen)
        .onDisappear(perform: input.stop)
        .onChange(of: settings.choices.tools) { _, tools in model.tools = tools }
        .onChange(of: settings.choices.usesAutofocus) { _, uses in model.usesAutofocus = uses }
    }

    private var header: some View {
        HStack(spacing: 22) {
            ShootMenu(model: model, shoots: shoots, lightroom: lightroom, isOpen: $showsSets)
            ModePicker(model: model)
            Spacer()
            if shoots.current?.sendsToLightroom == true, lightroom.state != .ready, lightroom.waiting > 0 {
                Button { showsSets = true } label: {
                    Text("\(lightroom.waiting) waiting for Lightroom").monospacedDigit().frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.alert)
            }
            if let link = model.link, !link.isFast {
                Label("Slow cable: \(link.name)", systemImage: "cable.connector")
                    .foregroundStyle(Theme.alert)
                    .help("A USB 3 cable and port copy photos faster.")
            }
            Text(model.cameraName ?? "No camera")
            if let left = model.state.values[.availableShots] { Text("\(left) shots left").monospacedDigit() }
            ImportButton(importer: importer)
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(Theme.text(18))
                    .frame(width: 44, height: 44)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.control))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .font(Theme.text(15))
        .foregroundStyle(Theme.soft)
        // Leaves room for the window's own buttons.
        .padding(.leading, 92)
        .padding(.trailing, Theme.gap)
        .frame(height: 60)
    }

    // MARK: Panels

    @ViewBuilder private var panels: some View {
        switch layout {
        case .photosLeft:
            VStack(spacing: 0) {
                HStack(spacing: 0) { photos; edge(.photos, .trailing); viewer }
                edge(.controls, .top)
                controls
            }
        case .photosRight:
            VStack(spacing: 0) {
                HStack(spacing: 0) { viewer; edge(.photos, .leading); photos }
                edge(.controls, .top)
                controls
            }
        case .controlsLeft:
            HStack(spacing: 0) {
                controls
                edge(.controls, .trailing)
                VStack(spacing: 0) { viewer; edge(.photos, .top); photos }
            }
        case .controlsRight:
            HStack(spacing: 0) {
                VStack(spacing: 0) { viewer; edge(.photos, .top); photos }
                edge(.controls, .leading)
                controls
            }
        }
    }

    private func size(_ panel: PanelSizes.Panel) -> CGFloat { settings.choices.sizes.size(panel, in: layout) }

    private func edge(_ panel: PanelSizes.Panel, _ edge: Edge) -> some View {
        PanelEdge(settings: settings, panel: panel, edge: edge)
    }

    private var viewer: some View {
        Viewer(model: model, settings: settings, showsTools: $showsTools)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewerFrame = $0 }
    }

    private var photos: some View {
        PhotoStrip(model: model, settings: settings, marks: model.marks, isVertical: layout.controlsBelow, size: size(.photos))
            .frame(width: layout.controlsBelow ? size(.photos) : nil,
                   height: layout.controlsBelow ? nil : size(.photos))
    }

    private var controls: some View {
        let isRow = layout.controlsBelow
        let arrangement = isRow ? AnyLayout(HStackLayout(spacing: Theme.gap)) : AnyLayout(VStackLayout(spacing: Theme.gap))
        return arrangement {
            ForEach(dials, id: \.self) { property in
                ExposureDial(model: model, property: property, isActive: active == property) {
                    active = property
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dialFrames[property] = $0 }
            }
            shutter.frame(width: isRow ? 176 : nil, height: isRow ? nil : 164)
        }
        .frame(width: isRow ? nil : size(.controls), height: isRow ? size(.controls) : nil)
    }

    private var shutter: some View {
        VStack(spacing: 8) {
            Button { model.takePhoto() } label: {
                Circle()
                    .fill(Theme.accent.opacity(model.isShooting ? 0.5 : 1))
                    .padding(6)
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 5).padding(-5))
                    .padding(5)
                    .frame(width: 116, height: 116)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!model.isConnected || model.isShooting)
            .accessibilityLabel("Take photo")
            HStack(spacing: 8) {
                Text(model.isShooting ? "Shooting" : "Take photo").font(Theme.text(14)).foregroundStyle(Theme.soft)
                KeyCap(key: "Space")
            }
            .fixedSize()
        }
        .opacity(model.isConnected ? 1 : 0.45)
    }

    // MARK: Keys and scrolling

    private func listen() {
        model.tools = settings.choices.tools
        model.usesAutofocus = settings.choices.usesAutofocus
        input.wantsScroll = { dial(at: $0) != nil || turnsLine(at: $0) }
        input.onScroll = { steps, place in
            if turnsLine(at: place) {
                settings.turnLine(by: Double(steps) * 0.25)
                return true
            }
            guard let property = dial(at: place) else { return false }
            active = property
            model.step(property, by: steps)
            return true
        }
        input.onKey = press
        input.start()
    }

    private func dial(at place: CGPoint) -> CanonProperty? {
        shoots.isChoosing ? nil : dials.first { dialFrames[$0]?.contains(place) == true }
    }

    private func turnsLine(at place: CGPoint) -> Bool {
        settings.isEditingLines && !model.isZoomed && settings.selected != nil && !shoots.isChoosing && viewerFrame.contains(place)
    }

    /// Keys that work on the chosen line while lines are being edited.
    private func pressForLines(_ event: NSEvent) -> Bool {
        let turns = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 123: turns ? settings.turnLine(by: 0.1) : settings.nudgeLine(x: -1, y: 0)
        case 124: turns ? settings.turnLine(by: -0.1) : settings.nudgeLine(x: 1, y: 0)
        case 125: settings.nudgeLine(x: 0, y: 1)
        case 126: settings.nudgeLine(x: 0, y: -1)
        case 51, 117: settings.removeLine() // backspace, delete
        case 36, 53: settings.stopEditingLines() // return, escape
        default: return false
        }
        return true
    }

    /// 1 to 9 in the row above the letters.
    private static let numberKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    private func press(_ event: NSEvent) -> Bool {
        guard !shoots.isChoosing else { return false }
        if settings.isEditingLines, !model.isZoomed, pressForLines(event) { return true }
        // Counted from the key's place, because some keyboards need Shift for a digit.
        let number = Self.numberKeys.firstIndex(of: event.keyCode)
        if let set = model.markSet {
            let typed = number.map { "\($0 + 1)" } ?? event.charactersIgnoringModifiers?.uppercased()
            if let button = settings.choices.markSets[set].buttons.first(where: { $0.key == typed }) {
                if !event.isARepeat { model.press(button) }
                return true
            }
            // A digit without a button must not change the shooting mode here.
            if number != nil { return true }
        }
        switch event.keyCode {
        case 123...126 where model.reviewed != nil:
            // Right and down go on along the filmstrip.
            model.reviewNext([124, 125].contains(event.keyCode) ? 1 : -1)
            return true
        case 49: // space
            if !event.isARepeat { model.takePhoto(autofocus: event.modifierFlags.contains(.shift) ? false : nil) }
            return true
        case 124, 126: // right, up
            model.step(active, by: 1)
            return true
        case 123, 125: // left, down
            model.step(active, by: -1)
            return true
        case 53: // escape
            guard showsTools || model.reviewed != nil else { return false }
            if showsTools { showsTools = false } else { model.closeReview() }
            return true
        default:
            break
        }
        guard let key = event.charactersIgnoringModifiers?.uppercased() else { return false }
        if let number {
            guard model.shootingModes.indices.contains(number) else { return false }
            model.set(.exposureMode, to: model.shootingModes[number])
        } else if let set = settings.choices.markSets.firstIndex(where: { $0.key == key }) {
            if !event.isARepeat, !settings.isEditingLines { model.toggleMarking(set) }
        } else if let property = dials.first(where: { $0.key == key }) {
            active = property
        } else if key == "N", shoots.current != nil {
            showsSets = true
        } else if key == "L" {
            if settings.isEditingLines { settings.stopEditingLines() } else { showsTools = false; settings.editLines() }
        } else if key == "T" {
            showsTools.toggle()
        } else if let tool = ([model.zoomTool] + settings.exposureTools + settings.framingTools).first(where: { $0.key == key }) {
            if !event.isARepeat { tool.toggle() }
        } else {
            return false
        }
        return true
    }
}

/// The shooting modes the computer may choose. On a camera with a real mode dial
/// the dial decides, so the mode is only shown.
private struct ModePicker: View {
    @ObservedObject var model: ShootingModel

    var body: some View {
        let modes = model.shootingModes
        let current = model.value(of: .exposureMode)
        if modes.isEmpty {
            if let current {
                Text("Mode \(label(current))").help("Turn the dial on the camera to change the shooting mode.")
            }
        } else {
            HStack(spacing: 4) {
                ForEach(Array(modes.enumerated()), id: \.element) { index, mode in
                    Button { model.set(.exposureMode, to: mode) } label: {
                        Text(label(mode))
                            .font(.system(size: 15, weight: mode == current ? .semibold : .regular))
                            .foregroundStyle(mode == current ? Theme.ink : Theme.soft)
                            .frame(minWidth: 46, minHeight: 44)
                            .background(mode == current ? Theme.key : .clear, in: RoundedRectangle(cornerRadius: Theme.control))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Shooting mode \(label(mode)). Press \(index + 1).")
                    .accessibilityAddTraits(mode == current ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.control))
        }
    }

    private func label(_ mode: UInt32) -> String { ExposureLabel.text(for: mode, of: .exposureMode) }
}

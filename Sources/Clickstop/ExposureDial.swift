import Cameras
import Shortcuts
import SwiftUI
import Words

extension CameraSetting {
    /// What can be on a dial, in the order they are listed: only numbers, which have a before and an after.
    static let forDials: [CameraSetting] = [.shutterSpeed, .aperture, .iso, .exposureCompensation, .kelvin]
    static let standardDials: [CameraSetting] = [.shutterSpeed, .aperture, .iso, .exposureCompensation]

    var title: String {
        switch self {
        case .mode: loc("Shooting Mode")
        case .shutterSpeed: loc("Shutter")
        case .aperture: loc("Aperture")
        case .iso: loc("ISO")
        case .exposureCompensation: loc("Compensation")
        case .whiteBalance: loc("White Balance")
        case .kelvin: loc("Color Temperature")
        case .quality: loc("File Format")
        case .metering: loc("Metering")
        case .drive: loc("Drive")
        case .pictureStyle: loc("Picture Style")
        case .focusMode: loc("Focus Mode")
        case .focusArea: loc("Focus Area")
        case .colorSpace: loc("Color Space")
        case .aspectRatio: loc("Aspect Ratio")
        case .noiseReduction: loc("High ISO Noise Reduction")
        case .autoLighting: loc("Auto Lighting Optimizer")
        case .shutterType: loc("Shutter Type")
        case .silentShutter: loc("Silent Shutter")
        case .continuousFocus: loc("Continuous Focus")
        case .reviewTime: loc("Image Review")
        case .autoPowerOff: loc("Auto Power Off")
        }
    }

    /// For a small button.
    var shortTitle: String {
        switch self {
        case .quality: loc("File Format")
        case .pictureStyle: loc("Style")
        case .noiseReduction: loc("Noise Reduction")
        case .autoLighting: loc("Auto Lighting")
        case .continuousFocus: loc("Continuous AF")
        default: title
        }
    }

    /// For a row of a form, where only the first word has a capital letter.
    var rowTitle: String {
        let words = title.split(separator: " ", maxSplits: 1)
        guard words.count == 2, WordTable.shared.isEnglish else { return title }
        // "ISO" and the like keep their capitals.
        return "\(words[0]) " + words[1].split(separator: " ").map { $0 == $0.uppercased() ? String($0) : $0.lowercased() }.joined(separator: " ")
    }

    /// For a dial with very little room.
    var narrowTitle: String {
        switch self {
        case .exposureCompensation: loc("Comp.")
        case .kelvin: loc("Kelvin")
        default: title
        }
    }

}

/// One camera setting on a lens ring. The ring turns and the blue dot stays: it marks where
/// to read. Scroll over the dial, drag it, tap a value, or press its key and then the arrows.
struct ExposureDial: View {
    @ObservedObject var model: ShootingModel
    let setting: CameraSetting
    let isActive: Bool
    /// Set while a value is being typed, by a double-click or the Return key.
    @Binding var typing: CameraSetting?
    /// Opens the choice of what is beside the live view.
    let customize: () -> Void
    let activate: () -> Void

    @ViewState private var typed = ""
    @FocusState private var hasFocus: Bool

    /// How far a finger moves for one step.
    private let stride: CGFloat = 44
    @ViewState private var dragStart: Int?
    @ViewState private var shift: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.keys) private var keys

    private var choices: [SettingValue] { model.camera.choices[setting] ?? [] }
    /// What the ring carries.
    private var scale: [SettingValue] { model.camera.scale(of: setting) }
    private var index: Int? { model.place(of: setting) }
    private var isAutomatic: Bool { model.isAutomatic(setting) }
    /// Whether this setting alone can be left to the camera, as each can on Fv.
    private var hasAuto: Bool { model.camera.canBeAuto(setting) }
    /// Whether the shooting mode leaves this to the camera, as the aperture on Tv. The dial then turns by itself.
    private var isFloating: Bool { isAutomatic && !hasAuto }
    private var canTurn: Bool { model.camera.canTurn(setting) }
    /// Compensation while everything is set by hand. The dial keeps its place, and says that it does nothing.
    private var isIdle: Bool { setting == .exposureCompensation && model.camera.ignoresCompensation }
    private var mode: String { model.camera.values[.mode]?.name ?? "" }
    private var pitch: CGFloat { setting == .kelvin ? 30 : 44 }

    var body: some View {
        let position = Double(index ?? 0) - shift / stride
        let shown = text(model.inUse(setting))
        GeometryReader { area in
            let shape = DialShape(height: area.size.height)
            if shape.hasMarks {
                DialRing(position: position, marks: marks, value: shown, pitch: pitch, size: area.size, shape: shape,
                         isLive: canTurn || isAutomatic, isActive: isActive && !isIdle)
                    .animation(dragStart != nil || reducesMotion ? nil : .timingCurve(0.3, 1.7, 0.5, 1, duration: 0.17), value: position)
            }
            VStack(spacing: 0) {
                Text(shown)
                    .font(Theme.display(shape.valueSize))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(canTurn || isAutomatic ? Theme.ink : Theme.soft)
                // The name is above the gestures, because it can carry a button.
                Color.clear.frame(height: DialShape.label)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
            .frame(width: area.size.width, height: area.size.height, alignment: .bottom)
        }
        .background(isActive ? Theme.raised : Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCorner))
        .edged()
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { area in
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { place in
                        activate()
                        model.lookedAt(setting)
                        let steps = Int(((place.x - area.size.width / 2) / pitch).rounded())
                        // The large value is not a step, so only it waits for the second click.
                        if steps != 0 { model.step(setting, by: steps) }
                    }
                    .simultaneousGesture(TapGesture(count: 2).onEnded { if canTurn { typing = setting } })
            }
        }
        .overlay(alignment: .bottom) { label }
        .matchedPopover(isPresented: Binding(get: { typing == setting }, set: { if !$0, typing == setting { typing = nil } }), arrowEdge: .leading) { entry }
        .simultaneousGesture(drag)
        .onHover { inside in
            guard inside else { return }
            activate()
            model.lookedAt(setting)
        }
        .help(help)
        .contextMenu {
            if canTurn {
                ForEach(menuValues, id: \.self) { value in Button(value.title) { model.set(setting, to: value) } }
                Divider()
                Button("Type a Value…") { typing = setting }
            }
            if hasAuto, isAutomatic { Button("Lock This Value") { model.lock(setting) } }
            if CameraStatus.exposure.contains(where: model.camera.canBeAuto) { Button("Set All to Auto", action: model.resetExposure) }
            Divider()
            Button("Customize Dials and Buttons…", action: customize)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isFloating ? loc("\(setting.title), Auto") : setting.title)
        .accessibilityValue([text(model.inUse(setting)), note?.text].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(isIdle ? idleHelp : canTurn ? "" : help)
        .accessibilityAdjustableAction { direction in
            model.step(setting, by: direction == .increment ? 1 : -1)
        }
        .accessibilityActions { if hasAuto { Button(isAutomatic ? loc("Lock") : loc("Set to Auto")) { if isAutomatic { model.lock(setting) } else { model.reset(setting) } } } }
    }

    private var label: some View {
        // A narrow dial leaves out the key first, then the words of the note, then part of the name. The sign of a warning stays.
        Group {
            if isIdle {
                ViewThatFits(in: .horizontal) {
                    label(loc("\(setting.title) has no effect in \(mode)"), showsKey: false)
                    label(loc("No effect in \(mode)"), showsKey: false)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    label(setting.title, showsKey: true, showsNote: true)
                    label(setting.title, showsKey: note == nil, showsNote: true)
                    label(setting.title, showsKey: true)
                    label(setting.title, showsKey: false)
                    label(setting.narrowTitle, showsKey: false)
                    // The value says which dial it is, by its "f/" or "1/".
                    if note?.isWarning == true { label(nil, showsKey: false) }
                }
            }
        }
        .frame(height: DialShape.label)
        .padding(.horizontal, 5)
        .padding(.bottom, 6)
        .accessibilityHidden(true)
    }

    private var idleHelp: String {
        mode == "M" ? loc("Everything is set by hand. Set the ISO to Auto, or choose another mode, to use compensation.") : loc("The camera does not use compensation in this mode.")
    }

    /// What a dial says about the camera's own choice.
    private struct Note {
        let text: String
        /// Nothing is left that could make up for more or less light.
        var isWarning = false
    }

    private var note: Note? {
        if setting == .iso, let last = model.lastISO { return Note(text: loc("last \(last)")) }
        guard let end else { return nil }
        if model.camera.lightLimit != nil { return Note(text: end == .most ? loc("may be too dark") : loc("may be too bright"), isWarning: true) }
        return Note(text: endName(end))
    }

    private var end: LightEnd? { isAutomatic ? model.camera.end(of: setting) : nil }

    private func endName(_ end: LightEnd) -> String {
        switch (setting, end) {
        case (.aperture, .most): "widest"
        case (.aperture, .least): "smallest"
        case (.shutterSpeed, .most): "slowest"
        case (.shutterSpeed, .least): "fastest"
        case (_, .most): "highest"
        case (_, .least): "lowest"
        }
    }

    private var help: String {
        if isIdle { return idleHelp }
        let turning = loc("Scroll, drag, or double-click to type a value.")
        guard isAutomatic else { return hasAuto ? turning + loc(" Delete sets it to Auto.") : canTurn ? turning : loc("The camera sets this itself in this shooting mode.") }
        var lines = [hasAuto ? loc("The camera chooses. Turn the dial to lock a value.") : loc("On \(mode) the camera chooses this. It follows the light, your other settings and the compensation.")]
        if let end {
            let value = text(model.inUse(setting)), limit = loc("\(value) is the \(endName(end)) this camera and lens can take.")
            lines.append(model.camera.lightLimit == nil ? limit : limit + (end == .most ? loc(" With less light, photos get too dark.") : loc(" With more light, photos get too bright.")))
        }
        if setting == .iso, let last = model.lastISO { lines.append(loc("This camera does not say which ISO it will take. The last photo had \(last).")) }
        return lines.joined(separator: " ")
    }

    private func sign(isOn: Bool) -> some View {
        Text("Auto").font(Theme.text(11, .semibold))
            .foregroundStyle(isOn ? Theme.onAccent : Theme.soft)
            .fixedSize()
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(isOn ? Theme.mark : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: isOn ? 0 : 1))
    }

    private func label(_ name: String?, showsKey: Bool, showsNote: Bool = false) -> some View {
        HStack(spacing: 7) {
            if let name { Text(name).font(Theme.text(13, .medium)).foregroundStyle(Theme.soft).lineLimit(1).allowsHitTesting(false) }
            if hasAuto {
                // Only ever to Auto, as the trash button on the camera. Turning the dial is what locks a value.
                Button { model.reset(setting) } label: {
                    sign(isOn: isAutomatic)
                        // Larger than it looks, for a finger.
                        .contentShape(Rectangle().inset(by: -12))
                }
                .buttonStyle(.plain)
                .help(isAutomatic ? loc("The camera chooses. Turn the dial to lock a value.") : keys.tip(loc("Let the camera choose again"), .resetValue))
            } else if isFloating {
                // Nothing to switch off here, because the shooting mode decides.
                sign(isOn: true).allowsHitTesting(false)
            }
            if let note, showsNote || note.isWarning {
                HStack(spacing: 3) {
                    if note.isWarning { Image(systemName: "exclamationmark.triangle.fill").imageScale(.small) }
                    if showsNote { Text(note.text).fixedSize() }
                }
                .font(Theme.text(12, .medium))
                .foregroundStyle(note.isWarning ? Theme.alert : Theme.soft)
                .allowsHitTesting(false)
            }
            if showsKey, let command = KeyCommand(setting) { CommandKey(command: command, place: model.desk.current == nil ? .live : .photo) }
        }
    }

    /// The whole list where it is short, or else its full stops.
    private var menuValues: [SettingValue] {
        choices.count <= 16 ? choices : choices.filter { $0.isFullStop(in: setting) && (setting != .kelvin || $0.amount.map { $0.truncatingRemainder(dividingBy: 500) == 0 } == true) }
    }

    private var entry: some View {
        let found = choices.typed(typed, in: setting)
        return VStack(alignment: .leading, spacing: 8) {
            TextField(setting.title, text: $typed, prompt: Text(text(model.value(of: setting))))
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .focused($hasFocus)
                .onSubmit {
                    // Read again, because the text can be newer than this view.
                    let found = choices.typed(typed, in: setting)
                    if let found { model.set(setting, to: found) }
                    if found != nil || typed.isEmpty { typing = nil }
                }
            Text(typed.isEmpty ? loc("Type a value and press Return.") : found.map { loc("Sets \($0.name)") } ?? loc("The camera has no such value."))
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 240)
        .onAppear { typed = ""; hasFocus = true }
    }

    /// Full stops are long and carry a number.
    private var marks: [DialRing.Mark] {
        scale.enumerated().map { index, value in
            let isLong = setting == .kelvin ? index % 5 == 0 : value.isFullStop(in: setting) || index == 0 || index == scale.count - 1
            return DialRing.Mark(isLong: isLong, label: isLong ? text(value) : "")
        }
    }

    private func text(_ value: SettingValue?) -> String { value?.title ?? "–" }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { move in
                guard canTurn, let start = dragStart ?? index else { return }
                if dragStart == nil {
                    dragStart = start
                    activate()
                }
                let wanted = start - Int((move.translation.width / stride).rounded())
                let target = min(max(wanted, 0), scale.count - 1)
                // On Auto, the first step locks a value even where the scale ends.
                if target != index || (isAutomatic && wanted != start) { model.set(setting, to: scale[target]) }
                let rest = move.translation.width + CGFloat(target - start) * stride
                shift = min(max(rest, -stride / 2), stride / 2)
            }
            .onEnded { _ in
                dragStart = nil
                shift = 0
            }
    }
}

/// What fits a dial of this height, from the top down. A small one leaves out the numbers, then the metal, then the marks.
struct DialShape {
    static let label: CGFloat = 22

    let hasMetal: Bool
    let hasNumbers: Bool
    let hasMarks: Bool
    let valueSize: CGFloat

    init(height: CGFloat) {
        hasNumbers = height >= 146
        hasMetal = height >= 112
        hasMarks = height >= 90
        let used = (hasMetal ? 56 : hasMarks ? 32 : 4) + (hasNumbers ? 18 : 0) + Self.label + 6
        valueSize = min(max((height - used) * 0.84, 18), 46)
    }

    /// The top of the marks.
    var face: CGFloat { hasMetal ? 38 : 18 }
}

/// The marks of a dial and its aluminum grip, turned to a position.
private struct DialRing: View, Animatable {
    struct Mark {
        let isLong: Bool
        let label: String
    }

    var position: Double
    let marks: [Mark]
    /// Drawn in large below the marks, which must stay clear of it.
    let value: String
    let pitch: CGFloat
    /// Given from outside, so that a new size always means a new drawing.
    let size: CGSize
    let shape: DialShape
    let isLive: Bool
    let isActive: Bool

    @Environment(\.looked) private var looked

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let radius = max(290, size.width * 0.95)
            let middle = CGPoint(x: size.width / 2, y: shape.face + radius)
            func place(_ distance: CGFloat, _ angle: Double) -> CGPoint {
                CGPoint(x: middle.x + distance * sin(angle), y: middle.y - distance * cos(angle))
            }
            func line(_ angle: Double, from: CGFloat, to: CGFloat) -> Path {
                Path { $0.move(to: place(from, angle)); $0.addLine(to: place(to, angle)) }
            }
            let step = pitch / radius, reach = asin(min(1, size.width / 2 / radius)) + 0.05

            if shape.hasMetal {
                // Bright metal beside a photo would draw the eye, so only the dial in use is lit. On a light panel there is nothing to outshine.
                var metal = context
                metal.opacity = (isActive ? 0.55 : 0.28) + (looked.isDark ? 0 : 0.25)
                grip(metal, size, radius: radius + 12, turn: position * step, reach: reach) { line($0, from: $1, to: $2) }
            }

            let large = context.resolve(Text(value).font(Theme.display(shape.valueSize))).measure(in: size)
            let taken = CGRect(x: middle.x - large.width / 2, y: size.height - 6 - DialShape.label - large.height * 0.86,
                               width: large.width, height: large.height).insetBy(dx: -8, dy: 0)

            for (index, mark) in marks.enumerated() {
                let angle = (Double(index) - position) * step
                guard abs(angle) < reach else { continue }
                // Marks fade as they turn away.
                let fade = 1 - pow(abs(angle) / reach, 3)
                context.stroke(line(angle, from: radius, to: radius - (mark.isLong ? 17 : 10)),
                               with: .color(looked[mark.isLong ? .ink : .line].opacity(fade)), lineWidth: mark.isLong ? 3 : 1.75)
                // The chosen value is already there in large.
                guard shape.hasNumbers, !mark.label.isEmpty, abs(Double(index) - position) > 0.6 else { continue }
                let label = context.resolve(Text(mark.label).font(Theme.display(16)).foregroundColor(looked[.soft]))
                let center = place(radius - 28, angle), space = label.measure(in: size)
                let box = CGRect(x: center.x - space.width / 2, y: center.y - space.height / 2, width: space.width, height: space.height)
                // Half a word at the edge, or one against the large value, is worse than none.
                guard box.minX >= 6, box.maxX <= size.width - 6, !box.intersects(taken) else { continue }
                var turned = context
                turned.translateBy(x: center.x, y: center.y)
                turned.rotate(by: .radians(angle))
                // Fainter than this, the next value could not be read.
                turned.opacity = max(fade, 0.75)
                turned.draw(label, at: .zero)
            }

            let dot = CGRect(x: middle.x - 5, y: 4, width: 10, height: 10)
            context.fill(Path(ellipseIn: dot), with: .color(looked[isLive ? .accent : .line]))
            context.stroke(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(looked[.ink].opacity(isLive ? 1 : 0.4)), lineWidth: 1.5)
        }
        .accessibilityHidden(true)
    }

    /// Ridges of bright aluminum, lit from the left.
    private func grip(_ context: GraphicsContext, _ size: CGSize, radius: CGFloat, turn: Double, reach: Double,
                      line: (Double, CGFloat, CGFloat) -> Path) {
        var band = Path()
        band.addArc(center: CGPoint(x: size.width / 2, y: shape.face - 12 + radius), radius: radius,
                    startAngle: .radians(-.pi / 2 - reach), endAngle: .radians(-.pi / 2 + reach), clockwise: false)
        let light = Gradient(stops: [.init(color: Color(white: 0.38), location: 0), .init(color: Color(white: 0.96), location: 0.3),
                                     .init(color: Color(white: 0.72), location: 0.55), .init(color: Color(white: 0.3), location: 1)])
        context.stroke(band, with: .linearGradient(light, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), lineWidth: 7)
        let ridge = 7 / radius
        var angle = -reach - turn.truncatingRemainder(dividingBy: ridge)
        while angle < reach {
            context.stroke(line(angle, radius + 3.5, radius - 3.5), with: .color(.black.opacity(0.62)), lineWidth: 2.4)
            angle += ridge
        }
    }
}

import Cameras
import SwiftUI
import Words

/// Focusing from the Mac: at a place in the picture, or in small steps of the lens.
@MainActor
final class FocusControl: ObservableObject {
    enum Result { case working, focused, failed }

    /// Whether the focus bar is under the live view.
    @Published var isOpen = false {
        didSet { if !isOpen { nearMark = nil } }
    }
    @Published var step = FocusStep.small {
        // Steps of different sizes cannot be added up.
        didSet { if step != oldValue { nearMark = nil } }
    }
    @AppStorage("focusMagnifies", store: Storage.defaults) var magnifies = true
    /// Where the camera was last told to focus.
    @Published private(set) var target: (place: CGPoint, result: Result)?
    /// How far the lens has moved, in steps. Turns the ring on screen.
    @Published private(set) var position = 0
    /// The position at the nearest point of a focus stack.
    @Published private(set) var nearMark: Int?
    /// Whether the lens is on its way back to the start of a stack.
    @Published private(set) var isReturning = false

    weak var model: ShootingModel?
    private(set) var lastPlace: CGPoint?
    private var aim: Task<Void, Never>?
    private var moves: [(step: FocusStep, direction: FocusDirection)] = []
    private var mover: Task<Void, Never>?
    private var calm: Task<Void, Never>?
    private var hasMagnified = false

    var canAim: Bool { model?.camera.abilities.contains(.focusPoint) == true }
    var canMove: Bool { model?.camera.abilities.contains(.focusSteps) == true }

    /// Whether the lens still has a way to go.
    var isMoving: Bool { mover != nil || isReturning }

    // MARK: At a place

    /// - Parameter place: as fractions of the whole picture.
    func focus(at place: CGPoint) {
        guard let model, let camera = model.remote, canAim, !model.isShooting, !model.series.isRunning else { return }
        lastPlace = place
        aim?.cancel()
        target = (place, .working)
        aim = Task {
            do {
                let result = try await camera.focus(at: model.turn.sent(place))
                guard !Task.isCancelled else { return }
                target = (place, result == .notFocused ? .failed : .focused)
            } catch {
                guard !Task.isCancelled else { return }
                target = (place, .failed)
                model.report(loc("The camera did not focus there. \(error.localizedDescription)"))
            }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { target = nil }
        }
    }

    /// The live view was turned, and the places move with the picture.
    func move(places moved: (CGPoint) -> CGPoint) {
        lastPlace = lastPlace.map(moved)
        target = target.map { (moved($0.place), $0.result) }
    }

    func focusAgain() { focus(at: lastPlace ?? CGPoint(x: 0.5, y: 0.5)) }

    // MARK: In steps

    /// - Parameter steps: positive moves away from the camera.
    func move(_ steps: Int, _ size: FocusStep? = nil) {
        guard steps != 0, let model, model.isConnected, canMove, !model.series.isRunning, !isReturning else { return }
        let size = size ?? step, direction: FocusDirection = steps > 0 ? .far : .near
        if size != step { nearMark = nil }
        // Turning back takes effect at once, and a long scroll does not run on after the finger stops.
        moves.removeAll { $0.direction != direction }
        moves += Array(repeating: (size, direction), count: min(abs(steps), max(0, 12 - moves.count)))
        guard mover == nil else { return }
        mover = Task {
            await magnify()
            while !moves.isEmpty, await carryOut(moves.removeFirst()) {}
            moves.removeAll()
            mover = nil
            relax()
        }
    }

    private func carryOut(_ move: (step: FocusStep, direction: FocusDirection)) async -> Bool {
        guard let model, let camera = model.remote else { return false }
        do {
            try await camera.moveFocus(move.step, move.direction)
            position += move.direction == .far ? 1 : -1
            return true
        } catch {
            model.report(loc("The lens did not move. Set its switch to AF, so that the camera can turn it. \(error.localizedDescription)"))
            return false
        }
    }

    private func magnify() async {
        calm?.cancel()
        guard magnifies, let model, !model.isZoomed else { return }
        await model.zoom(to: ShootingModel.zoomFactors[0], at: lastPlace)
        hasMagnified = model.isZoomed
    }

    /// Shows the whole picture again soon after the last step.
    private func relax() {
        calm?.cancel()
        guard hasMagnified else { return }
        calm = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let model else { return }
            hasMagnified = false
            await model.zoom(to: nil, at: nil)
        }
    }

    // MARK: Marking a stack

    func markNear() { nearMark = position }

    /// Turns the way between the marks into a focus stack and brings the lens back to its start.
    func markFar() {
        guard let nearMark, nearMark != position, let model else { return }
        let way = position - nearMark
        self.nearMark = nil
        var plan = model.series.plan
        plan.shot = .stack
        plan.stackStep = step
        plan.stackDirection = way > 0 ? .far : .near
        plan.stackSpacing = max(1, Int((Double(abs(way)) / 60).rounded(.up)))
        plan.stackCount = abs(way) / plan.stackSpacing + 1
        model.series.plan = plan
        let back = plan.stackDirection.opposite
        moves.removeAll()
        isReturning = true
        let previous = mover
        Task {
            await previous?.value
            // Counted only now, because a last step may still have been on its way.
            moves = Array(repeating: (step, back), count: abs(position - nearMark))
            while !moves.isEmpty, await carryOut(moves.removeFirst()) {}
            moves.removeAll()
            isReturning = false
            relax()
            isOpen = false
            model.series.isOpen = model.isConnected
        }
    }

    func reset() {
        aim?.cancel()
        moves.removeAll()
        target = nil
        nearMark = nil
        lastPlace = nil
        hasMagnified = false
    }
}

/// Takes the touches on the live view: tap to focus, pinch to zoom, drag to move the zoomed part.
/// Also draws where the camera is focusing.
struct LiveTouch: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var focus: FocusControl
    @ObservedObject var neutral: NeutralPicker
    let showsFrames: Bool
    /// Takes the next tap instead of the focus.
    var onPlace: ((CGPoint) -> Void)?

    @ViewState private var panStart: CGPoint?

    var body: some View {
        GeometryReader { space in
            ZStack {
                // The mark of the last tap stands for the camera's own, which would double it.
                if showsFrames, !model.isZoomed, focus.target == nil { FocusFrames(live: model.live) }
                if let target = focus.target { mark(target, in: space.size) }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { touch(CGPoint(x: $0.x / space.size.width, y: $0.y / space.size.height)) }
                    .gesture(pan(in: space.size))
                    .simultaneousGesture(MagnifyGesture().onEnded { pinch in
                        let place = whole(CGPoint(x: pinch.startAnchor.x, y: pinch.startAnchor.y))
                        if pinch.magnification > 1.15, let more = model.nextZoom { Task { await model.zoom(to: more, at: place) } }
                        if pinch.magnification < 0.85, model.isZoomed { Task { await model.zoom(to: model.previousZoom, at: model.zoomCenter) } }
                    })
                    .pointerCross(neutral.isPicking || onPlace != nil)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live view")
        .accessibilityAction(named: "Focus in the middle") { focus.focus(at: CGPoint(x: 0.5, y: 0.5)) }
    }

    /// From a place in the part on screen to one in the whole picture.
    private func whole(_ place: CGPoint) -> CGPoint {
        guard model.isZoomed else { return place }
        let side = 1 / model.zoomFactor, center = model.zoomCenter
        return CGPoint(x: center.x + (place.x - 0.5) * side, y: center.y + (place.y - 0.5) * side)
    }

    private func touch(_ place: CGPoint) {
        if let onPlace { onPlace(place) } else if neutral.isPicking { neutral.pick(at: place, on: model) } else { focus.focus(at: whole(place)) }
    }

    private func pan(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard model.isZoomed else { return }
                let start = panStart ?? model.zoomCenter
                panStart = start
                model.moveZoom(to: CGPoint(x: start.x - value.translation.width / size.width / model.zoomFactor,
                                           y: start.y - value.translation.height / size.height / model.zoomFactor))
            }
            .onEnded { _ in panStart = nil }
    }

    private func mark(_ target: (place: CGPoint, result: FocusControl.Result), in size: CGSize) -> some View {
        var place = target.place
        if model.isZoomed {
            place.x = 0.5 + (place.x - model.zoomCenter.x) * model.zoomFactor
            place.y = 0.5 + (place.y - model.zoomCenter.y) * model.zoomFactor
        }
        let color: Color = switch target.result {
        case .working: .white
        case .focused: .green
        case .failed: .orange
        }
        return RoundedRectangle(cornerRadius: 6)
            // A broken line, so that the color is not the only sign.
            .strokeBorder(color, style: StrokeStyle(lineWidth: 2.5, dash: target.result == .failed ? [8, 6] : []))
            .shadow(color: .black.opacity(0.6), radius: 2)
            .frame(width: 72, height: 72)
            .position(x: place.x * size.width, y: place.y * size.height)
    }
}

private extension View {
    @ViewBuilder func pointerCross(_ isOn: Bool) -> some View {
        if #available(macOS 15, *) { pointerStyle(isOn ? .rectSelection : .default) } else { self }
    }
}

/// The camera's own focus areas, drawn again for each frame.
private struct FocusFrames: View {
    @ObservedObject var live: LivePicture

    var body: some View {
        Canvas { context, size in
            for frame in live.focus where frame.state != .idle {
                let area = CGRect(x: frame.area.minX * size.width, y: frame.area.minY * size.height,
                                  width: frame.area.width * size.width, height: frame.area.height * size.height)
                let isSharp = frame.state == .focused || frame.state == .tracking
                let path = Path(roundedRect: area, cornerRadius: 4)
                context.stroke(path, with: .color(.black.opacity(0.5)), lineWidth: isSharp ? 4 : 3)
                context.stroke(path, with: .color(isSharp ? .green : .white), lineWidth: isSharp ? 2 : 1)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Moves the lens from under the picture. Scrolling over the live view does the same.
struct FocusBar: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var focus: FocusControl

    var body: some View {
        HStack(spacing: 14) {
            Picker("Step", selection: $focus.step) {
                ForEach(FocusStep.allCases, id: \.self) { Text($0.rawValue.prefix(1)).tag($0).accessibilityLabel(loc(key: $0.rawValue)) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("How far the lens moves with each step: small, medium or large")
            HStack(spacing: 6) {
                stepButton("Nearer", "minus", -1)
                FocusRing(focus: focus).frame(minWidth: 90, maxWidth: 190).frame(height: 40)
                stepButton("Farther", "plus", 1)
            }
            if focus.canAim {
                Button("Autofocus", systemImage: ToolSymbol.autofocus, action: focus.focusAgain).fixedSize().help("Focus where you last tapped, or in the middle")
            }
            if model.purchases.isBasic {
                Button(action: model.purchases.offer) { HStack(spacing: 6) { Text("Focus Stack"); PremiumLabel() } }.fixedSize().help(loc("Focus stacks. \(Premium.needed)"))
            } else {
                stackButton.fixedSize()
            }
            Menu("More", systemImage: "ellipsis.circle") {
                Toggle("Magnify While Focusing", isOn: Binding(get: { focus.magnifies }, set: { focus.objectWillChange.send(); focus.magnifies = $0 }))
                SettingPicker(model: model, setting: .focusArea, isInMenu: true)
                SettingPicker(model: model, setting: .focusMode, isInMenu: true)
            }
            .menuStyle(.button).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
            Button("Done") { focus.isOpen = false }.buttonStyle(.keyed(.borderedProminent)).fixedSize()
        }
        // In a small window the ring gives way, not the words.
        .buttonStyle(.keyed(.borderless))
        .controlSize(.large)
        .disabled(focus.isReturning)
        .padding(.horizontal, 16)
        .frame(height: 56)
        .floatingGlass(in: Capsule())
    }

    @ViewBuilder private var stackButton: some View {
        if let near = focus.nearMark {
            Button(loc("Set End (\(abs(focus.position - near)))"), action: focus.markFar).monospacedDigit()
                .disabled(focus.position == near)
                .help("Move the lens to the last sharp plane, then press this. The stack covers everything in between.")
        } else {
            Button("Set Stack Start", action: focus.markNear)
                .help("Move the lens to the first plane that should be sharp, then press this to begin a focus stack.")
        }
    }

    private func stepButton(_ name: String, _ symbol: String, _ steps: Int) -> some View {
        Button { focus.move(steps) } label: { Image(systemName: symbol).frame(width: 36, height: 44).contentShape(Rectangle()) }
            .buttonRepeatBehavior(.enabled)
            .help(steps < 0 ? loc("Nearer (comma)") : loc("Farther (period)"))
            .accessibilityLabel(name)
    }
}

/// A focus ring without numbers, because lenses do not say where they are.
private struct FocusRing: View {
    @ObservedObject var focus: FocusControl
    @ViewState private var sent = 0
    private let pitch: CGFloat = 11

    @Environment(\.looked) private var looked

    var body: some View {
        Canvas { context, size in
            let shift = CGFloat(focus.position) * pitch
            let first = Int(((shift - size.width / 2) / pitch).rounded(.up)), last = Int(((shift + size.width / 2) / pitch).rounded(.down))
            for mark in first...max(first, last) {
                let x = size.width / 2 + CGFloat(mark) * pitch - shift
                let isLong = mark % 5 == 0
                let fade = 1 - abs(x - size.width / 2) / (size.width / 2)
                context.fill(Path(CGRect(x: x - 1, y: isLong ? 8 : 13, width: 2, height: size.height - (isLong ? 16 : 26))),
                             with: .color(looked[.ink].opacity(0.25 + 0.6 * fade)))
            }
            if let near = focus.nearMark {
                let x = min(max(size.width / 2 + CGFloat(near) * pitch - shift, 2), size.width - 2)
                context.fill(Path(CGRect(x: x - 1.5, y: 2, width: 3, height: size.height - 4)), with: .color(.orange))
            }
            context.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 4, y: 0, width: 8, height: 8)), with: .color(looked[.mark]))
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { value in
                // The ring follows the finger, so dragging to the left goes farther.
                let wanted = -Int((value.translation.width / pitch).rounded())
                focus.move(wanted - sent)
                sent = wanted
            }
            .onEnded { _ in sent = 0 })
        .help("Drag, scroll over the picture, or press comma and period. Shift takes large steps.")
        .accessibilityElement()
        .accessibilityLabel("Focus")
        .accessibilityAdjustableAction { focus.move($0 == .increment ? 1 : -1) }
    }
}

/// A setting as a standard menu, for the ones that are not on a dial.
struct SettingPicker: View {
    @ObservedObject var model: ShootingModel
    let setting: CameraSetting
    var isInMenu = false

    var body: some View {
        let choices = model.camera.choices[setting] ?? []
        let title = isInMenu ? setting.title : setting.rowTitle
        if choices.isEmpty {
            if let value = model.value(of: setting) { LabeledContent(title, value: value.title) }
        } else {
            Picker(title, selection: model.choice(of: setting)) {
                ForEach(choices, id: \.self) { Text($0.title).tag(SettingValue?.some($0)) }
            }
        }
    }
}

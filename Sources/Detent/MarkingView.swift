import AppKit
import LiveTools
import Shoots
import SwiftUI

extension PhotoMarks.Color {
    /// The colors Lightroom uses for its labels.
    var shade: Color {
        let mix = mix
        return Color(red: mix.red, green: mix.green, blue: mix.blue)
    }

    /// The same for drawing.
    var ink: CGColor {
        let mix = mix
        return CGColor(srgbRed: mix.red, green: mix.green, blue: mix.blue, alpha: 1)
    }

    private var mix: (red: Double, green: Double, blue: Double) {
        switch self {
        case .red: return (0.90, 0.30, 0.28)
        case .yellow: return (0.93, 0.79, 0.25)
        case .green: return (0.36, 0.75, 0.36)
        case .blue: return (0.33, 0.55, 0.93)
        case .purple: return (0.65, 0.45, 0.88)
        }
    }
}

extension ScreenChoices {
    /// The marking buttons that belong on this screen, with their places in the list of all.
    func markSets(in place: MarkLook.Place) -> [(index: Int, set: MarkSet)] {
        markSets.enumerated().filter { $0.element.look.places.contains(place) }.map { ($0.offset, $0.element) }
    }
}

/// The buttons beside the photos that switch marking on.
struct MarkSwitches: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let place: MarkLook.Place
    /// How high the filmstrip beside them is. Nil above photos that run downwards.
    let height: CGFloat?

    /// A finger needs this much.
    private static let side: CGFloat = 44, gap: CGFloat = 6

    var body: some View {
        let sets = settings.choices.markSets(in: place), columns = columns(sets.count)
        GlassGroup(spacing: 4) {
            Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
                ForEach(Array(stride(from: 0, to: sets.count, by: columns)), id: \.self) { start in
                    GridRow { ForEach(sets[start..<min(start + columns, sets.count)], id: \.index) { button($0.index, $0.set, hasName: columns < 3) } }
                }
            }
        }
        // With names as long as there are few.
        .frame(width: height == nil ? nil : columns < 3 ? 128 : CGFloat(columns) * (columns == 3 ? 64 : Self.side) + CGFloat(columns - 1) * Self.gap)
    }

    /// As many rows as fit beside the filmstrip, or three in a row above the photos.
    private func columns(_ count: Int) -> Int {
        guard let height else { return min(max(count, 1), 3) }
        let rows = max(Int((height + Self.gap) / (Self.side + Self.gap)), 1)
        return max((count + rows - 1) / rows, 1)
    }

    private func button(_ index: Int, _ set: MarkSet, hasName: Bool) -> some View {
        let isOn = desk.markSet == index
        return Button { desk.toggleMarking(index) } label: {
            // In a narrow strip the icon stands alone. The name is in the tip.
            ViewThatFits(in: .horizontal) {
                if hasName {
                    HStack(spacing: 6) { Image(systemName: set.symbol); Text(set.name).fixedSize(); KeyCap(key: set.key) }
                    HStack(spacing: 6) { Image(systemName: set.symbol); Text(set.name).fixedSize() }
                }
                HStack(spacing: 6) { Image(systemName: set.symbol); KeyCap(key: set.key) }
                Image(systemName: set.symbol)
            }
            .font(Theme.text(13, .medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: height == nil ? Self.side : .infinity)
            .foregroundStyle(isOn ? AnyShapeStyle(Theme.ground) : AnyShapeStyle(.primary))
            .contentShape(Rectangle())
            .floatingGlass(in: RoundedRectangle(cornerRadius: 14), fill: isOn ? AnyShapeStyle(Theme.ink.opacity(0.85)) : nil, isInteractive: true)
        }
        .buttonStyle(.plain)
        .disabled(desk.items.isEmpty)
        .help("\(set.name): mark photos (\(set.key)). Control-click to change it.")
        .accessibilityLabel(set.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu { Button("Edit \(set.name)…", systemImage: "pencil") { settings.editedMarkSet = index } }
    }
}

/// Where the photo on show is in its strip, so that the marking buttons can lie on it.
struct CurrentPhotoFrame: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

extension View {
    /// Puts the marking buttons on the photo on show in this strip. They are one view that goes from photo to photo,
    /// because making them again for each would hold up the arrow keys.
    /// - Parameter label: the height of the words below the photos in a row. Nil for a column, where the photos have no room to grow:
    ///   each has its name below it, and they are as wide as the column.
    func markingZones(_ desk: PhotoDesk, _ settings: ScreenSettings, above label: CGFloat?) -> some View {
        overlayPreferenceValue(CurrentPhotoFrame.self, alignment: .topLeading) { photo in
            GeometryReader { space in
                if let photo {
                    StripZones(desk: desk, settings: settings, photo: space[photo],
                               room: label.map { CGSize(width: space.size.width, height: space.size.height - $0) })
                }
            }
        }
    }
}

extension MarkSet {
    /// With columns of the same width, if on a photo as narrow as this one of them would be too small for a finger.
    func fitted(to width: CGFloat) -> MarkSet {
        guard let least = zones.map(\.width).min(), least * width < 44 else { return self }
        var set = self
        set.splitX = layout.evenSplit.x
        return set
    }
}

private struct StripZones: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let photo: CGRect
    let room: CGSize?

    var body: some View {
        if let index = desk.markSet, settings.choices.markSets.indices.contains(index), let item = desk.current {
            let set = settings.choices.markSets[index].fitted(to: photo.width), place = room.map { MarkZones.place(on: photo, in: $0, for: set.zones) } ?? photo
            MarkZones(desk: desk, marks: desk.marks, set: set, item: item)
                .frame(width: place.width, height: place.height)
                .contextMenu {
                    Button("Edit \(set.name)…", systemImage: "pencil") { settings.editedMarkSet = index }
                    Button("Stop Marking") { desk.stopMarking() }
                }
                .offset(x: place.minX, y: place.minY)
        }
    }
}

/// The photo on show in the filmstrip, divided into buttons. Touch anywhere in a zone, or press its key.
/// The large photo stays free, so that it can be judged.
struct MarkZones: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook
    let set: MarkSet
    let item: CullItem

    @ViewState private var hovered: Int?
    @ViewState private var pressed: Int?
    @ViewState private var holding: Task<Void, Never>?
    @ViewState private var hasHeld = false
    @ViewState private var hasMoved = false

    static let gap: CGFloat = 4

    var body: some View {
        ZoneTile(item: item, loader: desk.loader, isRejected: marks[item.id].flag == .reject, turn: marks.turn(of: item.id)) { size in
            let frames = set.zones.map { Self.frame(of: $0, in: size, gap: Self.gap) }
            let detail = MarkLabel.Detail.most(for: set, marks[item.id], in: frames.map(\.width))
            ForEach(Array(set.zones.enumerated()), id: \.offset) { index, zone in
                let frame = frames[index]
                self.zone(index, zone, frame.width, detail).frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 6)
        .onDisappear { holding?.cancel() }
    }

    /// Half the gap from the edge, and the whole of it from each other.
    static func frame(of zone: ZoneLayout.Zone, in room: CGSize, gap: CGFloat = 8) -> CGRect {
        let (width, height) = (max(room.width - gap, 0), max(room.height - gap, 0))
        return CGRect(x: gap / 2 + zone.x * width, y: gap / 2 + zone.y * height, width: zone.width * width, height: zone.height * height)
            .insetBy(dx: gap / 2, dy: gap / 2)
    }

    /// The place of the photo, or more where its zones would be too small for a finger. It then covers a little of the photos beside it.
    static func place(on photo: CGRect, in room: CGSize, for zones: [ZoneLayout.Zone]) -> CGRect {
        let least = CGSize(width: 48, height: 44)
        let height = min(max(photo.height, least.height / (zones.map(\.height).min() ?? 1)), room.height)
        let width = min(max(photo.width, least.width / (zones.map(\.width).min() ?? 1), height * photo.width / max(photo.height, 1)), room.width)
        return CGRect(x: min(max(photo.midX - width / 2, 0), room.width - width), y: min(max(photo.midY - height / 2, 0), room.height - height),
                      width: width, height: height)
    }

    private func zone(_ index: Int, _ zone: ZoneLayout.Zone, _ width: CGFloat, _ detail: MarkLabel.Detail) -> some View {
        let button = set.buttons[index], marks = self.marks[item.id]
        let isVisible = set.look.showing != .pointing || hovered == index || pressed == index
        return ZoneFace(button: button, marks: marks, look: set.look, zone: zone, width: width, detail: detail, isVisible: isVisible,
                        isLit: hovered == index || pressed == index)
            .scaleEffect(pressed == index ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: isVisible)
            .contentShape(Rectangle())
            .help(button.words)
            .onHover { inside in
                if inside { hovered = index } else if hovered == index { hovered = nil }
            }
            .gesture(touch(index, button))
            .accessibilityElement()
            .accessibilityLabel(button.title(for: marks))
            .accessibilityHint(button.words)
            .accessibilityAddTraits(button.isOn(marks) ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { press(button) }
            .accessibilityAction(named: "Hold") { press(button, isHeld: true) }
    }

    /// A tap marks, holding does the second thing, and a drag across goes to the next photo,
    /// so that a finger never has to leave the strip.
    private func touch(_ index: Int, _ button: MarkButton) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { drag in
                guard !hasMoved else { return }
                if hypot(drag.translation.width, drag.translation.height) > 8 {
                    holding?.cancel()
                    pressed = nil
                    hasMoved = true
                } else if pressed == nil, !hasHeld {
                    pressed = index
                    guard !button.hold.isEmpty else { return }
                    holding = Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        guard !Task.isCancelled else { return }
                        hasHeld = true
                        pressed = nil
                        press(button, isHeld: true)
                    }
                }
            }
            .onEnded { drag in
                holding?.cancel()
                defer { (pressed, hasMoved, hasHeld) = (nil, false, false) }
                guard hasMoved else {
                    if !hasHeld { press(button) }
                    return
                }
                let travel = drag.translation
                if abs(travel.width) > 40, abs(travel.width) > abs(travel.height) { desk.next(travel.width < 0 ? 1 : -1) }
            }
    }

    private func press(_ button: MarkButton, isHeld: Bool = false) {
        desk.press(button, isHeld: isHeld)
        // Felt on a trackpad, where there is one.
        if set.look.taps { NSHapticFeedbackManager.defaultPerformer.perform(isHeld ? .levelChange : .generic, performanceTime: .now) }
    }
}

/// A small photo with zones on it.
private struct ZoneTile<Zones: View>: View {
    let item: CullItem?
    let loader: PhotoLoader
    var isRejected = false
    var turn = LiveTurn.none
    @ViewBuilder let zones: (CGSize) -> Zones

    var body: some View {
        GeometryReader { room in
            ZStack {
                Theme.panel
                if let item {
                    // Zones that need more room still lie on the photo, whose edges can be seen in the large one.
                    PhotoThumb(item: item, loader: loader, turn: turn).opacity(isRejected ? 0.38 : 1).id(item.id)
                        .frame(width: max(room.size.width, room.size.height * 1.5), height: max(room.size.height, room.size.width / 1.5))
                }
            }
            .frame(width: room.size.width, height: room.size.height)
            GlassGroup { ZStack(alignment: .topLeading) { zones(room.size) } }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.control))
        .overlay { RoundedRectangle(cornerRadius: Theme.control).strokeBorder(.tint, lineWidth: 3).allowsHitTesting(false) }
    }
}

/// What the marking buttons look like in the filmstrip, for the editor.
struct ZoneSample: View {
    let set: MarkSet
    let item: CullItem?
    let loader: PhotoLoader

    var body: some View {
        ZoneTile(item: item, loader: loader) { size in
            let frames = set.zones.map { MarkZones.frame(of: $0, in: size, gap: MarkZones.gap) }
            let detail = MarkLabel.Detail.most(for: set, PhotoMarks(), in: frames.map(\.width))
            ForEach(Array(set.zones.enumerated()), id: \.offset) { index, zone in
                let frame = frames[index]
                ZoneFace(button: set.buttons[index], marks: PhotoMarks(), look: set.look, zone: zone, width: frame.width, detail: detail)
                    .frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One zone of a small photo.
private struct ZoneFace: View {
    let button: MarkButton
    let marks: PhotoMarks
    let look: MarkLook
    let zone: ZoneLayout.Zone
    let width: CGFloat
    let detail: MarkLabel.Detail
    var isVisible = true
    var isLit = false

    var body: some View {
        ZoneOutline(strength: isVisible ? look.outline : 0, corner: 5, isLit: isLit)
            .overlay(alignment: zone.corner) {
                // Taken away and not just made clear, because glass shows even then.
                if isVisible {
                    MarkLabel(button: button, marks: marks, look: look, small: (detail, width - 2 * MarkLabel.edge)).padding(MarkLabel.edge).transition(.opacity)
                }
            }
    }
}

extension ZoneLayout.Zone {
    /// At the outer edge, away from faces.
    var corner: Alignment {
        switch side {
        case .left: return isTop ? .topLeading : .bottomLeading
        case .middle: return isTop ? .top : .bottom
        case .right: return isTop ? .topTrailing : .bottomTrailing
        }
    }
}

/// Only a line, so that the photo can be judged through it.
struct ZoneOutline: View {
    let strength: Double
    var corner: CGFloat = 24
    var isLit = false
    var isChosen = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        shape.fill(.white.opacity(isLit ? 0.1 : 0.001))
            .overlay {
                if isChosen { shape.strokeBorder(.tint, lineWidth: 3) } else {
                    // The dark edge keeps the line visible on a white picture.
                    shape.strokeBorder(.white.opacity(strength), lineWidth: 1).shadow(color: .black.opacity(strength), radius: 1)
                }
            }
    }
}

/// What a zone does, on glass.
struct MarkLabel: View {
    let button: MarkButton
    let marks: PhotoMarks
    let look: MarkLook
    /// On a photo in the filmstrip it is half as high as in the editor, and says as much as there is room for.
    var small: (detail: Detail, width: CGFloat)?

    /// Between a zone's edge and its label in the filmstrip.
    static let edge: CGFloat = 2

    /// What a small label shows.
    struct Detail: Equatable {
        var hasSymbol = false, hasName = false, hasKey = false

        /// As much as fits in every zone, because labels of different kinds side by side are hard to compare.
        @MainActor static func most(for set: MarkSet, _ marks: PhotoMarks, in widths: [CGFloat]) -> Detail {
            let hasOwnNames = set.buttons.contains { !$0.label.isEmpty }
            let all = [Detail(hasSymbol: true, hasName: true, hasKey: true), Detail(hasName: true, hasKey: true), Detail(hasSymbol: true, hasName: true),
                       Detail(hasName: true), Detail(hasSymbol: true, hasKey: true), Detail(hasSymbol: true)]
            return all.first { detail in
                switch set.look.labels {
                // The key matters more than the name, unless the photographer chose the name.
                case .full: guard detail.hasKey || hasOwnNames && !detail.hasSymbol else { return false }
                case .name: guard !detail.hasKey else { return false }
                case .symbol: guard detail == Detail(hasSymbol: true) else { return false }
                }
                return zip(set.buttons, widths).allSatisfy { detail.width(of: $0, marks, set.look) <= $1 - 2 * MarkLabel.edge }
            } ?? Detail(hasSymbol: true)
        }

        @MainActor private func width(of button: MarkButton, _ marks: PhotoMarks, _ look: MarkLook) -> CGFloat {
            let size = MarkLabel.smallText(look), font = NSFont.systemFont(ofSize: size, weight: .semibold)
            let actions = button.symbol != nil ? 1 : max(min(button.actions.count { !$0.moves }, 3), 1)
            let hasNumber = !hasName && button.symbol == nil && button.actions.contains { if case .stars(let stars) = $0 { stars > 0 } else { $0 == .stepStars } }
            let parts = [hasSymbol ? CGFloat(actions) * (size * 1.3 + 4) - 4 + (hasNumber ? size * 0.65 + 2 : 0) : 0,
                         hasName ? ceil((button.title(for: marks) as NSString).size(withAttributes: [.font: font]).width) : 0,
                         hasKey ? 15 : 0].filter { $0 > 0 }
            return parts.reduce(0, +) + CGFloat(parts.count - 1) * 3 + (hasKey ? 10 : 12)
        }
    }

    private static func smallText(_ look: MarkLook) -> CGFloat { look.size == .large ? 13 : look.size == .compact ? 11 : 12 }
    private var height: CGFloat { ([.compact: 40, .regular: 52, .large: 64][look.size] ?? 52) * (small == nil ? 1 : 0.5) }
    private var name: String { button.title(for: marks) }

    var body: some View {
        let isOn = button.isOn(marks), label = button.shade(for: marks)?.shade
        Group {
            if let small { line(small.detail, in: small.width) } else { large }
        }
        // The color labels are bright in every appearance.
        .foregroundStyle(!isOn ? AnyShapeStyle(.primary) : label == nil ? AnyShapeStyle(Theme.ground) : AnyShapeStyle(.black))
        .floatingGlass(in: Capsule(), fill: !isOn ? nil : label.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.ink.opacity(0.85)), isInteractive: true)
        // The tip belongs to the whole label, not only to its words.
        .contentShape(Capsule())
        .help(button.words)
        .accessibilityHidden(true)
    }

    private var large: some View {
        HStack(spacing: 10) {
            MarkSymbol(button: button, marks: marks, hasNumbers: look.labels == .symbol, isOn: button.isOn(marks))
                .font(.system(size: height * 0.34, weight: .semibold))
            if look.labels != .symbol {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(Theme.text(look.size == .large ? 17 : 15, .semibold))
                    if look.labels == .full, look.size != .compact {
                        Text("Key \(button.key)").font(Theme.text(11)).opacity(0.75)
                    }
                }
                .lineLimit(1)
            }
            if look.labels == .full, look.size == .compact { Text(button.key).font(Theme.text(11)).opacity(0.75) }
        }
        .padding(.horizontal, look.labels == .symbol ? height * 0.2 : height * 0.34)
        .frame(minWidth: height, minHeight: height, maxHeight: height)
    }

    private func line(_ detail: Detail, in width: CGFloat) -> some View {
        HStack(spacing: 3) {
            if detail.hasSymbol { MarkSymbol(button: button, marks: marks, hasNumbers: !detail.hasName, isOn: button.isOn(marks), most: width < 48 ? 1 : 3) }
            if detail.hasName { Text(name) }
            if detail.hasKey {
                Text(button.key).font(Theme.text(10, .semibold)).frame(minWidth: 15, minHeight: 15)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            }
        }
        // Only in a column made as narrow as it gets.
        .font(Theme.text(width < 32 ? 9 : Self.smallText(look), .semibold))
        .lineLimit(1)
        .padding(.leading, width < 40 ? 2 : 6)
        .padding(.trailing, width < 40 ? 2 : detail.hasKey ? 4 : 6)
        .frame(minWidth: min(height, width), maxWidth: width, minHeight: min(height, 20), maxHeight: height)
        .fixedSize(horizontal: true, vertical: false)
    }
}

extension MarkButton {
    /// "Pick, 5 stars, next photo. Press and hold: reject." The zone itself has only the name or the icon and the key on it.
    var words: String {
        // Only the first letter, because of Lightroom.
        func list(_ actions: [MarkAction]) -> String { actions.map { $0.title.prefix(1).lowercased() + $0.title.dropFirst() }.joined(separator: ", ") }
        let tapped = list(actions)
        return [actions.isEmpty ? nil : "\(tapped.prefix(1).uppercased())\(tapped.dropFirst()).", hold.isEmpty ? nil : "Press and hold: \(list(hold))."].compactMap { $0 }.joined(separator: " ")
    }
}

struct MarkSymbol: View {
    let button: MarkButton
    var marks = PhotoMarks()
    /// Without a name beside it, 3 stars would look like 5.
    var hasNumbers = false
    /// Whether the photo has what the button gives. The label then has its color, in which a dot would not be seen.
    var isOn = false
    var most = 3

    var body: some View {
        if let symbol = button.symbol {
            Image(systemName: symbol)
        } else {
            HStack(spacing: 4) {
                // What it marks matters more than where it goes next.
                let shown = button.actions.filter { !$0.moves }
                ForEach(Array((shown.isEmpty ? button.actions : shown).prefix(most).enumerated()), id: \.offset) { ActionSymbol(action: $1, marks: marks, hasNumber: hasNumbers, isOn: isOn) }
                if button.actions.isEmpty { Image(systemName: "circle.dotted") }
            }
        }
    }
}

struct ActionSymbol: View {
    let action: MarkAction
    var marks = PhotoMarks()
    var hasNumber = false
    var isOn = false

    var body: some View {
        switch action {
        case .color(.some) where isOn: Image(systemName: "checkmark")
        case .stepColor where isOn && marks.color != nil: Image(systemName: "checkmark")
        case .color(let color?): dot(color)
        case .stepColor where marks.color != nil: dot(marks.color!)
        case .stepFlag where marks.flag != nil: Image(systemName: MarkAction.flag(marks.flag).symbol)
        case .stars(let stars) where hasNumber && stars > 0: counted(stars)
        case .stepStars where marks.stars > 0: if hasNumber { counted(marks.stars) } else { Image(systemName: "star.fill") }
        default: Image(systemName: action.symbol)
        }
    }

    private func counted(_ stars: Int) -> some View {
        HStack(spacing: 2) { Text("\(stars)").monospacedDigit(); Image(systemName: "star.fill") }
    }

    private func dot(_ color: PhotoMarks.Color) -> some View {
        Circle().fill(color.shade).overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1)).frame(width: 15, height: 15)
    }
}

/// The marks of a photo in a few points of space.
struct MarkBadge: View {
    let marks: PhotoMarks
    /// Off below a photo, where nothing has to be kept readable.
    var hasGround = true
    var isDrawnOn = false

    var body: some View {
        if !marks.isEmpty || isDrawnOn {
            HStack(spacing: 5) {
                if let flag = marks.flag { Image(systemName: flag == .pick ? "flag.fill" : "xmark") }
                if marks.stars > 0 {
                    HStack(spacing: 2) { Text("\(marks.stars)").monospacedDigit(); Image(systemName: "star.fill") }
                }
                if let color = marks.color { Circle().fill(color.shade).frame(width: 10, height: 10) }
                if isDrawnOn { Image(systemName: "pencil") }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, hasGround ? 7 : 0)
            .frame(height: hasGround ? 20 : 14)
            .background { if hasGround { Capsule().fill(.regularMaterial) } }
            .accessibilityElement()
            .accessibilityLabel([marks.spoken, isDrawnOn ? "with a drawing" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        }
    }
}

extension PhotoMarks {
    /// "pick, 3 stars, red"
    var spoken: String {
        [flag?.rawValue, stars > 0 ? (stars == 1 ? "1 star" : "\(stars) stars") : nil, color?.rawValue].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The keys of the marking buttons, the same on every screen.
@MainActor
final class MarkKeys {
    /// Waits until its key is let go or has been down for long.
    private var waiting: MarkButton?
    private var switched: String?
    /// The last time a marking button's key was pressed, and how it was before.
    private var before: (time: TimeInterval, set: Int?, hadPhoto: Bool)?

    /// 1 to 9 in the row above the letters. Counted from the key's place, because some keyboards need Shift for a digit.
    static func digit(_ event: NSEvent) -> Int? { [18, 19, 20, 21, 23, 22, 26, 28, 25].firstIndex(of: event.keyCode).map { $0 + 1 } }
    static func name(_ event: NSEvent) -> String? { digit(event).map(String.init) ?? event.charactersIgnoringModifiers?.uppercased() }

    /// A key of a zone, if zones are up.
    func pressZone(_ event: NSEvent, _ desk: PhotoDesk, _ choices: ScreenChoices) -> Bool {
        guard let set = desk.markSet, choices.markSets.indices.contains(set), let name = Self.name(event) else { return false }
        guard let button = choices.markSets[set].buttons.first(where: { $0.key == name }) else { return false }
        if event.isARepeat {
            // The Mac's own pause before a key repeats tells holding from pressing.
            if let held = waiting { waiting = nil; desk.press(held, isHeld: true) }
        } else if button.hold.isEmpty {
            desk.press(button)
        } else {
            waiting = button
        }
        return true
    }

    /// The marking button that a key belongs to.
    static func set(for event: NSEvent, _ choices: ScreenChoices, _ place: MarkLook.Place) -> MarkSet? {
        name(event).flatMap { name in choices.markSets(in: place).first { $0.set.key == name }?.set }
    }

    /// The key that puts the zones on the photo in the filmstrip.
    func pressSwitch(_ event: NSEvent, _ desk: PhotoDesk, _ choices: ScreenChoices, _ place: MarkLook.Place) -> Bool {
        guard let name = Self.name(event), let (index, set) = choices.markSets(in: place).first(where: { $0.set.key == name }) else { return false }
        guard !event.isARepeat else { return true }
        before = (event.timestamp, desk.markSet, desk.current != nil)
        if set.look.showing == .held {
            if desk.markSet != index { desk.toggleMarking(index) }
            switched = name
        } else {
            desk.toggleMarking(index)
        }
        return true
    }

    func release(_ event: NSEvent, _ desk: PhotoDesk) -> Bool {
        guard let name = Self.name(event) else { return false }
        if let button = waiting, button.key == name {
            waiting = nil
            desk.press(button)
            return true
        }
        if switched == name {
            switched = nil
            desk.stopMarking()
            return true
        }
        return false
    }

    /// Another key came right after and made one shortcut of the two, so what the first one did here is undone.
    /// - Parameter time: when the first key was pressed.
    func takeBack(from time: TimeInterval, on desk: PhotoDesk) {
        guard let before, before.time == time else { return }
        (self.before, switched) = (nil, nil)
        // In the live view, a marking button also opens the newest photo.
        guard before.hadPhoto else { return desk.close() }
        guard desk.markSet != before.set else { return }
        if let set = before.set { desk.toggleMarking(set) } else { desk.stopMarking() }
    }
}

import AppKit
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// The newest measurement. Only what draws it watches it, because in the live view it changes with every picture.
@MainActor
final class ScopeFeed: ObservableObject {
    @Published var reading: ScopeReading?
}

/// What the live view is measured for while someone looks at it.
struct LiveScopes: Equatable {
    var choices: ScopeChoices
    var crop: FrameRatio?
}

/// The two warnings. The live view and photos each have their own, with limits of their own.
struct ScopeWarnings {
    let highlights: Binding<Bool>
    let shadows: Binding<Bool>
    let limits: Binding<ToneLimits>
}

extension ScreenSettings {
    func warnings(isPhoto: Bool) -> ScopeWarnings {
        func bind<Value>(_ path: WritableKeyPath<ScreenChoices, Value>) -> Binding<Value> {
            Binding(get: { self.choices[keyPath: path] }, set: { self.choices[keyPath: path] = $0 })
        }
        if isPhoto { return ScopeWarnings(highlights: bind(\.cull.showsHighlights), shadows: bind(\.cull.showsShadows), limits: bind(\.cull.limits)) }
        let limits = Binding(get: { ToneLimits(highlights: self.choices.tools.highlightLimit, shadows: self.choices.tools.shadowLimit) }, set: { new in
            (self.choices.tools.highlightLimit, self.choices.tools.shadowLimit) = (new.highlights, new.shadows)
        })
        return ScopeWarnings(highlights: bind(\.tools.highlights), shadows: bind(\.tools.shadows), limits: limits)
    }

    /// Goes to the next view, or brings the hidden one back.
    func nextScope(isPhoto: Bool) {
        if isPhoto, !choices.cull.showsTones { choices.cull.showsTones = true; return }
        if !isPhoto, !choices.showsHistogram { choices.showsHistogram = true; return }
        turnScope(1)
    }

    func turnScope(_ steps: Int) { choices.scopes.kind = choices.scopes.kind.next(steps) }

    /// - Returns: which point it became.
    @discardableResult func placePoint(at place: CGPoint) -> Int? {
        isPlacingPoint = false
        return choices.scopes.addPoint(at: place)
    }
}

extension ScreenChoices {
    /// What is painted on a photo. A marked zone is part of the histogram and goes with it.
    var photoPaint: PhotoMeter.Paint? {
        guard cull.showsTones, let zone = scopes.markedLevels else { return cull.paint }
        var paint = cull.paint ?? PhotoMeter.Paint(highlights: false, shadows: false)
        paint.zone = zone
        return paint
    }
}

extension ScopeKind {
    var symbol: String {
        switch self {
        case .histogram: return "chart.bar.fill"
        case .waveform: return "waveform.path"
        case .parade: return "rectangle.split.3x1.fill"
        case .vectorscope: return "circle.hexagongrid.fill"
        case .zones: return "stairs"
        }
    }

    var hint: String {
        switch self {
        case .histogram: return loc("How many pixels have each level, from black on the left to white on the right")
        case .waveform: return loc("How bright it is at each place, from the left of the picture to the right")
        case .parade: return loc("Red, green and blue beside each other. On something gray they reach the same height.")
        case .vectorscope: return loc("Hue as a direction and saturation as the distance from the middle. Skin of every tone lies near the line.")
        case .zones: return loc("How much of the picture is in each of eleven steps from black to white. Click one to see where it is.")
        }
    }
}

// MARK: Beside a photo

/// The light and the colors of the photo on show, and the color under the pointer.
struct TonesCard: View {
    let meter: PhotoMeter
    let pointed: PointedColor
    @ObservedObject var settings: ScreenSettings
    let item: CullItem
    /// Exposure or colors are not as the camera made them.
    var isAdjusted = false
    let size: ScopeCard.Size

    /// How high the short card is: its chart, and the lines above and below.
    static func shortHeight(width: CGFloat) -> CGFloat { (width - 24) / 1.5 + 130 }

    var body: some View {
        // Measuring points of one's own can need more than there is.
        if size == .full { ViewThatFits(in: .vertical) { card(.full); card(.short) } } else { card(size) }
    }

    private func card(_ size: ScopeCard.Size) -> some View {
        ScopeCard(settings: settings, chart: meter.feed, numbers: meter.feed, isPhoto: true, source: source, size: size, pointed: pointed)
    }

    /// What was measured. A RAW often holds more in its highlights and shadows than the picture that stands for it.
    private var source: String {
        if isAdjusted { return loc("Measured on the photo as you adjusted it.") }
        guard let file = item.record.shown else { return loc("Measured on the camera's preview.") }
        if PhotoKinds.isRaw(file) { return loc("Measured on the JPEG inside the RAW. The RAW itself often holds more.") }
        return ["jpg", "jpeg"].contains(file.pathExtension.lowercased()) ? loc("Measured on the JPEG.") : loc("Measured on the \(file.pathExtension.uppercased()) file.")
    }
}

// MARK: Over the live view

/// Small, so that it covers little of the picture, or with everything it can say. It can be dragged to another corner.
struct LiveScopePanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    /// How large the live view's panel is.
    let room: CGSize
    /// The room beside an upright picture.
    let margin: CGFloat?

    static let space = "viewer"
    static let least: CGFloat = 190, standard: CGFloat = 284
    @GestureState private var travel = CGSize.zero

    var body: some View {
        Group {
            if settings.choices.showsScopeDetails {
                ViewThatFits(in: .vertical) { card(.full); card(.short); small }.frame(width: 320)
            } else {
                small
            }
        }
        .captionGround(in: RoundedRectangle(cornerRadius: 14))
        .background(PlaceFinder(place: settings.scopePlace))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .offset(travel)
        .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.space))
            .updating($travel) { drag, travel, _ in travel = drag.translation }
            .onEnded { drag in
                // The buttons are in the top right corner.
                let isLeft = drag.location.x < room.width / 2, isTop = drag.location.y < room.height / 2
                settings.choices.histogramCorner = isLeft ? (isTop ? .topLeft : .bottomLeft) : .bottomRight
            })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Light and color of the live view")
    }

    private func card(_ size: ScopeCard.Size) -> some View {
        ScopeCard(settings: settings, chart: model.live.chart, numbers: model.live.numbers, isPhoto: false, source: source, size: size,
                  isMirrored: settings.choices.isMirrored, isWhole: !model.isZoomed) { settings.choices.showsScopeDetails = false }
    }

    /// As wide as fits beside an upright picture with a little air, but never too narrow to read.
    static func width(beside margin: CGFloat?) -> CGFloat { margin.map { min(max($0 - 28, least), standard) } ?? standard }

    private var small: some View {
        let warnings = settings.warnings(isPhoto: false), width = Self.width(beside: margin), isNarrow = width < 250
        return VStack(spacing: 8) {
            ScopeChart(feed: model.live.chart, settings: settings, warnings: warnings, isMirrored: settings.choices.isMirrored, isWhole: !model.isZoomed) {
                settings.choices.showsScopeDetails = true
            }
            .frame(height: 132)
            HStack(spacing: isNarrow ? 3 : 6) {
                ScopeWarningButton(feed: model.live.numbers, warnings: warnings, isHighlights: false, isSmall: true)
                Spacer(minLength: 0)
                ScopeMenu(settings: settings, hasName: !isNarrow)
                Spacer(minLength: 0)
                ScopeWarningButton(feed: model.live.numbers, warnings: warnings, isHighlights: true, isSmall: true)
                Button { settings.choices.showsScopeDetails = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.keyed(.plain))
                .help("Show all numbers and the measuring points")
                .accessibilityLabel("Show all numbers")
            }
        }
        .padding(10)
        .frame(width: width)
    }

    private var source: String {
        let what = model.isZoomed ? loc("Measured on the magnified part of the live view.") : loc("Measured on the live view.")
        return loc("\(what) Flash light is not in it, and a RAW holds more than it shows.")
    }
}

/// The measuring points on the live view, which can be dragged, and the part that is measured.
struct LiveMeterMarks: View {
    @ObservedObject var settings: ScreenSettings
    let live: LivePicture

    private static let space = "meter"

    var body: some View {
        let scopes = settings.choices.scopes, isMirrored = settings.choices.isMirrored
        GeometryReader { space in
            let size = space.size
            ZStack {
                // A crop shows by itself.
                if scopes.area == .center || scopes.area == .focus { LiveMeterArea(live: live, area: scopes.area).scaleEffect(x: isMirrored ? -1 : 1) }
                ForEach(scopes.points) { point in
                    Text(point.letter).font(Theme.text(11, .bold)).foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(.black.opacity(0.45), in: Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        .padding(8)
                        .contentShape(Circle())
                        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space)).onChanged { drag in
                            let x = drag.location.x / max(size.width, 1)
                            settings.choices.scopes.movePoint(point.id, to: CGPoint(x: isMirrored ? 1 - x : x, y: drag.location.y / max(size.height, 1)))
                        })
                        .contextMenu { Button(loc("Remove Point \(point.letter)")) { settings.choices.scopes.removePoint(point.id) } }
                        .help(loc("Measuring point \(point.letter). Drag it to another place."))
                        .accessibilityLabel(loc("Measuring point \(point.letter)"))
                        .position(x: (isMirrored ? 1 - point.x : point.x) * size.width, y: point.y * size.height)
                }
            }
        }
        .coordinateSpace(name: Self.space)
    }
}

private struct LiveMeterArea: View {
    @ObservedObject var live: LivePicture
    let area: MeterArea

    var body: some View {
        Canvas { context, size in
            guard let part = area.part(of: size, crop: nil, focus: live.focusAreas) else { return }
            let path = Path(CGRect(x: part.minX * size.width, y: part.minY * size.height, width: part.width * size.width, height: part.height * size.height))
            context.stroke(path, with: .color(.black.opacity(0.5)), lineWidth: 3)
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: The card

/// A chart, and what it says in numbers.
struct ScopeCard: View {
    enum Size { case full, short, low }

    @ObservedObject var settings: ScreenSettings
    /// For the live view the chart is new with every picture, and the numbers a few times a second, so that they can be read.
    let chart: ScopeFeed
    let numbers: ScopeFeed
    let isPhoto: Bool
    let source: String
    let size: Size
    var pointed: PointedColor?
    var isMirrored = false
    /// False while only a part of the picture is on screen, where areas and points would lie elsewhere.
    var isWhole = true
    var shrink: (() -> Void)?

    @Environment(\.looked) private var looked

    var body: some View {
        let warnings = settings.warnings(isPhoto: isPhoto)
        let chart = ScopeChart(feed: chart, settings: settings, warnings: warnings, isMirrored: isMirrored, isWhole: isWhole)
        Group {
            if size == .low {
                HStack(alignment: .top, spacing: 12) {
                    chart
                    VStack(alignment: .leading, spacing: 6) {
                        ScopeMenu(settings: settings, hasName: true).frame(height: 24)
                        ScopeWarningButton(feed: numbers, warnings: warnings, isHighlights: false, isSmall: true)
                        ScopeWarningButton(feed: numbers, warnings: warnings, isHighlights: true, isSmall: true)
                        Spacer(minLength: 0)
                        if let pointed { PointedSwatch(pointed: pointed) }
                    }
                    .frame(width: 112, alignment: .leading)
                }
                .help(source)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Picker("View", selection: $settings.choices.scopes.kind) {
                            ForEach(ScopeKind.allCases, id: \.self) { kind in
                                // The control does not hand the look on to its symbols, so they get the color itself.
                                Image(systemName: kind.symbol).foregroundStyle(looked[.ink]).accessibilityLabel(loc(key: kind.rawValue)).help(loc(key: kind.rawValue)).tag(kind)
                            }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        .tip(loc("Histogram, waveform, RGB parade, vectorscope or zones"), .nextScope)
                        Spacer(minLength: 0)
                        ScopeMenu(settings: settings, hasName: false)
                        if let shrink {
                            Button(action: shrink) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle())
                            }
                            .buttonStyle(.keyed(.plain))
                            .help("Make it small again")
                            .accessibilityLabel("Make it small again")
                        }
                    }
                    chart.aspectRatio(1.5, contentMode: .fit)
                    // In a narrow column the same, smaller.
                    ViewThatFits(in: .horizontal) {
                        warningRow(warnings)
                        warningRow(warnings).font(Theme.text(11)).controlSize(.small)
                        warningRow(warnings).font(Theme.text(10)).controlSize(.mini)
                    }
                    if size == .full { ScopeNumbers(feed: numbers, limits: warnings.limits.wrappedValue) }
                    if let pointed { ColorLine(pointed: pointed) }
                    if size == .full { PointRows(feed: numbers, settings: settings, isWhole: isWhole) }
                    Text(words).font(Theme.text(11)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
    }

    private func warningRow(_ warnings: ScopeWarnings) -> some View {
        HStack {
            ScopeWarningButton(feed: numbers, warnings: warnings, isHighlights: false)
            Spacer(minLength: 4)
            ScopeWarningButton(feed: numbers, warnings: warnings, isHighlights: true)
        }
    }

    /// An area that is not there is measured as the whole picture, and that should not go unnoticed.
    private var words: String {
        guard isWhole else { return source }
        switch settings.choices.scopes.area {
        case .whole: return source
        case .center: return loc("Only the center. \(source)")
        case .crop: return (settings.choices.overlaySet.crop.ratio == nil ? loc("All of it, because no crop is chosen. ") : loc("Only inside the crop. ")) + source
        case .focus: return loc("Only around the focus point, where there is one. \(source)")
        }
    }
}

/// The options of the view on show. With its name where there is no room for all views beside each other.
private struct ScopeMenu: View {
    @Environment(\.keys) private var keys
    @ObservedObject var settings: ScreenSettings
    let hasName: Bool

    var body: some View {
        let kind = settings.choices.scopes.kind
        Menu { ScopeItems(settings: settings) } label: {
            if hasName {
                // A plain button leaves the menu's own arrow out.
                Text("\(loc(key: kind.rawValue)) \(Text(Image(systemName: "chevron.up.chevron.down")).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.soft))")
                    .font(Theme.text(12, .medium))
            } else {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(hasName ? keys.tip(loc("Options and another view. The next one"), .nextScope) : loc("Options for this view, and what is measured"))
        .accessibilityLabel(hasName ? loc("View: \(kind.rawValue)") : loc("Options"))
    }
}

/// The views and their options, for the menus.
struct ScopeItems: View {
    @ObservedObject var settings: ScreenSettings
    /// The menu bar also has what the other views offer.
    var isAll = false

    var body: some View {
        let scopes = $settings.choices.scopes, kind = settings.choices.scopes.kind
        Picker("View", selection: scopes.kind) {
            ForEach(ScopeKind.allCases, id: \.self) { Label(loc(key: $0.rawValue), systemImage: $0.symbol).tag($0) }
        }
        .pickerStyle(.inline)
        Divider()
        if isAll || kind == .histogram {
            Picker("Histogram of", selection: scopes.channels) { ForEach(ScopeChoices.Channels.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
            Toggle("Raise Small Amounts", isOn: scopes.liftsSmall)
        }
        if isAll || kind == .waveform { Toggle("Waveform in Color", isOn: scopes.waveHasColors) }
        if isAll || kind == .vectorscope {
            Picker("Vectorscope Zoom", selection: scopes.zoom) { ForEach(ScopeChoices.zooms, id: \.self) { Text("\($0)×").tag($0) } }
            Toggle("Skin Tone Line", isOn: scopes.showsSkinLine)
        }
        if kind == .zones, let zone = settings.choices.scopes.zone { Button(loc("Stop Marking Zone \(zone)")) { settings.choices.scopes.zone = nil } }
        Divider()
        Picker("Measure", selection: scopes.area) { ForEach(MeterArea.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
        Button("Add Measuring Point") {
            settings.isPlacingPoint = true
            // The numbers would not be seen otherwise.
            (settings.choices.showsHistogram, settings.choices.cull.showsTones) = (true, true)
        }
        .disabled(!settings.choices.scopes.canAddPoint)
        Button("Remove Measuring Points") { settings.choices.scopes.removePoints() }.disabled(settings.choices.scopes.points.isEmpty)
    }
}

/// One of the two warnings with how much it covers. It paints the picture in the color of its box.
private struct ScopeWarningButton: View {
    @Environment(\.keys) private var keys
    @ObservedObject var feed: ScopeFeed
    let warnings: ScopeWarnings
    let isHighlights: Bool
    var isSmall = false

    var body: some View {
        let isOn = isHighlights ? warnings.highlights : warnings.shadows, limits = warnings.limits.wrappedValue
        let color = Color(hex: isHighlights ? TonePaint.highlightColor : TonePaint.shadowColor)
        let name = isHighlights ? loc("Highlights") : loc("Shadows")
        let part = feed.reading.map { isHighlights ? $0.tones.blown(at: limits) : $0.tones.blocked(at: limits) }
        // The color is the one on the photo. A blue button for "on" would hide it.
        let button = Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: Theme.notch).fill(isOn.wrappedValue ? color : .clear)
                    .overlay(RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(color, lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                Text(isSmall ? part.map(PhotoTones.text) ?? "–" : "\(name) \(part.map(PhotoTones.text) ?? "")").monospacedDigit().lineLimit(1)
            }
            .frame(minHeight: isSmall ? 24 : nil)
            .contentShape(Rectangle())
        }
        .help(isHighlights ? keys.tip(loc("Paint blown highlights red"), .highlights) + loc(". At least one color is at \(Int(limits.highlights))% or above there.")
              : keys.tip(loc("Paint blocked shadows blue"), .shadows) + loc(". All three colors are at \(Int(limits.shadows))% or below there."))
        .accessibilityLabel(name)
        .accessibilityValue([part.map { "\(PhotoTones.text($0).replacingOccurrences(of: "%", with: loc(" percent"))) \(isHighlights ? loc("blown") : loc("blocked"))" },
                             isOn.wrappedValue ? loc("shown on the picture") : loc("not shown on the picture")].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
        if isSmall { button.buttonStyle(.keyed(.plain)).font(Theme.text(12)) } else { button.buttonStyle(.keyed(.bordered)) }
    }
}

private struct ScopeNumbers: View {
    @ObservedObject var feed: ScopeFeed
    let limits: ToneLimits

    var body: some View {
        let reading = feed.reading
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                number(loc("Middle"), reading.map { loc("\(Light.text($0.tones.middle)) stops") }).frame(width: 70, alignment: .leading)
                    .help("Half of the picture is darker than this and half is brighter. 0 is middle gray.")
                number(loc("Contrast"), reading.map { loc("\($0.tones.contrast.formatted(.number.precision(.fractionLength(1)))) stops") }).frame(width: 64, alignment: .leading)
                    .help("From the darkest to the brightest parts, without the last hundredth at both ends")
                number(loc("Grays Lean"), reading.map(\.grays.text)).frame(maxWidth: .infinity, alignment: .leading)
                    .help("Where grays and whites lean to, in levels of 255. Set the white balance until it says neutral, unless the light should be warm.")
            }
            HStack(spacing: 0) {
                let blown = reading?.tones.blownColors(at: limits)
                Text("Blown").foregroundStyle(Theme.soft).frame(width: 52, alignment: .leading)
                color("R", blown?.red, 0xFF453A)
                color("G", blown?.green, 0x30D158)
                color("B", blown?.blue, 0x4084FF)
            }
            .font(Theme.text(12)).monospacedDigit()
            .help(loc("How much of each color is at \(Int(limits.highlights))% or above. Red goes first on skin and warm food."))
        }
    }

    private func number(_ name: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Theme.text(11)).foregroundStyle(Theme.soft)
            Text(value ?? "–").font(Theme.text(12, .medium)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }

    private func color(_ name: String, _ part: Double?, _ hex: Int) -> some View {
        HStack(spacing: 5) {
            Circle().fill(Color(hex: hex)).frame(width: 7, height: 7)
            Text("\(name) \(part.map(PhotoTones.text) ?? "–")").lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The measuring points in numbers. Stops between two of them tell how much stronger the light is on one side.
private struct PointRows: View {
    @ObservedObject var feed: ScopeFeed
    @ObservedObject var settings: ScreenSettings
    let isWhole: Bool

    var body: some View {
        let points = settings.choices.scopes.points
        // While one is being added, the last measurement does not have it yet.
        let patches = feed.reading.flatMap { $0.patches.count == points.count ? $0.patches : nil }
        VStack(alignment: .leading, spacing: 8) {
            if !points.isEmpty {
                // At its own width, because a grid would cut the longest column short even with room to spare. Smaller only in a narrow column.
                ViewThatFits(in: .horizontal) {
                    table(points, patches, 12).fixedSize(horizontal: true, vertical: false)
                    table(points, patches, 11).fixedSize(horizontal: true, vertical: false)
                    table(points, patches, 11)
                }
            }
            if settings.isPlacingPoint {
                HStack {
                    Text("Click the place in the picture").font(Theme.text(12))
                    Spacer(minLength: 4)
                    Button("Cancel") { settings.isPlacingPoint = false }.controlSize(.small).buttonStyle(.keyed(.automatic))
                }
            } else if settings.choices.scopes.canAddPoint {
                Button("Add Measuring Point", systemImage: "plus.viewfinder") { settings.isPlacingPoint = true }
                    .buttonStyle(.keyed(.borderless)).font(Theme.text(12))
                    .disabled(!isWhole)
                    .help(isWhole ? loc("Reads the light and color of a place all the time, here and on the next photos. Two of them show the light ratio in stops.")
                          : loc("Zoom out first. Points belong to the whole picture."))
            }
        }
    }

    private func table(_ points: [MeterPoint], _ patches: [Patch]?, _ size: CGFloat) -> some View {
        Grid(alignment: .leading, horizontalSpacing: size == 12 ? 8 : 5, verticalSpacing: 5) {
            GridRow {
                Text("Point").gridCellColumns(2)
                Text("Light"); Text("Stops"); Text("RGB")
                Text(points.count > 1 ? loc("To \(points[0].letter)") : "")
                Text("")
            }
            .font(Theme.text(11)).foregroundStyle(Theme.soft)
            ForEach(Array(points.enumerated()), id: \.element.id) { index, point in row(point, patches?[index], index == 0 ? nil : patches?[0]) }
        }
        .font(Theme.text(size)).monospacedDigit().lineLimit(1)
    }

    private func row(_ point: MeterPoint, _ patch: Patch?, _ first: Patch?) -> some View {
        GridRow {
            Text(point.letter).fontWeight(.semibold)
            RoundedRectangle(cornerRadius: Theme.notch)
                .fill(patch.map { Color(.sRGB, red: $0.red / 255, green: $0.green / 255, blue: $0.blue / 255) } ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(Theme.ink.opacity(0.35)))
                .frame(width: 18, height: 18)
            Text(patch.map { "\(Int(($0.level / 2.55).rounded()))%" } ?? "–")
            Text(patch.map { Light.text($0.stops) } ?? "–")
            Text(patch.map { [$0.red, $0.green, $0.blue].map { "\(Int($0.rounded()))" }.joined(separator: " ") } ?? "–").minimumScaleFactor(0.75)
            Text(patch.flatMap { patch in first.map { Light.text(patch.stops - $0.stops) } } ?? "")
            Button { settings.choices.scopes.removePoint(point.id) } label: {
                Label(loc("Remove Point \(point.letter)"), systemImage: "xmark").labelStyle(.iconOnly).frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.keyed(.plain)).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.soft)
            .help("Remove this point")
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: The color under the pointer

/// In three ways. It keeps its place while the pointer is elsewhere.
private struct ColorLine: View {
    @ObservedObject var pointed: PointedColor

    var body: some View {
        let reading = pointed.reading
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: Theme.control).fill(reading.map { Color(cgColor: $0.color) } ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(Theme.ink.opacity(0.35)))
                .frame(width: 30, height: 30)
            column(reading?.spaceName ?? loc("RGB"), reading.map { [$0.patch.red, $0.patch.green, $0.patch.blue] })
            column(loc("HSB"), reading.map { [$0.patch.hsb.hue, $0.patch.hsb.saturation, $0.patch.hsb.brightness] })
            column(loc("Lab"), reading?.lab)
        }
        .opacity(reading == nil ? 0 : 1)
        .overlay(alignment: .leading) { if reading == nil { Text("Point at the photo to read a color").font(Theme.text(12)).foregroundStyle(Theme.soft) } }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("The color under the pointer, averaged over 5 by 5 pixels of the photo")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Color under the pointer")
    }

    private func column(_ name: String, _ values: [Double]?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Theme.text(11)).foregroundStyle(Theme.soft)
            // Without a minus before a zero.
            Text(values?.map { "\(Int($0.rounded()))" }.joined(separator: " ") ?? "–").font(Theme.text(12, .medium)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The same where there is hardly any room.
private struct PointedSwatch: View {
    @ObservedObject var pointed: PointedColor

    var body: some View {
        let patch = pointed.reading?.patch
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: Theme.notch).fill(pointed.reading.map { Color(cgColor: $0.color) } ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(Theme.ink.opacity(0.35)))
                .frame(width: 18, height: 18)
            Text(patch.map { [$0.red, $0.green, $0.blue].map { "\(Int($0.rounded()))" }.joined(separator: " ") } ?? loc("Color")).font(Theme.text(12)).monospacedDigit()
                .foregroundStyle(patch == nil ? Theme.soft : Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }
        .help("RGB of the color under the pointer")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Color under the pointer")
    }
}

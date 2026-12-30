import AppKit
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// The photo being judged, as large as it gets, or several side by side: the same beside the live view, in the library and on a card. The marking buttons are on the filmstrip, so that nothing is in the way here.
struct PhotoStage: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook
    @ObservedObject var settings: ScreenSettings
    let place: KeyPlace
    /// Finding faces takes too long for photos on a cable.
    var hasCloseUps = true
    /// Said after the photo's name.
    var note: String?

    @AppStorage(Pen.tool, store: Storage.defaults) private var tool = Sketch.Tool.pen
    @AppStorage(Pen.color, store: Storage.defaults) private var color = PhotoMarks.Color.red
    @AppStorage(Pen.shows, store: Storage.defaults) private var showsDrawings = true

    private var cull: CullChoices { settings.choices.cull }

    var body: some View {
        ZStack {
            Theme.photoGround
            if let combined = desk.combined, let item = desk.current {
                GeometryReader { space in
                    CombinedStage(desk: desk, preview: combined, settings: settings, item: item, room: room(for: item, in: space.size), turn: marks.turn(of: item.id))
                }
            } else if desk.isComparing {
                CompareView(desk: desk, zoom: desk.zoom, marks: marks, choices: settings.choices)
                    .padding(.trailing, BarSize.room)
            } else if let item = desk.current {
                GeometryReader { space in
                    let room = room(for: item, in: space.size)
                    StagePhoto(desk: desk, meter: desk.meter, marks: marks, settings: settings, item: item, outlined: desk.outlined,
                               room: room,
                               sketch: showsDrawings || desk.isDrawing ? marks.sketch(on: item.id) : Sketch(), crop: desk.crop(of: item),
                               pen: desk.isDrawing ? Pen(tool: tool, color: color) : nil) { draw($0, on: item.id) }
                        .accessibilityLabel(spoken(item))
                    if desk.cropping != nil { CropEditor(desk: desk, frame: room.place(desk.shape(of: item), in: space.size)) }
                }
                if desk.picture == nil { ProgressView() }
            }
        }
        .overlay {
            // Side by side, each photo has its own words.
            if let item = desk.current, !desk.isComparing, desk.cropping == nil, desk.combined == nil {
                GeometryReader { space in
                    // Beside an upright photo, because a face may be right at the top of it. The words of others stand in its middle.
                    let margin = Readouts.margin(of: desk.shape(of: item), in: space.size), isBeside = (margin ?? 0) >= 180
                    let shift = shift(in: space.size)
                    PhotoCaption(desk: desk, zoom: desk.zoom, item: item, marks: marks, info: cull.info, note: note, width: isBeside ? min((margin ?? 0) - 28, 320) : nil)
                        .padding(.vertical, 16)
                        .padding(.leading, isBeside ? 16 : max(16, BarSize.room - shift))
                        .padding(.trailing, isBeside ? BarSize.room : max(16 + shift, BarSize.room))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isBeside ? .topLeading : .top)
                }
            }
        }
        .overlay {
            if desk.current != nil {
                PhotoBar(settings: settings, desk: desk, zoom: desk.zoom, place: place, hasCloseUps: hasCloseUps)
            }
        }
        // The histogram of a combined picture is worked out when it is finished.
        .background { if let combined = desk.combined { CombinedMeter(desk: desk, preview: combined, settings: settings) } }
        .task(id: wish) { if desk.combined == nil { await desk.meter.follow(wish) } }
        .overlay {
            GeometryReader { space in
                VStack(spacing: 10) {
                    if let said = desk.said { SaidLabel(said: said) { marks.undo?.undo() }.transition(.opacity) }
                    if desk.isPickingGray { GrayPrompt(desk: desk) }
                    if let combined = desk.combined {
                        CombinedBar(desk: desk, preview: combined)
                    } else if desk.cropping != nil {
                        CropBar(desk: desk)
                    } else if desk.isDrawing {
                        DrawBar(desk: desk, marks: marks)
                    } else if cull.showsBar {
                        CullBar(desk: desk, marks: marks, settings: settings)
                    }
                }
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(x: -shift(in: space.size) / 2)
                .animation(.easeOut(duration: 0.15), value: desk.said)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCorner))
        .contextMenu { SurroundItems(looks: settings.looks, place: .photo) }
    }

    /// The bar stands beside every photo. An upright one fills the height, and its name would cover a face and the bar for marks
    /// the feet. A wide one has room there anyway, and would only get smaller.
    private func room(for item: CullItem, in space: CGSize) -> ClearRoom {
        let shape = desk.shape(of: item)
        // Its corners have to be within reach.
        if desk.cropping != nil { return ClearRoom(top: 16, bottom: 84, right: BarSize.room) }
        guard shape.height > shape.width, !desk.isDrawing else { return BarSize.clear }
        let bottom: CGFloat = cull.showsBar ? 80 : 0
        // The name stands beside the photo where there is room for it.
        let isBeside = (Readouts.margin(of: shape, in: space) ?? 0) >= 180
        return ClearRoom(top: cull.info != .none && !isBeside ? 56 : bottom > 0 ? 12 : 0, bottom: bottom, right: BarSize.room)
    }

    /// How much more room there is at the right of the photo than at its left. The words and the marks stay in its middle.
    private func shift(in space: CGSize) -> CGFloat {
        guard let item = desk.current, !desk.isComparing else { return BarSize.room }
        return space.width - 2 * room(for: item, in: space).place(desk.shape(of: item), in: space).midX
    }

    /// Every pixel if they are there. Nothing is measured that no one has asked for.
    private var wish: PhotoMeter.Wish {
        let paint = desk.isComparing ? nil : settings.choices.photoPaint
        guard cull.showsTones || paint != nil else { return PhotoMeter.Wish() }
        return PhotoMeter.Wish(photo: desk.current?.id, picture: desk.measuredPicture, scope: cull.showsTones ? scope : nil, paint: paint)
    }

    /// Areas and points count in the photo as it is turned on screen.
    private var scope: ScopeWish? {
        guard let item = desk.current else { return nil }
        let turn = marks.turn(of: item.id)
        return ScopeWish(settings.choices.scopes, area: settings.choices.meterArea(of: item, turned: turn, crop: desk.crop(of: item)), turn: turn)
    }

    private func spoken(_ item: CullItem) -> String {
        let drawing = marks.sketch(on: item.id).isEmpty ? "" : loc("with a drawing")
        return [item.name, marks[item.id].spoken, drawing].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func draw(_ line: Sketch.Line, on photo: URL) -> Bool {
        var sketch = marks.sketch(on: photo)
        // As thick on the whole photo as it looks on what is left of it.
        sketch.lines.append(desk.current.map { line.outside(desk.crop(of: $0), of: $0.record.pictureSize ?? CGSize(width: 3, height: 2)) } ?? line)
        return marks.draw(sketch, on: photo, name: loc(key: "Draw \(line.tool == .pen ? "Line" : line.tool.rawValue)"))
    }
}

/// The photo with what is laid on it. Apart from the rest, so that a new measurement draws only this.
private struct StagePhoto: View {
    let desk: PhotoDesk
    @ObservedObject var meter: PhotoMeter
    let marks: MarkBook
    @ObservedObject var settings: ScreenSettings
    let item: CullItem
    let outlined: [PhotoFacts.Area]
    let room: ClearRoom
    let sketch: Sketch
    let crop: PhotoCrop?
    let pen: Pen?
    let draw: (Sketch.Line) -> Bool

    var body: some View {
        let choices = settings.choices
        PhotoCanvas(picture: desk.picture, full: desk.fullPicture, size: item.record.size(cropped: crop), zoom: desk.zoom,
                    room: room, turn: marks.turn(of: item.id),
                    focusAreas: choices.cull.showsFocusPoints ? (item.record.facts?.focusAreas ?? []).compactMap { $0.inside(crop) } : [], outlined: outlined.compactMap { $0.inside(crop) },
                    paint: meter.paint.flatMap { $0.photo == item.id ? $0.picture : nil }, guides: desk.cropping == nil ? choices.photoGuides : nil,
                    pointed: choices.cull.showsTones ? desk.pointed : nil,
                    spots: choices.cull.showsTones ? spots : nil, onPlace: { settings.placePoint(at: $0) }, onMove: { settings.choices.scopes.movePoint($0, to: $1) },
                    sketch: sketch.inside(crop, of: item.record.pictureSize ?? CGSize(width: 3, height: 2)), pen: pen, onDraw: draw,
                    onPick: desk.isPickingGray ? { desk.pickGray(at: $0) } : nil, onSwipe: { desk.next($0) },
                    onWheel: desk.cropping == nil ? nil : { factor in if let box = desk.cropping { desk.crop(to: box.scaled(by: factor)) } })
    }

    private var spots: MeterSpots? {
        let scopes = settings.choices.scopes
        // A crop shows by itself while grid lines are on.
        let area = scopes.area == .whole || (scopes.area == .crop && settings.choices.cull.showsGuides) ? nil
            : settings.choices.meterArea(of: item, turned: marks.turn(of: item.id), crop: crop)
        return MeterSpots(points: scopes.points, area: area, isPlacing: settings.isPlacingPoint)
    }
}

extension ScreenChoices {
    /// The part of a photo that is measured, as it is turned on screen. Nil for all of it.
    func meterArea(of item: CullItem, turned turn: LiveTurn, crop: PhotoCrop? = nil) -> CGRect? {
        let focus = (item.record.facts?.focusAreas ?? []).compactMap { $0.inside(crop) }.map { turn.shown(CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)) }
        return scopes.area.part(of: item.record.shape(turned: turn, crop: crop), crop: overlaySet.crop.ratio, focus: focus)
    }

    /// The grid lines of the live view, for photos that have been taken.
    var photoGuides: PhotoGuides? { cull.showsGuides ? PhotoGuides(overlays: overlaySet.overlays, crop: overlaySet.crop) : nil }
}

extension PhotoRecord {
    /// Known before the picture is open, so that the zoom does not jump when it comes.
    var pictureSize: CGSize? {
        guard let width = facts?.width, let height = facts?.height else { return nil }
        return CGSize(width: width, height: height)
    }

    /// What is left of it.
    func size(cropped crop: PhotoCrop?) -> CGSize? { pictureSize.map { crop?.size(of: $0) ?? $0 } }

    /// Whether it was taken wide, as its file shows it.
    var isWide: Bool { shape(turned: .none).width >= shape(turned: .none).height }

    /// Its shape on screen.
    func shape(turned turn: LiveTurn, crop: PhotoCrop? = nil) -> CGSize {
        // Large enough for a crop of it to have a shape.
        let whole = pictureSize ?? CGSize(width: 3000, height: 2000), size = crop?.size(of: whole) ?? whole
        return turn.isSideways ? CGSize(width: size.height, height: size.width) : size
    }
}

extension PhotoCheck.Remark {
    /// The eye is only for eyes.
    var symbol: String {
        switch self {
        case .closedEyes: return "eye.trianglebadge.exclamationmark"
        case .focusElsewhere, .softer, .soft: return "viewfinder.trianglebadge.exclamationmark"
        case .burnt: return "sun.max.trianglebadge.exclamationmark"
        }
    }
}

/// "Winter_0012, 3 of 120, RAW + JPEG, 1/200 s, f/2.8, ISO 400", and what the Mac noticed. It is read, not pressed.
private struct PhotoCaption: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var zoom: ZoomState
    let item: CullItem
    @ObservedObject var marks: MarkBook
    let info: CullChoices.Info
    let note: String?
    /// With an upright photo, where the words stand below each other.
    let width: CGFloat?

    var body: some View {
        let hint = hint
        // A place that is looked at up close may lie right below it.
        if info != .none || hint != nil, desk.outlined.isEmpty || zoom.level == nil {
            if let width {
                lines(hint).frame(maxWidth: width, alignment: .leading)
            } else {
                // In a small window the exposure goes below the name. The name and the remark matter most.
                ViewThatFits(in: .horizontal) {
                    line(hint, hasExposure: info == .exposure)
                    if info == .exposure, let exposure {
                        line(hint, hasExposure: false, below: exposure)
                        line(hint, hasExposure: false, hasPlace: false, below: exposure)
                    }
                    line(hint, hasExposure: false)
                    line(hint, hasExposure: false, hasPlace: false)
                }
            }
        }
    }

    /// Only ever words, never a mark.
    private var hint: (symbol: String, words: String)? {
        let remarks = desk.remarks(on: item.id), words = remarks.map { loc(key: $0.rawValue) }
        if desk.suggestedBest(of: item.id) == item.id {
            let why = desk.reasons(for: item.id)
            return ("sparkles", ([loc("Suggested best of \(desk.group(of: item.id).count)") + (why.isEmpty ? "" : ": \(why.joined(separator: ", "))")] + words).joined(separator: ", "))
        }
        return remarks.first.map { ($0.symbol, words.joined(separator: ", ")) }
    }

    private var exposure: String? { (item.record.facts?.exposure).flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") } }

    /// The usual gray is hard to read over a mid-tone photo.
    private var quiet: Tone { Theme.ink.opacity(0.85) }

    /// The same words below each other, each as long as it needs.
    private func lines(_ hint: (symbol: String, words: String)?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if info != .none {
                // A long name goes on in the next line after one of its parts.
                Text(item.name.replacingOccurrences(of: "_", with: "_\u{200B}")).truncationMode(.middle).fontWeight(.semibold).lineLimit(2)
                MarkBadge(marks: marks[item.id], hasGround: false)
                let place = desk.currentPlace.map { loc("\($0 + 1) of \(desk.items.count)") }, percent = zoom.percent.map { "\($0)%" }
                let kind = info == .exposure && !item.record.files.isEmpty ? item.record.kind : nil
                let facts: [String?] = [place, kind, note, percent]
                Text(facts.compactMap { $0 }.joined(separator: ", ")).foregroundStyle(quiet)
                if info == .exposure, let exposure { Text(exposure).foregroundStyle(quiet) }
            }
            if let hint {
                HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: hint.symbol); Text(hint.words) }.fontWeight(.medium)
            }
        }
        .font(Theme.text(13)).monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .captionGround(in: RoundedRectangle(cornerRadius: 16))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func line(_ hint: (symbol: String, words: String)?, hasExposure: Bool, hasPlace: Bool = true, below: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                if info != .none {
                    MarkBadge(marks: marks[item.id], hasGround: false)
                    Text(item.name).truncationMode(.middle).fontWeight(.semibold)
                    if hasPlace, let place = desk.currentPlace { Text(loc("\(place + 1) of \(desk.items.count)")).foregroundStyle(quiet) }
                    if hasExposure, !item.record.files.isEmpty { Text(item.record.kind).foregroundStyle(quiet) }
                    if hasExposure, let exposure { Text(exposure).foregroundStyle(quiet) }
                    if let note { Text(note).foregroundStyle(quiet) }
                    if let percent = zoom.percent { Text("\(percent)%").foregroundStyle(quiet) }
                    if hint != nil { Divider().frame(height: 14) }
                }
                if let hint {
                    HStack(spacing: 6) { Image(systemName: hint.symbol); Text(hint.words) }.fontWeight(.medium)
                }
            }
            if let below { Text(below).foregroundStyle(quiet) }
        }
        .font(Theme.text(13)).monospacedDigit().lineLimit(1)
        .padding(.horizontal, 14).frame(height: below == nil ? 32 : 50)
        .captionGround(in: RoundedRectangle(cornerRadius: 16))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// "Pick, Undo" for a moment after each mark.
private struct SaidLabel: View {
    let said: PhotoDesk.Said
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(said.text).lineLimit(1)
            if said.canUndo { Button("Undo", action: undo).buttonStyle(.keyed(.plain)).foregroundStyle(.primary).underline().fontWeight(.semibold).help("Undo (⌘Z)") }
        }
        .font(Theme.text(13))
        .padding(.horizontal, 16).frame(height: 36)
        .floatingGlass(in: Capsule())
    }
}

// MARK: Side by side

/// Two to four photos with one zoom, so that the same spot is seen in each.
private struct CompareView: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var zoom: ZoomState
    @ObservedObject var marks: MarkBook
    let choices: ScreenChoices

    var body: some View {
        // On the way out there are none left for a moment, and a step of zero would end the app.
        let all = desk.compared, columns = all.count == 3 ? 3 : max(min(all.count, 2), 1)
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(Array(stride(from: 0, to: all.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(all[start..<min(start + columns, all.count)]) { item in
                        ComparedPhoto(desk: desk, marks: marks, item: item, choices: choices)
                    }
                }
            }
        }
    }
}

private struct ComparedPhoto: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook
    let item: CullItem
    let choices: ScreenChoices

    @ViewState private var picture: Picture?
    @ViewState private var full: Picture?
    @ViewState private var shape: PhotoCrop?

    private struct Shown: Equatable { let file: URL?, look: PhotoAdjustment }

    /// Each photo has its own, to see which one is blown.
    @StateObject private var meter = PhotoMeter()
    @AppStorage(Pen.shows, store: Storage.defaults) private var showsDrawings = true

    var body: some View {
        let isCurrent = desk.current?.id == item.id
        let look = desk.look(of: item), crop = look.crop
        let every = look.isEmpty ? full ?? desk.loader.ready(item, .full) : full
        let first = look.isEmpty ? desk.loader.best(item) : desk.loader.thumbnail(item.id, look).flatMap(Picture.init)
        let wish = choices.photoPaint.map { PhotoMeter.Wish(photo: item.id, picture: every ?? picture, paint: $0) } ?? PhotoMeter.Wish()
        PhotoCanvas(picture: picture ?? first, full: every, size: item.record.size(cropped: crop), zoom: desk.zoom, turn: marks.turn(of: item.id),
                    focusAreas: choices.cull.showsFocusPoints ? (item.record.facts?.focusAreas ?? []).compactMap { $0.inside(crop) } : [],
                    paint: meter.paint?.picture, guides: choices.photoGuides, pointed: choices.cull.showsTones ? desk.pointed : nil,
                    sketch: showsDrawings ? marks.sketch(on: item.id).inside(crop, of: item.record.pictureSize ?? CGSize(width: 3, height: 2)) : Sketch(),
                    // The first click chooses the photo, the next one zooms.
                    onClick: isCurrent ? nil : { desk.show(item.id) })
            .opacity(marks[item.id].flag == .reject ? 0.38 : 1)
            // At the top, because the marking bar lies over the bottom.
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) {
                    MarkBadge(marks: marks[item.id], hasGround: false)
                    // The number at the end of a name tells photos apart, so it is never what is cut.
                    Text(item.name).truncationMode(.head).layoutPriority(1)
                    let remarks = desk.remarks(on: item.id).map { loc(key: $0.rawValue) }.joined(separator: ", ")
                    if !remarks.isEmpty { Text(remarks) }
                }
                .font(Theme.text(12)).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 28)
                .captionGround(in: Capsule())
                .padding(10)
                .allowsHitTesting(false)
            }
            .overlay { if isCurrent { Rectangle().strokeBorder(.tint, lineWidth: 3).allowsHitTesting(false) } }
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(isCurrent ? [.isImage, .isSelected] : .isImage)
            .task(id: Shown(file: item.record.shown, look: look)) {
                // Of another shape, the old ones would be stretched.
                if shape != look.crop { (picture, full, shape) = (nil, nil, look.crop) }
                var raw: RawPhoto?
                if let plain = await desk.loader.load(item, .screen) {
                    if look.changesLight, let file = item.rawFile { raw = await RawRoom.shared.open(file, shown: plain) }
                    let made = await PhotoLab.shared.adjust(plain, look, raw: raw)
                    if !Task.isCancelled { picture = made }
                }
                guard !Task.isCancelled, let plain = await desk.loader.load(item, .full) else { return }
                let made = await PhotoLab.shared.adjust(plain, look, raw: raw)
                if !Task.isCancelled { full = made }
            }
            .task(id: wish) { await meter.follow(wish) }
    }
}

// MARK: Marking bar

/// The marks everyone needs, within reach of a finger.
private struct CullBar: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook
    let settings: ScreenSettings
    @Environment(\.keys) private var keys

    /// "Color label (6, 7, 8, 9)"
    private var colorTip: String {
        let all = [KeyCommand.red, .yellow, .green, .blue, .purple].compactMap { keys.shortcut(for: $0)?.title }
        return all.isEmpty ? loc("Color label") : loc("Color label (\(all.joined(separator: ", ")))")
    }

    var body: some View {
        if let current = desk.current {
            let marks = marks[current.id]
            HStack(spacing: 2) {
                BarButton(name: loc("Reject"), symbol: "xmark", command: .reject, isOn: marks.flag == .reject) { desk.run(.flag(.reject)) }
                BarButton(name: loc("Pick"), symbol: "flag.fill", command: .pick, isOn: marks.flag == .pick) { desk.run(.flag(.pick)) }
                BarDivider()
                ForEach(1...5, id: \.self) { star in
                    BarButton(name: MarkAction.stars(star).title, symbol: marks.stars >= star ? "star.fill" : "star", command: KeyCommand.stars[star], width: 34) { desk.run(.stars(star)) }
                }
                BarDivider()
                Menu {
                    ForEach(PhotoMarks.Color.allCases, id: \.self) { color in
                        Toggle(loc(key: color.rawValue.capitalized), isOn: Binding(get: { marks.color == color }, set: { _ in desk.run(.color(color)) }))
                    }
                } label: {
                    Circle().fill(marks.color?.shade ?? .clear).overlay(Circle().strokeBorder(.primary.opacity(0.6), lineWidth: 1.5))
                        .frame(width: 18, height: 18).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .help(colorTip)
                .accessibilityLabel("Color label")
                BarDivider()
                if let series = desk.series, series.isSure {
                    let isLocked = settings.isLocked(.combine, in: .photo)
                    BarButton(name: series.kind == .bracket ? loc("Preview the bracket as HDR") : loc("Preview the focus stack"), symbol: ToolSymbol.combined, command: .combine, isLocked: isLocked,
                              action: isLocked ? settings.offer : desk.toggleCombined)
                }
                if desk.group(of: current.id).count > 1 {
                    BarButton(name: loc("Keep this, reject others"), symbol: "checkmark.rectangle.stack", command: .keepOnly) { desk.keepOnly() }
                }
                BarButton(name: desk.isComparing ? loc("Stop comparing") : loc("Compare"), symbol: "rectangle.split.2x1", command: .compare, isOn: desk.isComparing) { desk.toggleCompare() }
            }
            .padding(.horizontal, 10)
            .frame(height: 56)
            .floatingGlass(in: Capsule(), isInteractive: true)
        }
    }
}

// MARK: Close-ups

/// Beside the photo, because nothing may lie over it: what can be adjusted, how it is exposed, what the camera wrote, and its faces.
/// While shooting it takes the place of the dials.
struct PhotoColumn: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    /// Finding faces takes too long for photos on a cable.
    var hasCloseUps = true
    /// Nil for photos that are still on a card.
    var flaws: FlawFinder?
    /// Only while shooting.
    var onSet: OnSet?
    /// Along the bottom of the window, where the dials can be too.
    var isRow = false
    /// The shutter button stands below while shooting.
    var hasShutter = false
    @Environment(\.keys) private var keys

    static func isShown(_ cull: CullChoices, hasCloseUps: Bool = true, isOnCard: Bool = false) -> Bool {
        (hasCloseUps && cull.showsCloseUps) || (cull.showsAdjusting && !isOnCard) || cull.showsTones || cull.showsDetails
    }

    private static let fade: CGFloat = 28
    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.panelCorner) }

    private var cull: CullChoices { settings.choices.cull }

    /// What the shutter button takes from this column while shooting.
    static let shutter: CGFloat = 164
    /// The Adjust card, with the space below it.
    private static let adjusting: CGFloat = 248
    /// The heading, and the space below it.
    private static let heading: CGFloat = 38
    /// Room for the lines about the photo.
    private static let notes: CGFloat = 220

    /// The histogram gets what the lines about the photo leave it. Without a shutter button there is more room, but the column should look
    /// the same wherever a photo is opened, so that does not count.
    private func tonesSize(in room: CGSize) -> ScopeCard.Size {
        let height = room.height - (hasShutter ? 0 : Self.shutter + Theme.gap) - Self.heading - (showsAdjusting ? Self.adjusting : 0) - (hasNotes ? Self.notes : 0)
        let short = TonesCard.shortHeight(width: room.width)
        return height < short ? .low : height < short + 170 ? .short : .full
    }

    var body: some View {
        // Knows its size, so that a photo with other numbers is no reason to measure the whole window again.
        GeometryReader { room in
            if let item = desk.current { cards(item, in: room.size).frame(width: room.size.width, height: room.size.height, alignment: .top) }
        }
    }

    @ViewBuilder private func cards(_ item: CullItem, in room: CGSize) -> some View {
        if isRow {
            HStack(alignment: .top, spacing: Theme.gap) {
                // The sliders need their width. The others share the rest.
                if showsAdjusting { adjust(item).frame(width: min(480, room.width * 0.45)).frame(maxHeight: .infinity, alignment: .top).background(Theme.panel, in: Self.shape).edged() }
                if cull.showsTones { tones(item, .low).frame(maxWidth: cull.showsDetails ? 320 : .infinity) }
                if cull.showsDetails { scroller { DetailsCard(item: item, isWide: true) }.background(Theme.panel, in: Self.shape).edged() }
                if hasCloseUps, cull.showsCloseUps, !showsAdjusting || room.width > 1300 { scroller { CloseUps(desk: desk, flaws: flaws, isLow: true) }.frame(width: 296) }
                if let onSet { OnSetCard(onSet: onSet, photo: item.id, isRow: true) }
                if !cull.showsColumn { Spacer(minLength: 0) }
                close
            }
        } else {
            let size = tonesSize(in: room)
            VStack(spacing: 6) {
                HStack {
                    Text("Photo").font(Theme.text(13, .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    close
                }
                .padding(.leading, 12)
                VStack(spacing: Theme.gap) {
                    // First what it needs, and the rest is for what goes on below.
                    if showsAdjusting { adjust(item).background(Theme.panel, in: Self.shape).edged().fixedSize(horizontal: false, vertical: true).layoutPriority(2) }
                    if cull.showsTones { tones(item, size).frame(height: size == .low ? 150 : nil).layoutPriority(1) }
                    if hasNotes {
                        scroller {
                            VStack(spacing: 16) {
                                if cull.showsDetails { DetailsCard(item: item).background(Theme.panel, in: Self.shape).edged() }
                                if hasCloseUps, cull.showsCloseUps { CloseUps(desk: desk, flaws: flaws) }
                            }
                        }
                        // The card lies on its foot and takes no room from the histogram, so nothing moves when it comes.
                        .safeAreaInset(edge: .bottom, spacing: 0) { onSetCard(item) }
                        .frame(minHeight: 120)
                    } else {
                        Spacer(minLength: 0)
                        onSetCard(item).layoutPriority(2)
                    }
                }
            }
        }
    }

    /// Whether anything stands below the histogram.
    private var hasNotes: Bool { (hasCloseUps && cull.showsCloseUps) || cull.showsDetails }

    /// A photo on a card has no place yet where this could be kept.
    private var showsAdjusting: Bool { (cull.showsAdjusting || desk.combined != nil) && !desk.isOnCard }

    @ViewBuilder private func adjust(_ item: CullItem) -> some View {
        if let combined = desk.combined { CombinedCard(preview: combined) } else { AdjustCard(desk: desk, marks: desk.marks, item: item, isLow: isRow) }
    }

    @ViewBuilder private func onSetCard(_ item: CullItem) -> some View {
        if let onSet { OnSetCard(onSet: onSet, photo: item.id) }
    }

    private func tones(_ item: CullItem, _ size: ScopeCard.Size) -> some View {
        TonesCard(meter: desk.meter, pointed: desk.pointed, settings: settings, item: item, isAdjusted: desk.adjustment.changesLight && !desk.showsOriginal, size: size).background(Theme.panel, in: Self.shape).edged()
    }

    /// What goes on below fades out, so that one can tell.
    private func scroller<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView { content().padding(.bottom, Self.fade) }
            .scrollIndicators(.never)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                }
            }
    }

    /// "Close. H or I brings it back."
    private var closeTip: String {
        let back = [KeyCommand.histogram, .photoInfo, .adjust].compactMap { keys.shortcut(for: $0, in: desk.isOnCard ? .card : .photo)?.title }
        return back.isEmpty ? loc("Close") : loc("Close. \(back.formatted(.list(type: .or).locale(Locale(identifier: WordTable.shared.language)))) brings it back.")
    }

    private var close: some View {
        Button {
            if onSet?.stop != nil { onSet?.endTour() }
            settings.choices.cull.showsColumn = false
        } label: {
            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.soft)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .help(closeTip)
        .accessibilityLabel("Close the column beside the photo")
    }
}

/// Every face of the photo, or else what the camera focused on, large enough to judge without zooming.
private struct CloseUps: View {
    @ObservedObject var desk: PhotoDesk
    /// Nil for photos that are still on a card.
    let flaws: FlawFinder?
    /// Along the bottom of the window, where a large one would not fit.
    var isLow = false

    /// The column can be dragged wider.
    @ViewState private var width: CGFloat = 296
    /// Two of them fit beside each other.
    private var half: CGFloat { (width - 12) / 2 }

    var body: some View {
        Group {
            if let item = desk.current {
                let check = desk.checks[item.id], faces = check?.faces ?? []
                VStack(alignment: .leading, spacing: 16) {
                    if faces.count > 2 {
                        LazyVGrid(columns: [GridItem(.fixed(half), spacing: 12), GridItem(.fixed(half))], alignment: .leading, spacing: 12) {
                            ForEach(Array(faces.enumerated()), id: \.offset) { face($1, check, side: half) }
                        }
                    } else {
                        ForEach(Array(faces.enumerated()), id: \.offset) { face($1, check, side: isLow ? half : width) }
                    }
                    if !faces.isEmpty, desk.group(of: item.id).count > 1 { GroupFacesButton(desk: desk, photo: item.id) }
                    if faces.count < 2 { focusPoint(item, check) }
                    if let flaws { FlawList(desk: desk, flaws: flaws, item: item, side: half) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 120) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Close-ups")
    }

    /// Said of the main face, as over the photo.
    private var isSofter: Bool { desk.current.map { desk.remarks(on: $0.id).contains(.softer) } ?? false }

    @ViewBuilder private func face(_ face: PhotoCheck.Face, _ check: PhotoCheck?, side: CGFloat) -> some View {
        if let picture = desk.wholePicture {
            // A little more than the face, so that hair and chin are in it.
            let pixels = max(face.area.width * picture.size.width, face.area.height * picture.size.height) * 1.35
            closeUp(picture, at: CGPoint(x: face.area.centerX, y: face.area.centerY), pixels, side, check?.words(for: face, isSofter: face == check?.faces.first && isSofter) ?? "")
        }
    }

    @ViewBuilder private func focusPoint(_ item: CullItem, _ check: PhotoCheck?) -> some View {
        if let picture = desk.wholePicture {
            let point = item.record.facts?.focusPoint
            // Two pixels for each point show every pixel on a Retina screen.
            let side = isLow ? half : width, pixels = 2 * side * picture.size.width / (item.record.pictureSize?.width ?? picture.size.width)
            closeUp(picture, at: point.map { CGPoint(x: $0.x, y: $0.y) } ?? CGPoint(x: 0.5, y: 0.5), pixels, side, point == nil ? loc("Middle, at 100%") : loc("Focus point, at 100%"))
        }
    }

    private func closeUp(_ picture: Picture, at spot: CGPoint, _ pixels: CGFloat, _ side: CGFloat, _ words: String) -> some View {
        let width = min(pixels / picture.size.width, 1), height = min(pixels / picture.size.height, 1)
        let area = CGRect(x: min(max(spot.x - width / 2, 0), 1 - width), y: min(max(spot.y - height / 2, 0), 1 - height), width: width, height: height)
        let turn = desk.current.map { desk.marks.turn(of: $0.id) } ?? LiveTurn.none
        return Button { desk.zoom.zoom(to: 1, at: desk.shownPlace(spot)) } label: {
            VStack(alignment: .leading, spacing: 6) {
                PictureCrop(picture: picture, area: area, turn: turn).frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 10))
                HStack(spacing: 5) {
                    if [loc("Eyes closed"), loc("Soft"), loc(key: PhotoCheck.Remark.softer.rawValue)].contains(words) { Image(systemName: "exclamationmark.triangle") }
                    Text(words)
                }
                .font(Theme.text(12)).foregroundStyle(Theme.soft).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .help("Look at this spot at 100%")
        .accessibilityLabel(words)
    }
}

/// Dust, hairs and a crooked label, each close up. Only looked for when asked, because it takes a moment for each photo.
private struct FlawList: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var flaws: FlawFinder
    let item: CullItem
    let side: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if flaws.busy.contains(item.id) {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking for dust and hair") }.foregroundStyle(Theme.soft)
            } else if let found = flaws.found[item.id] {
                Text(found.isEmpty ? flaws.nothing(in: item.id) : found.count == 1 ? loc("1 place to check") : loc("\(found.count) places to check")).font(Theme.text(13, .semibold))
                LazyVGrid(columns: [GridItem(.fixed(side), spacing: 12), GridItem(.fixed(side))], alignment: .leading, spacing: 12) {
                    ForEach(found) { flaw in place(flaw) }
                }
            } else {
                Button("Look for Dust and Hair", systemImage: "sparkle.magnifyingglass") { Task { await flaws.look(at: item, desk.loader) } }
            }
        }
        .font(Theme.text(12))
    }

    @ViewBuilder private func place(_ flaw: Flaw) -> some View {
        if let area = flaw.area, let picture = desk.wholePicture {
            // Enough around it to see where on the product it is.
            let width = min(max(area.width * 1.6, 0.06), 1), height = min(width * picture.size.width / picture.size.height, 1)
            let shown = CGRect(x: min(max(area.centerX - width / 2, 0), 1 - width), y: min(max(area.centerY - height / 2, 0), 1 - height), width: width, height: height)
            let turn = desk.marks.turn(of: item.id)
            Button {
                desk.zoom.zoom(to: 1, at: desk.shownPlace(CGPoint(x: area.centerX, y: area.centerY)))
                desk.outlined = [area]
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    PictureCrop(picture: picture, area: shown, turn: turn).frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 10))
                    Text(flaw.words).foregroundStyle(Theme.soft).lineLimit(2, reservesSpace: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.keyed(.plain))
            .help("Look at this place at 100%")
            .contextMenu { Button("Ignore This Spot") { flaws.dismiss(flaw, on: item.id) } }
        } else {
            Label(flaw.words, systemImage: flaw.symbol).foregroundStyle(Theme.soft)
        }
    }
}

/// Part of a photo that is in memory already. Nothing is copied.
struct PictureCrop: NSViewRepresentable {
    let picture: Picture
    let area: CGRect
    var turn = LiveTurn.none

    /// A layer counts the part it shows from the bottom, unless its view counts from the top.
    final class FromTheTop: NSView {
        let photo = CALayer()

        override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            photo.bounds = CGRect(origin: .zero, size: bounds.size)
            photo.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> FromTheTop {
        let view = FromTheTop()
        view.wantsLayer = true
        view.photo.contentsGravity = .resizeAspect
        view.layer?.addSublayer(view.photo)
        return view
    }

    func updateNSView(_ view: FromTheTop, context: Context) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.photo.contents = picture.surface
        view.photo.contentsRect = area
        view.photo.setAffineTransform(turn.transform)
        CATransaction.commit()
    }
}

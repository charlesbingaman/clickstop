import AppKit
import Library
import LiveTools
import Merging
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Several photos seen as the one they were taken for: a focus stack that is sharp throughout, or a bracket that shows its light and its dark parts.
/// It answers on the set whether anything is missing. The photos stay as they are, and nothing is written until someone asks for a copy.
@MainActor
final class CombinedPreview: ObservableObject {
    typealias Kind = PhotoSeries.Kind

    /// What is good about the series, and what is missing.
    struct Finding: Equatable, Identifiable {
        enum Tone { case good, missing, note }
        let tone: Tone
        let words: String
        var advice: String?
        var id: String { words }
    }

    /// As they were taken.
    let items: [CullItem]
    @Published private(set) var kind: Kind
    @Published private(set) var picture: Picture?
    /// How many photos are in it already.
    @Published private(set) var count = 0
    @Published private(set) var isDone = false
    @Published private(set) var findings: [Finding] = []
    /// Lies over the picture: which photo is sharp where, or where light is lost.
    @Published private(set) var paint: Picture?
    @Published var showsMap = false
    @Published private(set) var isSaving = false
    @Published private(set) var saved: URL?

    private var working: Task<Void, Never>?

    /// The long side in pixels. It fills a screen, a photo of 45 megapixels takes a fifth of a second, and the memory stays below half a gigabyte.
    nonisolated static let pixels = 2560

    init(_ items: [CullItem], kind: Kind) {
        // The library has them oldest first, and the filmstrip while shooting newest first.
        self.items = (items.first?.record.date ?? .distantPast) > (items.last?.record.date ?? .distantPast) ? items.reversed() : items
        self.kind = kind
        start()
    }

    func show(_ kind: Kind) {
        guard kind != self.kind else { return }
        self.kind = kind
        start()
    }

    func stop() { working?.cancel() }

    /// "HDR preview of 5 photos"
    var title: String {
        switch (kind, isDone) {
        case (.bracket, true): loc("HDR preview of \(items.count) photos")
        case (.bracket, false): loc("HDR preview, \(count) of \(items.count) photos")
        case (.stack, true): loc("Focus stack preview of \(items.count) photos")
        case (.stack, false): loc("Focus stack preview, \(count) of \(items.count) photos")
        }
    }

    private func start() {
        working?.cancel()
        (count, isDone, findings, paint, saved) = (0, false, [], nil, nil)
        let kind = kind, order = Self.order(items, kind), merger = Merger(kind)
        working = Task {
            var shown = ContinuousClock.now
            for (index, item) in order.enumerated() {
                await merger.add(item)
                guard !Task.isCancelled else { return }
                count = index + 1
                // It can be seen to grow, without holding up the rest.
                if index == 0 || (index < order.count - 1 && ContinuousClock.now - shown > .milliseconds(400)), let picture = await merger.picture() {
                    guard !Task.isCancelled else { return }
                    self.picture = picture
                    shown = .now
                }
            }
            let result = await merger.finish()
            guard !Task.isCancelled else { return }
            if let picture = result.picture { self.picture = picture }
            (findings, paint, isDone) = (result.findings, result.paint, true)
        }
    }

    /// A stack is joined from one end to the other. The others of a bracket lie on the photo in the middle, those closest to it first.
    static func order(_ items: [CullItem], _ kind: Kind) -> [CullItem] {
        guard kind == .bracket else { return items }
        let known = items.enumerated().map { (item: $1, exposure: PhotoSeries.exposure(of: $1.record) ?? Double($0)) }.sorted { $0.exposure < $1.exposure }
        guard !known.isEmpty else { return [] }
        let middle = known[known.count / 2].exposure
        return known.sorted { abs($0.exposure - middle) < abs($1.exposure - middle) }.map(\.item)
    }

    /// Writes a JPEG for the client, turned as it is on screen. It never replaces a file.
    func save(in folder: URL, turn: LiveTurn) async throws -> URL {
        guard let picture, let first = items.first else { throw CocoaError(.fileWriteUnknown) }
        isSaving = true
        defer { isSaving = false }
        let name = first.name + (kind == .bracket ? " HDR" : " Stack"), orientation = [LiveTurn.none: 1, .right: 6, .half: 3, .left: 8][turn] ?? 1
        let file = try await Task.detached(priority: .userInitiated) {
            guard let image = picture.image, let turned = PhotoDecoder.turned(image, orientation) else { throw CocoaError(.fileWriteUnknown) }
            return try PreviewStudio.save(turned, as: name, in: folder)
        }.value
        saved = file
        return file
    }
}

/// Does the work away from the main thread, one photo after the other, so that only one is open at a time.
private actor Merger {
    private let kind: PhotoSeries.Kind
    private let stack = FocusStack(), bracket = Bracket()
    private var colors: CGColorSpace?
    private var unopened = 0, total = 0

    init(_ kind: PhotoSeries.Kind) { self.kind = kind }

    func add(_ item: CullItem) async {
        total += 1
        guard let sheet = await open(item) else { return unopened += 1 }
        if kind == .stack { stack.add(sheet) } else { bracket.add(sheet) }
    }

    private func open(_ item: CullItem) async -> Sheet? {
        let pixels = CombinedPreview.pixels, small: Picture?
        if item.picture == nil, let file = item.record.shown {
            small = autoreleasepool { PhotoDecoder.surface(of: file, isPreview: false)?.shrunk(to: pixels)?.unpacked }
        } else {
            small = await item.image(maxPixels: pixels).flatMap(Picture.init)
        }
        guard let small else { return nil }
        if colors == nil { colors = small.colors }
        CVPixelBufferLockBaseAddress(small.buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(small.buffer, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(small.buffer) else { return nil }
        return Sheet(bytes, width: small.width, height: small.height, rowBytes: CVPixelBufferGetBytesPerRow(small.buffer), isBlueFirst: true)
    }

    func picture() -> Picture? {
        guard let sheet = kind == .stack ? stack.picture() : bracket.picture() else { return nil }
        return Self.drawn(sheet.width, sheet.height, colors ?? CGColorSpace(name: CGColorSpace.sRGB)!) { sheet.write(to: $0, rowBytes: $1, isBlueFirst: true) }
    }

    func finish() -> (picture: Picture?, findings: [CombinedPreview.Finding], paint: Picture?) {
        let strays = unopened + (kind == .stack ? stack.strays : bracket.strays).count
        let findings = kind == .stack ? CombinedPreview.findings(stack.check(), count: total, strays: strays) : CombinedPreview.findings(bracket.check(), count: total, strays: strays)
        return (picture(), findings, kind == .stack ? stackPaint() : bracketPaint())
    }

    private static func drawn(_ width: Int, _ height: Int, _ colors: CGColorSpace, _ write: (UnsafeMutableRawPointer, Int) -> Void) -> Picture? {
        guard let buffer = Picture.buffer(width, height, kCVPixelFormatType_32BGRA, colors) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let bytes = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        write(bytes, CVPixelBufferGetBytesPerRow(buffer))
        return Picture(buffer)
    }

    /// Half transparent, with the colors mixed in already as the graphics card wants them.
    private static func painted(_ width: Int, _ height: Int, _ color: (Int) -> (red: Double, green: Double, blue: Double)?) -> Picture? {
        drawn(width, height, CGColorSpace(name: CGColorSpace.sRGB)!) { bytes, rowBytes in
            for y in 0..<height {
                let row = (bytes + y * rowBytes).assumingMemoryBound(to: UInt8.self)
                for x in 0..<width {
                    let color = color(y * width + x), cover = color == nil ? 0 : 0.6
                    for (part, value) in [color?.blue, color?.green, color?.red].enumerated() { row[x * 4 + part] = UInt8((value ?? 0) * cover * 255) }
                    row[x * 4 + 3] = UInt8(cover * 255)
                }
            }
        }
    }

    private func stackPaint() -> Picture? {
        guard let map = stack.map() else { return nil }
        let last = Double(max(stack.count - 1, 1))
        return Self.painted(map.width, map.height) { map.photo[$0] < 0 ? nil : CombinedPreview.color(at: Double(map.photo[$0]) / last) }
    }

    private func bracketPaint() -> Picture? {
        guard let map = bracket.map() else { return nil }
        // White is red and black is blue, as with the warnings for one photo.
        return Self.painted(map.width, map.height) { [1: (1, 0.15, 0.1), 2: (0.15, 0.4, 1), 3: (1, 0.8, 0.1)][map.kind[$0]] }
    }
}

// MARK: What it says

extension CombinedPreview {
    /// From the first photo of a stack to the last: from yellow over red to blue, which also differ in brightness for eyes that see few colors.
    nonisolated static func color(at part: Double) -> (red: Double, green: Double, blue: Double) {
        let stops: [(Double, Double, Double)] = [(1, 0.88, 0.2), (0.98, 0.5, 0.2), (0.8, 0.22, 0.47), (0.45, 0.16, 0.68), (0.12, 0.2, 0.75)]
        let place = min(max(part, 0), 1) * Double(stops.count - 1), low = min(Int(place), stops.count - 2), more = place - Double(low), a = stops[low], b = stops[low + 1]
        return (a.0 + (b.0 - a.0) * more, a.1 + (b.1 - a.1) * more, a.2 + (b.2 - a.2) * more)
    }

    nonisolated private static func percent(_ part: Double) -> String { part < 0.01 ? "\((part * 1000).rounded() / 10)%" : "\(Int((part * 100).rounded()))%" }

    nonisolated private static func left(out strays: Int, of count: Int) -> [Finding] {
        guard strays > 0 else { return [] }
        return [Finding(tone: .missing, words: strays == 1 ? loc("1 photo was left out") : loc("\(strays) photos were left out"),
                        advice: strays == 1 ? loc("It does not show the same thing as the others, or could not be opened.") : loc("They do not show the same thing as the others, or could not be opened."))]
    }

    nonisolated static func findings(_ check: FocusStack.Check, count: Int, strays: Int) -> [Finding] {
        var all: [Finding] = []
        if !check.hasDetail {
            all.append(Finding(tone: .note, words: loc("The focus cannot be judged here"), advice: loc("There is too little fine detail that gets sharp and soft. Zoom in to see for yourself.")))
        } else if let wanted = check.wanted {
            all.append(Finding(tone: .missing, words: loc("Gaps in focus between the photos"), advice: loc("It gets soft halfway from one to the next. Take about \(wanted) photos over the same distance instead of \(count - strays), with smaller steps.")))
        } else if check.between != nil {
            all.append(Finding(tone: .good, words: loc("No gaps in focus")))
        }
        // One photo at the end of many covers half a step only. If it has much more, the subject may go on beyond it.
        let much = max(0.25, 1.5 / Double(max(count, 1)))
        if check.hasDetail, count > 2 {
            if check.atStart > much {
                all.append(Finding(tone: .note, words: loc("\(percent(check.atStart)) of the detail is sharpest in the first photo"), advice: loc("Start the stack a little earlier if that end is still soft.")))
            }
            if check.atEnd > much {
                all.append(Finding(tone: .note, words: loc("\(percent(check.atEnd)) of the detail is sharpest in the last photo"), advice: loc("Let the stack go on a little further if that end is still soft.")))
            }
        }
        return all + left(out: strays, of: count)
    }

    nonisolated static func findings(_ check: Bracket.Check, count: Int, strays: Int) -> [Finding] {
        // A glint or a lamp is always white.
        let little = 0.001
        var all = [
            check.burnt > little ? Finding(tone: .missing, words: loc("\(percent(check.burnt)) is white in every photo"), advice: loc("Take a darker one too, unless it is a lamp or a glint.")) : Finding(tone: .good, words: loc("Highlights hold")),
            check.blocked > little ? Finding(tone: .missing, words: loc("\(percent(check.blocked)) is black in every photo"), advice: loc("Take a brighter one too if there should be something to see.")) : Finding(tone: .good, words: loc("Shadows hold")),
        ]
        if check.moved > 0.01 { all.append(Finding(tone: .note, words: loc("Something moved in \(percent(check.moved))"), advice: loc("There, the preview shows the photo with the middle exposure."))) }
        return all + left(out: strays, of: count)
    }
}

// MARK: On the photo page

extension PhotoDesk {
    /// The photos that would be combined, and as what. Those side by side were chosen by hand.
    var series: (items: [CullItem], kind: PhotoSeries.Kind, isSure: Bool)? {
        guard !isOnCard else { return nil }
        if isComparing {
            let values = compared.compactMap { PhotoSeries.exposure(of: $0.record) }
            return (compared, (values.max() ?? 0) - (values.min() ?? 0) > 0.9 ? .bracket : .stack, false)
        }
        guard let place = currentPlace, let found = PhotoSeries.around(place, in: items.map(\.record), kind: { SeriesFolders.kind(of: $0) == "Stack" ? .stack : SeriesFolders.kind(of: $0) == "Bracket" ? .bracket : nil }) else { return nil }
        return (Array(items[found.photos]), found.kind, found.isSure)
    }

    func toggleCombined() {
        if combined != nil { return combined = nil }
        guard !isOnCard else { return say(loc("Import the photos first, then you can combine them"), canUndo: false) }
        guard let series else { return say(loc("This photo has no others taken right before or after it"), canUndo: false) }
        combine(series.items, as: series.kind)
    }

    /// Saves what is on show for the client.
    func saveCombined() {
        guard let combined, combined.isDone, !combined.isSaving, let current else { return }
        if let saved = combined.saved { return NSWorkspace.shared.activateFileViewerSelecting([saved]) }
        let folder = previewFolder(current.id), turn = marks.turn(of: current.id)
        Task {
            do {
                let file = try await combined.save(in: folder, turn: turn)
                say(loc("Saved as \(file.lastPathComponent)"), canUndo: false)
            } catch {
                onProblem(loc("The preview was not saved. \(error.localizedDescription)"))
            }
        }
    }
}

/// The combined picture at the place of the photo, with the same zoom.
struct CombinedStage: View {
    let desk: PhotoDesk
    @ObservedObject var preview: CombinedPreview
    let settings: ScreenSettings
    let item: CullItem
    let room: ClearRoom
    let turn: LiveTurn

    var body: some View {
        let picture = preview.picture ?? desk.picture
        // 100 percent are the pixels of the preview, so that it is never judged enlarged.
        PhotoCanvas(picture: picture, full: nil, size: preview.picture?.size ?? item.record.size(cropped: nil), zoom: desk.zoom, room: room, turn: turn,
                    paint: preview.showsMap ? preview.paint : nil, guides: settings.choices.photoGuides,
                    pointed: settings.choices.cull.showsTones ? desk.pointed : nil, onSwipe: { desk.next($0) })
            .accessibilityLabel(preview.title)
            .overlay(alignment: .top) {
                HStack(spacing: 10) {
                    if !preview.isDone { ProgressView().controlSize(.small) }
                    Text(preview.title).fontWeight(.semibold)
                }
                .font(Theme.text(13)).monospacedDigit().lineLimit(1)
                .padding(.horizontal, 14).frame(height: 32)
                .captionGround(in: Capsule())
                .padding(.top, 16)
                .allowsHitTesting(false)
            }
    }
}

/// The same picture on the client's display, without the map.
struct CombinedForClient: View {
    @ObservedObject var preview: CombinedPreview
    let waiting: Picture?
    let zoom: ZoomState
    let turn: LiveTurn

    var body: some View {
        if let picture = preview.picture ?? waiting {
            let size = turn.isSideways ? CGSize(width: picture.height, height: picture.width) : picture.size
            PhotoCanvas(picture: picture, full: nil, size: picture.size, zoom: zoom, turn: turn).aspectRatio(size, contentMode: .fit).allowsHitTesting(false)
        }
    }
}

/// Measures the finished picture for the histogram.
struct CombinedMeter: View {
    let desk: PhotoDesk
    @ObservedObject var preview: CombinedPreview
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        let isWanted = preview.isDone && settings.choices.cull.showsTones
        let wish = isWanted ? PhotoMeter.Wish(photo: desk.current?.id, picture: preview.picture, scope: ScopeWish(settings.choices.scopes, area: nil, turn: desk.current.map { desk.marks.turn(of: $0.id) } ?? .none)) : PhotoMeter.Wish()
        Color.clear.task(id: wish) { if isWanted { await desk.meter.follow(wish) } }
    }
}

/// At the place of the marks.
struct CombinedBar: View {
    let desk: PhotoDesk
    @ObservedObject var preview: CombinedPreview

    var body: some View {
        HStack(spacing: 2) {
            Picker("Combine as", selection: Binding(get: { preview.kind }, set: { preview.show($0) })) {
                Text("HDR").tag(CombinedPreview.Kind.bracket)
                Text("Focus Stack").tag(CombinedPreview.Kind.stack)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large).fixedSize().padding(.horizontal, 6)
            .help("How the photos are combined")
            BarDivider()
            BarButton(name: preview.kind == .stack ? loc("Show which photo is sharp where") : loc("Show where light is lost"), symbol: ToolSymbol.combinedMap, isOn: preview.showsMap) { preview.showsMap.toggle() }
                .dimmed(preview.paint == nil)
            BarDivider()
            words(preview.saved == nil ? loc("Save JPEG") : loc("Show in Finder"), weight: .regular, action: desk.saveCombined)
                .help(preview.saved == nil ? loc("Save a copy for the client, 2,560 pixels wide. Your photos stay as they are") : loc("Show the copy in Finder"))
                .dimmed(!preview.isDone || preview.isSaving)
            words(loc("Done"), weight: .semibold, action: desk.toggleCombined).help("Back to the single photo (Esc)")
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .floatingGlass(in: Capsule(), isInteractive: true)
    }

    private func words(_ title: String, weight: Font.Weight, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(Theme.text(13, weight)).lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle()) }.buttonStyle(.keyed(.plain))
    }
}

/// What was found, at the place of the sliders, which are for one photo.
struct CombinedCard: View {
    @ObservedObject var preview: CombinedPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(preview.kind == .bracket ? loc("Bracket") : loc("Focus Stack")).font(Theme.text(13, .semibold)).accessibilityAddTraits(.isHeader)
            if preview.isDone {
                ForEach(preview.findings) { finding in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: Self.symbol(finding.tone)).foregroundStyle(Self.color(finding.tone)).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(finding.words).fontWeight(.medium)
                            if let advice = finding.advice { Text(advice).foregroundStyle(Theme.soft) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                if preview.showsMap { legend }
            } else {
                ProgressView(value: Double(preview.count), total: Double(max(preview.items.count, 1)))
                    .accessibilityLabel("Combining photos")
            }
        }
        .font(Theme.text(12))
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    static func symbol(_ tone: CombinedPreview.Finding.Tone) -> String {
        switch tone {
        case .good: "checkmark.circle.fill"
        case .missing: "exclamationmark.triangle.fill"
        case .note: "info.circle"
        }
    }

    private static func color(_ tone: CombinedPreview.Finding.Tone) -> AnyShapeStyle {
        switch tone {
        case .good: AnyShapeStyle(.green)
        case .missing: AnyShapeStyle(.orange)
        case .note: AnyShapeStyle(Theme.soft)
        }
    }

    @ViewBuilder private var legend: some View {
        Divider()
        if preview.kind == .stack {
            VStack(spacing: 4) {
                LinearGradient(colors: stride(from: 0.0, through: 1, by: 0.125).map(Self.shade), startPoint: .leading, endPoint: .trailing)
                    .frame(height: 10).clipShape(Capsule())
                HStack { Text("Sharp in the first photo"); Spacer(); Text("Last") }.foregroundStyle(Theme.soft)
            }
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                line(Color(.sRGB, red: 1, green: 0.15, blue: 0.1), loc("White in every photo"))
                line(Color(.sRGB, red: 0.15, green: 0.4, blue: 1), loc("Black in every photo"))
                line(Color(.sRGB, red: 1, green: 0.8, blue: 0.1), loc("Something moved"))
            }
        }
    }

    private func line(_ color: Color, _ words: String) -> some View {
        HStack(spacing: 8) { Circle().fill(color).frame(width: 10, height: 10).frame(width: 18); Text(words).foregroundStyle(Theme.soft) }
    }

    private static func shade(_ part: Double) -> Color {
        let color = CombinedPreview.color(at: part)
        return Color(.sRGB, red: color.red, green: color.green, blue: color.blue)
    }
}

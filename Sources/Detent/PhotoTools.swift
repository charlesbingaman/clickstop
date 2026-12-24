import AppKit
import ImageIO
import Library
import LiveTools
import Shoots
import SwiftUI
import UniformTypeIdentifiers

/// The histogram and the notes of the photo on show. Beside the photo where there is a side column, and in a corner beside the live view.
struct PhotoPanel: View {
    let desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let item: CullItem

    static let width: CGFloat = 320

    var body: some View {
        let cull = settings.choices.cull
        VStack(spacing: Theme.gap) {
            if cull.showsTones { TonesCard(meter: desk.meter, pointed: desk.pointed, settings: settings, item: item).background(.regularMaterial, in: Self.shape) }
            if cull.showsDetails { DetailsCard(item: item, scrolls: true).background(.regularMaterial, in: Self.shape).clipShape(Self.shape) }
        }
        .frame(width: Self.width)
    }

    static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.panelCorner) }
}

// MARK: Histogram

/// How bright the photo is, how much of it is blown or blocked, and the color under the pointer.
struct TonesCard: View {
    @ObservedObject var meter: PhotoMeter
    let pointed: PointedColor
    @ObservedObject var settings: ScreenSettings
    let item: CullItem

    private var cull: CullChoices { settings.choices.cull }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToneChart(tones: meter.tones, choices: $settings.choices.cull).frame(height: 96)
            HStack {
                warning("Shadows", meter.tones?.blocked(at: cull.limits), $settings.choices.cull.showsShadows, TonePaint.shadowColor,
                        "Paint blocked shadows blue (J). All three colors are at \(Int(cull.limits.shadows))% or below there.")
                Spacer()
                warning("Highlights", meter.tones?.blown(at: cull.limits), $settings.choices.cull.showsHighlights, TonePaint.highlightColor,
                        "Paint blown highlights red (E). At least one color is at \(Int(cull.limits.highlights))% or above there.")
            }
            ColorLine(pointed: pointed)
            Text(source).font(Theme.text(11)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
    }

    /// What was measured. A RAW often holds more in its highlights and shadows than the picture that stands for it.
    private var source: String {
        guard let file = item.record.shown else { return "Measured on the camera's preview." }
        if PhotoKinds.isRaw(file) { return "Measured on the JPEG inside the RAW. The RAW itself often holds more." }
        return ["jpg", "jpeg"].contains(file.pathExtension.lowercased()) ? "Measured on the JPEG." : "Measured on the \(file.pathExtension.uppercased()) file."
    }

    private func warning(_ name: String, _ part: Double?, _ isOn: Binding<Bool>, _ color: Int, _ help: String) -> some View {
        // The color is the one on the photo. A blue button for "on" would hide it.
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: Theme.notch).fill(isOn.wrappedValue ? Color(hex: color) : .clear)
                    .overlay(RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(Color(hex: color), lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                Text("\(name) \(part.map(PhotoTones.text) ?? "")").monospacedDigit().lineLimit(1)
            }
        }
        .buttonStyle(.bordered)
        .help(help)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }
}

/// From black on the left to white on the right. While a warning is on, its limit is a line that can be dragged.
private struct ToneChart: View {
    let tones: PhotoTones?
    @Binding var choices: CullChoices

    private enum Limit { case shadows, highlights }
    @ViewState private var held: Limit?
    @ViewState private var hasCursor = false

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.control).fill(.black.opacity(0.35))
                Canvas { context, size in draw(context, size) }.clipShape(RoundedRectangle(cornerRadius: Theme.control))
                if choices.showsShadows { line(TonePaint.shadowColor, "Limit for shadows", choices.limits.shadows, width) { change(.shadows, to: $0) } }
                if choices.showsHighlights { line(TonePaint.highlightColor, "Limit for highlights", choices.limits.highlights, width) { change(.highlights, to: $0) } }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let limit = held ?? nearest(to: drag.startLocation.x, width)
                guard let limit else { return }
                held = limit
                change(limit, to: Double(drag.location.x / width) * 100)
            }.onEnded { _ in held = nil })
            .onContinuousHover { phase in
                if case .active(let place) = phase { point(nearest(to: place.x, width) != nil) } else { point(false) }
            }
            .onDisappear { point(false) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Histogram")
        .help(choices.showsShadows || choices.showsHighlights ? "Drag a line to change where the warning starts" : "From black on the left to white on the right")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        var context = context
        for part in 1..<4 {
            let x = (size.width * CGFloat(part) / 4).rounded()
            context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(0.12)))
        }
        guard let tones else { return }
        let heights = tones.heights()
        func outline(_ list: [Double]) -> Path {
            var path = Path()
            for (index, height) in list.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(list.count - 1), y: size.height - (size.height - 4) * height)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }
        func area(_ list: [Double]) -> Path {
            var path = outline(list)
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
            path.closeSubpath()
            return path
        }
        // Light adds up: where all three colors are, it is gray.
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(area(heights.red), with: .color(Color(hex: 0xB03028)))
            layer.fill(area(heights.green), with: .color(Color(hex: 0x2A8F48)))
            layer.fill(area(heights.blue), with: .color(Color(hex: 0x2A50B8)))
        }
        context.stroke(outline(heights.brightness), with: .color(.white.opacity(0.9)), lineWidth: 1.5)
    }

    private func line(_ color: Int, _ name: String, _ percent: Double, _ width: CGFloat, _ change: @escaping (Double) -> Void) -> some View {
        Rectangle().fill(Color(hex: color)).frame(width: 2)
            .overlay(alignment: .top) { RoundedRectangle(cornerRadius: Theme.notch).fill(Color(hex: color)).frame(width: 10, height: 14) }
            .offset(x: min(max(width * percent / 100 - 1, 4), width - 6))
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue("\(Int(percent.rounded())) percent")
            .accessibilityAdjustableAction { change(percent + ($0 == .increment ? 1 : -1)) }
    }

    /// The line within reach of a finger, if its warning is on.
    private func nearest(to x: CGFloat, _ width: CGFloat) -> Limit? {
        var found: [(Limit, CGFloat)] = []
        if choices.showsShadows { found.append((.shadows, abs(x - width * choices.limits.shadows / 100))) }
        if choices.showsHighlights { found.append((.highlights, abs(x - width * choices.limits.highlights / 100))) }
        return found.filter { $0.1 < 22 }.min { $0.1 < $1.1 }?.0
    }

    private func change(_ limit: Limit, to percent: Double) {
        func limited(_ range: ClosedRange<Double>) -> Double { min(max(percent.rounded(), range.lowerBound), range.upperBound) }
        switch limit {
        case .shadows: choices.limits.shadows = limited(ToneLimits.shadowRange)
        case .highlights: choices.limits.highlights = limited(ToneLimits.highlightRange)
        }
    }

    private func point(_ isNear: Bool) {
        guard isNear != hasCursor else { return }
        hasCursor = isNear
        if isNear { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
    }
}

/// The color under the pointer in three ways. It keeps its place while the pointer is elsewhere.
private struct ColorLine: View {
    @ObservedObject var pointed: PointedColor

    var body: some View {
        let reading = pointed.reading
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: Theme.control).fill(reading.map { Color(cgColor: $0.color) } ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(.white.opacity(0.35)))
                .frame(width: 30, height: 30)
            column(reading?.spaceName ?? "RGB", reading.map { [$0.patch.red, $0.patch.green, $0.patch.blue] }, 78)
            column("HSB", reading.map { [$0.patch.hsb.hue, $0.patch.hsb.saturation, $0.patch.hsb.brightness] }, 74)
            column("Lab", reading?.lab, 74)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("The color under the pointer, averaged over 5 by 5 pixels of the photo")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Color under the pointer")
    }

    private func column(_ name: String, _ values: [Double]?, _ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Theme.text(11)).foregroundStyle(Theme.soft)
            // Without a minus before a zero.
            Text(values?.map { "\(Int($0.rounded()))" }.joined(separator: " ") ?? "–").font(Theme.text(12, .medium)).monospacedDigit()
        }
        .lineLimit(1)
        .frame(width: width, alignment: .leading)
    }
}

// MARK: Notes

/// What the camera wrote, in words, for the side column and the library's inspector.
struct PhotoNotes {
    struct Line: Identifiable {
        let name: String
        let value: String
        var id: String { name }
    }

    struct Group: Identifiable {
        let name: String
        let lines: [Line]
        var id: String { name }
    }

    var facts: PhotoFacts
    var details: PhotoDetails

    /// Read away from the main thread, and only while someone is looking.
    static func read(_ item: CullItem) async -> PhotoNotes {
        let known = item.record.facts ?? PhotoFacts()
        // A RAW says more than its JPEG.
        guard let file = item.record.files.first(where: PhotoKinds.isRaw) ?? item.record.files.first else { return PhotoNotes(facts: known, details: PhotoDetails()) }
        return await Task.detached(priority: .userInitiated) {
            if let details = PhotoDetails(file) { return PhotoNotes(facts: known, details: details) }
            return SystemNotes.read(file, known)
        }.value
    }

    /// Only what there is.
    var groups: [Group] {
        func group(_ name: String, _ all: KeyValuePairs<String, String?>) -> Group {
            Group(name: name, lines: all.compactMap { name, value in value.map { Line(name: name, value: $0) } })
        }
        let parts = facts.exposure
        let shutter = parts.first { $0.hasSuffix(" s") }, aperture = parts.first { $0.hasPrefix("f/") }, length = parts.first { $0.hasSuffix(" mm") }
        let iso = facts.iso.map { "\($0)" }
        let exposure: KeyValuePairs<String, String?> = [
            "Shutter speed": shutter, "Aperture": aperture, "ISO": iso, "Compensation": bias,
            "Mode": details.program, "Metering": details.metering, "Flash": details.flash,
        ]
        let color: KeyValuePairs<String, String?> = [
            "White balance": details.whiteBalance, "Picture style": details.pictureStyle, "Color space": details.colorSpace,
        ]
        let camera: KeyValuePairs<String, String?> = [
            "Camera": facts.camera, "Serial number": details.serialNumber, "Firmware": details.firmware,
            "Lens": facts.lens, "Focal length": length, "Lens serial number": details.lensSerialNumber,
        ]
        let rights: KeyValuePairs<String, String?> = ["Photographer": details.artist, "Copyright": details.copyright]
        let groups = [group("Exposure", exposure), group("Color", color), group("Camera", camera), group("Rights", rights)]
        return groups.filter { !$0.lines.isEmpty }
    }

    /// "+0.7 EV". Nothing without compensation.
    private var bias: String? {
        guard let value = facts.exposureBias, value != 0 else { return nil }
        return "\(value > 0 ? "+" : "−")\(abs(value).formatted(.number.precision(.fractionLength(0...1)))) EV"
    }
}

/// For the formats that only macOS can read.
private enum SystemNotes {
    static func read(_ file: URL, _ known: PhotoFacts) -> PhotoNotes {
        var facts = known, details = PhotoDetails()
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let all = CGImageSourceCopyPropertiesAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any] else {
            return PhotoNotes(facts: facts, details: details)
        }
        let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:], main = all[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        func number(_ name: CFString) -> Double? { exif[name] as? Double }
        func whole(_ name: CFString) -> Int? { exif[name] as? Int }
        facts.camera = facts.camera ?? main[kCGImagePropertyTIFFModel] as? String
        facts.lens = facts.lens ?? exif[kCGImagePropertyExifLensModel] as? String
        facts.shutter = facts.shutter ?? number(kCGImagePropertyExifExposureTime)
        facts.aperture = facts.aperture ?? number(kCGImagePropertyExifFNumber)
        facts.iso = facts.iso ?? (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first
        facts.focalLength = facts.focalLength ?? number(kCGImagePropertyExifFocalLength)
        facts.exposureBias = facts.exposureBias ?? number(kCGImagePropertyExifExposureBiasValue)
        details.program = whole(kCGImagePropertyExifExposureProgram).flatMap(PhotoDetails.program)
        details.metering = whole(kCGImagePropertyExifMeteringMode).flatMap(PhotoDetails.metering)
        details.flash = whole(kCGImagePropertyExifFlash).map(PhotoDetails.flash)
        details.whiteBalance = whole(kCGImagePropertyExifWhiteBalance).map { PhotoDetails.whiteBalance(isManual: $0 == 1) }
        details.colorSpace = all[kCGImagePropertyProfileName] as? String ?? whole(kCGImagePropertyExifColorSpace).flatMap { PhotoDetails.colorSpace($0, isFromCamera: false) }
        details.serialNumber = PhotoDetails.serial(exif[kCGImagePropertyExifBodySerialNumber] as? String)
        details.lensSerialNumber = PhotoDetails.serial(exif[kCGImagePropertyExifLensSerialNumber] as? String)
        details.artist = main[kCGImagePropertyTIFFArtist] as? String
        details.copyright = main[kCGImagePropertyTIFFCopyright] as? String
        return PhotoNotes(facts: facts, details: details)
    }
}

/// The notes as a list beside the photo.
struct DetailsCard: View {
    let item: CullItem
    /// Where it has only so much height. Elsewhere it is part of something that scrolls.
    var scrolls = false

    /// Of the last photo until the next one is read, so that the list does not blink.
    @ViewState private var notes: PhotoNotes?

    var body: some View {
        ZStack {
            if scrolls {
                ViewThatFits(in: .vertical) {
                    list
                    ScrollView { list }
                }
            } else {
                list
            }
        }
        .task(id: item.record.files) {
            let new = await PhotoNotes.read(item)
            if !Task.isCancelled { notes = new }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            group("Photo", [("Name", item.name), ("Files", files), ("Taken", item.record.facts?.taken.map { $0.formatted(PhotoRecord.time) }),
                            ("Dimensions", item.record.pictureSize.map { "\(Int($0.width)) × \(Int($0.height))" })])
            ForEach(notes?.groups ?? []) { group in self.group(group.name, group.lines.map { ($0.name, $0.value) }) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var files: String? { item.record.files.isEmpty ? nil : "\(item.record.kind), \(item.record.size.formatted(.byteCount(style: .file)))" }

    private func group(_ name: String, _ lines: [(String, String?)]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(Theme.text(12, .semibold)).accessibilityAddTraits(.isHeader)
            ForEach(lines.filter { $0.1 != nil }, id: \.0) { line in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(line.0).foregroundStyle(Theme.soft).frame(width: 116, alignment: .leading)
                    Text(line.1 ?? "").textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Theme.text(12))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension PhotoRecord {
    /// The camera's clock is read as UTC, so it is shown in UTC too.
    static let time: Date.FormatStyle = {
        var style = Date.FormatStyle(date: .abbreviated, time: .standard)
        style.timeZone = TimeZone(identifier: "UTC")!
        return style
    }()
}

// MARK: Menus

/// What helps to judge a photo, for the toolbar, the menu bar and the button on the photo.
struct PhotoAssistants: View {
    @ObservedObject var settings: ScreenSettings
    let desk: PhotoDesk

    var body: some View {
        Toggle(isOn: $settings.choices.cull.showsTones) { Label("Histogram and Color", systemImage: "chart.bar.fill") }
        Toggle(isOn: $settings.choices.cull.showsHighlights) { Label("Blown Highlights", systemImage: "square.lefthalf.filled") }
        Toggle(isOn: $settings.choices.cull.showsShadows) { Label("Blocked Shadows", systemImage: "square.righthalf.filled") }
        Toggle(isOn: $settings.choices.cull.showsFocusPoints) { Label("Focus Points", systemImage: "viewfinder.rectangular") }
        Toggle(isOn: $settings.choices.cull.showsDetails) { Label("Photo Info", systemImage: "info.circle") }
        Divider()
        Toggle(isOn: $settings.choices.cull.showsGuides) { Label("Overlays", systemImage: "grid") }
        Picker("Overlay Set", selection: set) {
            ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(Int?.some(index)) }
        }
        CropPicker(settings: settings).disabled(!settings.choices.cull.showsGuides)
        Divider()
        Button("Turn Left", systemImage: "rotate.left") { desk.turn(by: -90) }
        Button("Turn Right", systemImage: "rotate.right") { desk.turn(by: 90) }
    }

    /// Nothing is chosen while overlays are off, and choosing one shows it.
    private var set: Binding<Int?> {
        Binding(get: { settings.choices.cull.showsGuides ? settings.choices.overlayIndex : nil }, set: { new in
            guard let new else { return }
            settings.choices.overlayIndex = new
            settings.choices.cull.showsGuides = true
        })
    }
}

extension CullKeys {
    /// The keys of the live view's assistants, for the photo on show. They stay on from photo to photo.
    static func assist(_ event: NSEvent, _ desk: PhotoDesk, _ settings: ScreenSettings, _ place: MarkLook.Place) -> Bool {
        let hasShift = event.modifierFlags.contains(.shift)
        func toggle(_ choice: WritableKeyPath<CullChoices, Bool>, _ words: String? = nil) {
            guard !event.isARepeat else { return }
            settings.choices.cull[keyPath: choice].toggle()
            // On a photo without any there would be nothing to see.
            if let words, settings.choices.cull[keyPath: choice] { desk.say(words, canUndo: false) }
        }
        let limits = settings.choices.cull.limits
        switch MarkKeys.name(event) {
        case "H": toggle(\.showsTones)
        case "E": toggle(\.showsHighlights, "Highlights from \(Int(limits.highlights))% are red")
        case "J": toggle(\.showsShadows, "Shadows up to \(Int(limits.shadows))% are blue")
        case "I": toggle(\.showsDetails)
        case "Y": toggle(\.showsFocusPoints)
        // In the library G alone goes back to all photos, as in Lightroom.
        case "G" where hasShift || place == .shooting: toggle(\.showsGuides)
        default: return false
        }
        return true
    }
}

/// The two limits as sliders, for Settings.
struct ToneLimitRows: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        let limits = $settings.choices.cull.limits
        row("Highlights from", limits.highlights, ToneLimits.highlightRange)
        row("Shadows up to", limits.shadows, ToneLimits.shadowRange)
        LabeledContent("Usual limits") { Button("Reset") { settings.choices.cull.limits = ToneLimits() }.disabled(settings.choices.cull.limits == ToneLimits()) }
    }

    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        SliderRow(title: title, value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }), range: range,
                  text: "\(Int(value.wrappedValue))%")
    }
}

// MARK: Other apps

/// Which apps can open a kind of photo. The Mac is asked once in a while, and not each time a menu is drawn.
@MainActor
enum OpenWith {
    struct App: Identifiable {
        let url: URL
        let name: String
        let icon: NSImage
        var id: URL { url }
    }

    private static var known: [String: (apps: [URL], usual: URL?, since: Date)] = [:]
    /// By the endings of the photos' files. The menu bar asks again with every photo on show.
    private static var lists: [Set<Set<String>>: (usual: App?, others: [App], since: Date)] = [:]
    private static let lasts: TimeInterval = 300
    private static var faces: [URL: App] = [:]
    /// Opening hundreds of photos in another app is hardly ever meant.
    static let most = 50

    private static func apps(for ending: String) -> (apps: [URL], usual: URL?) {
        if let found = known[ending], -found.since.timeIntervalSinceNow < lasts { return (found.apps, found.usual) }
        guard let type = UTType(filenameExtension: ending) else { return ([], nil) }
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: type).filter { Bundle(url: $0)?.bundleIdentifier != Bundle.main.bundleIdentifier }
        let usual = NSWorkspace.shared.urlForApplication(toOpen: type).flatMap { apps.contains($0) ? $0 : nil }
        known[ending] = (apps, usual, Date())
        return (apps, usual)
    }

    private static func face(_ url: URL) -> App {
        if let known = faces[url] { return known }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 16, height: 16)
        let app = App(url: url, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), icon: icon)
        faces[url] = app
        return app
    }

    private static func ending(_ file: URL) -> String { file.pathExtension.lowercased() }

    /// The RAW of a pair, or else the JPEG for an app that cannot open the RAW.
    static func file(of record: PhotoRecord, for app: URL) -> URL? {
        let files = record.files.sorted { PhotoKinds.isRaw($0) && !PhotoKinds.isRaw($1) }
        return files.first { apps(for: ending($0)).apps.contains(app) }
    }

    /// The Mac's usual app first, and then all that can open every one of the photos.
    static func apps(for records: [PhotoRecord]) -> (usual: App?, others: [App]) {
        let kinds = Set(records.map { Set($0.files.map(ending)) })
        if let found = lists[kinds], -found.since.timeIntervalSinceNow < lasts { return (found.usual, found.others) }
        var shared: Set<URL>?
        for kind in kinds {
            let able = Set(kind.flatMap { apps(for: $0).apps })
            shared = shared?.intersection(able) ?? able
        }
        let all = shared ?? []
        let usual = records.first?.shown.flatMap { apps(for: ending($0)).usual }.flatMap { all.contains($0) ? $0 : nil }
        let others = all.filter { $0 != usual }.map(face).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // The same app in two places looks the same in a menu.
        var names: Set<String> = usual.map { [face($0).name] } ?? []
        let list = (usual: usual.map(face), others: others.filter { names.insert($0.name).inserted })
        lists[kinds] = (list.usual, list.others, Date())
        return list
    }

    static func open(_ records: [PhotoRecord], with app: URL) {
        let files = records.compactMap { file(of: $0, for: app) ?? $0.shown }
        guard !files.isEmpty else { return }
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func choose(for records: [PhotoRecord]) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.message = records.count == 1 ? "Choose an app to open “\(records[0].name)”." : "Choose an app to open \(records.count) photos."
        panel.prompt = "Open"
        if panel.runModal() == .OK, let app = panel.url { open(records, with: app) }
    }
}

/// "Open With", as in the Finder. The app gets the photo's own file and not a copy.
struct OpenWithMenu: View {
    let records: [PhotoRecord]

    var body: some View {
        let files = records.filter { !$0.files.isEmpty }
        Menu("Open With", systemImage: "arrow.up.forward.app") {
            if !files.isEmpty, files.count <= OpenWith.most {
                let apps = OpenWith.apps(for: files)
                if let usual = apps.usual {
                    button(usual, "\(usual.name) (default)", files)
                    Divider()
                }
                ForEach(apps.others) { button($0, $0.name, files) }
                Divider()
                Button("Other…") { OpenWith.choose(for: files) }
            }
        }
        .disabled(files.isEmpty || files.count > OpenWith.most)
    }

    private func button(_ app: OpenWith.App, _ title: String, _ files: [PhotoRecord]) -> some View {
        Button { OpenWith.open(files, with: app.url) } label: { Label { Text(title) } icon: { Image(nsImage: app.icon) } }
    }
}

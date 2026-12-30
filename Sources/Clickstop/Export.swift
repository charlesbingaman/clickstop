import AppKit
import ImageIO
import Library
import LiveTools
import Shoots
import SwiftUI
import UniformTypeIdentifiers
import Words

/// Where exported photos go.
enum ExportTarget: String, CaseIterable {
    case airDrop = "AirDrop", mail = "Mail", messages = "Messages", folder = "Folder", lightroom = "Lightroom Classic"

    var symbol: String {
        switch self {
        case .airDrop: "dot.radiowaves.left.and.right"
        case .mail: "envelope"
        case .messages: "message"
        case .folder: "folder"
        case .lightroom: "photo.stack"
        }
    }

    /// What the Mac sends them with. Nil for what Clickstop does by itself.
    var service: NSSharingService.Name? {
        switch self {
        case .airDrop: .sendViaAirDrop
        case .mail: .composeEmail
        case .messages: .composeMessage
        case .folder, .lightroom: nil
        }
    }
}

enum ExportKind: String, CaseIterable {
    case small = "Smaller JPEG", full = "Full-Size JPEG", original = "Original Files"
}

/// The photos that the export sheet is open for.
struct ExportRequest: Identifiable {
    let id = UUID()
    let photos: [CullItem]
}

/// A photo with what is written into its copy.
struct ExportedPhoto: Sendable {
    let record: PhotoRecord
    let turn: LiveTurn
    let notes: PhotoNotes
    var look = PhotoAdjustment()
}

/// Makes a JPEG for someone who does not use Clickstop: upright, in the colors that every screen understands, and with the copyright
/// in it. The photo itself is only read.
enum ExportPicture {
    /// - Parameter longEdge: in pixels. Nil for the full size. A photo is never made larger.
    static func jpeg(of file: URL, longEdge: Int?, turn: LiveTurn, look: PhotoAdjustment = PhotoAdjustment(), notes: PhotoNotes) throws -> Data {
        try autoreleasepool {
            // Of a crop, enough has to be left for the long edge.
            guard let found = look.isEmpty ? PhotoDecoder.picture(of: file, maxPixels: longEdge) : AdjustedPicture.image(of: file, with: look),
                  let photo = PhotoDecoder.turned(found, [.right: 6, .half: 3, .left: 8][turn] ?? 1) else { throw CocoaError(.fileReadCorruptFile) }
            let scale = min(1, longEdge.map { Double($0) / Double(max(photo.width, photo.height)) } ?? 1)
            let width = max(Int((Double(photo.width) * scale).rounded()), 1), height = max(Int((Double(photo.height) * scale).rounded()), 1)
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
            context.interpolationQuality = .high
            context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
            let output = NSMutableData()
            guard let image = context.makeImage(),
                  let target = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
            var all = notes.added(to: SketchPicture.notes(of: file))
            all[kCGImageDestinationLossyCompressionQuality] = 0.9
            CGImageDestinationAddImage(target, image, all as CFDictionary)
            guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
            return output as Data
        }
    }

    /// Whether two JPEGs made here are the same photo with the same words. The Mac writes the copyright, name and keywords in another
    /// order now and then, so their bytes cannot be compared, and the photo would be added again each time.
    nonisolated static func isSame(_ one: Data, _ other: Data) -> Bool {
        if one == other { return true }
        guard let pixels = pixels(of: one), pixels == Self.pixels(of: other), let words = words(of: one), let others = Self.words(of: other) else { return false }
        return words.isEqual(to: others)
    }

    /// The coded picture, which comes after all other parts of the file.
    nonisolated private static func pixels(of jpeg: Data) -> Data? {
        let bytes = [UInt8](jpeg)
        var at = 2
        while at + 3 < bytes.count, bytes[at] == 0xFF {
            if bytes[at + 1] == 0xDA { return Data(bytes[at...]) }
            at += 2 + Int(bytes[at + 2]) << 8 + Int(bytes[at + 3])
        }
        return nil
    }

    nonisolated private static func words(of jpeg: Data) -> NSDictionary? {
        CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) }
    }
}

private extension PhotoNotes {
    /// Where other programs and picture agencies look for them. What the camera wrote stays where nothing is known here.
    func added(to all: [CFString: Any]) -> [CFString: Any] {
        var all = all
        func add(_ part: CFString, _ values: [(CFString, Any?)]) {
            var words = all[part] as? [CFString: Any] ?? [:]
            for case (let name, let value?) in values { words[name] = value }
            if !words.isEmpty { all[part] = words }
        }
        func some(_ text: String) -> String? { text.isEmpty ? nil : text }
        add(kCGImagePropertyTIFFDictionary, [(kCGImagePropertyTIFFArtist, some(creator)), (kCGImagePropertyTIFFCopyright, some(copyright)),
                                             (kCGImagePropertyTIFFImageDescription, some(caption))])
        add(kCGImagePropertyIPTCDictionary, [(kCGImagePropertyIPTCByline, some(creator).map { [$0] }), (kCGImagePropertyIPTCCopyrightNotice, some(copyright)),
                                             (kCGImagePropertyIPTCCaptionAbstract, some(caption)), (kCGImagePropertyIPTCKeywords, keywordList.isEmpty ? nil : keywordList)])
        return all
    }
}

/// Hands files to AirDrop, Mail or Messages. They are copies in a folder of their own, which goes away a day later.
@MainActor
final class ShareDesk: NSObject, NSSharingServiceDelegate {
    var onProblem: ((String) -> Void)?
    /// It has to stay until the Mac is done with it.
    private var service: NSSharingService?
    private var target = ExportTarget.airDrop

    private static var home: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true) }

    /// An empty folder for the next export. Mail and AirDrop may still read from the last ones, so only old ones are removed.
    static func makeFolder() throws -> URL {
        let files = FileManager.default
        for old in (try? files.contentsOfDirectory(at: home, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, Date().timeIntervalSince(made) > 86_400 { try? files.removeItem(at: old) }
        }
        let new = home.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        return new
    }

    func share(_ files: [URL], with target: ExportTarget) {
        guard let name = target.service, !files.isEmpty else { return }
        guard let service = NSSharingService(named: name), service.canPerform(withItems: files) else {
            let reason = target == .airDrop ? loc("Turn on Wi-Fi and Bluetooth, and try again.") : loc("Set up an account in \(target.rawValue) first.")
            onProblem?(loc("\(target.rawValue) cannot take the photos now. \(reason)"))
            return
        }
        (self.service, self.target) = (service, target)
        service.delegate = self
        service.perform(withItems: files)
    }

    nonisolated func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        // Closing the window is an answer and not a fault.
        if (error as NSError).code == NSUserCancelledError { return }
        let reason = error.localizedDescription
        Task { @MainActor in onProblem?(loc("\(target.rawValue) did not send the photos. \(reason)")) }
    }
}

/// One way out of the app for photos. What was chosen last time is chosen already, so that the next export takes one key.
struct ExportSheet: View {
    let model: ShootingModel
    let request: ExportRequest
    @ObservedObject var shoots: ShootBook
    @ObservedObject var lightroom: LightroomLink

    @AppStorage("exportTarget", store: Storage.defaults) private var saved = ExportTarget.airDrop
    @AppStorage("exportKind", store: Storage.defaults) private var kind = ExportKind.small
    @AppStorage("exportEdge", store: Storage.defaults) private var longEdge = 2048
    @ViewState private var name = ""
    /// Stays while the sheet is open, so that the field does not vanish while someone types.
    @ViewState private var asksName: Bool
    @FocusState private var hasKeys: Bool
    @ViewState private var spot = Spot.target
    @Environment(\.dismiss) private var dismiss

    /// What the arrow keys change. Tab goes from one to the next. For the Mac all three are one place, because its own order
    /// of controls stops at each button and loses the size when that row goes and comes back.
    private enum Spot { case target, kind, edge }

    static let edges = [1500, 2048, 3000, 4096]

    init(model: ShootingModel, request: ExportRequest) {
        (self.model, self.request, shoots, lightroom) = (model, request, model.shoots, model.lightroom)
        _asksName = ViewState(initialValue: (model.shoots.credit?.creator ?? "").isEmpty)
    }

    private var target: ExportTarget { saved == .lightroom && !lightroom.isInstalled ? .airDrop : saved }
    private var line: String { model.exportNotes(for: request.photos[0]).copyright }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) { ForEach(ExportTarget.allCases, id: \.self, content: button) }
                    .accessibilityElement(children: .contain).accessibilityLabel("Export to")
                    .contentShape(Rectangle())
                    .focusable(interactions: .edit)
                    .focused($hasKeys)
                    .focusEffectDisabled()
                    .modifier(KeyRing(isOn: rings(.target)))
                    .onKeyPress(phases: [.down, .repeat], action: press)
            } header: {
                Text(request.photos.count == 1 ? loc("Export “\(request.photos[0].name)”") : loc("Export \(request.photos.count) Photos"))
            } footer: {
                if !lightroom.isInstalled { Text("Lightroom Classic can be set up in Settings > Lightroom.").formFooter() }
            }
            if target == .lightroom {
                Section { Text("The original files stay where they are, and appear in the open catalog with your marks.").foregroundStyle(.secondary) }
            } else {
                Section {
                    Picker("Format", selection: $kind) { ForEach(ExportKind.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                        .focusable(false)
                        .modifier(KeyRing(isOn: rings(.kind)))
                    if kind == .small {
                        Picker("Long edge", selection: $longEdge) { ForEach(Self.edges, id: \.self) { Text(loc("\($0.formatted()) pixels")).tag($0) } }
                            .focusable(false)
                            .modifier(KeyRing(isOn: rings(.edge)))
                    }
                    if kind != .original {
                        if asksName { HintField(title: loc("Photographer"), text: $name, hint: loc("Your name, for the copyright")) } else { LabeledContent("Copyright", value: line.isEmpty ? loc("None") : line) }
                    }
                } footer: {
                    Text(kind == .original ? loc("The files as the camera wrote them. Their copyright and marks are in files beside them only when you export to a folder.")
                        : loc("Upright, in sRGB, with the copyright and caption in each photo. Your originals stay as they are.")).formFooter()
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 500)
        .navigationTitle("Export")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(target == .folder ? loc("Choose Folder…") : loc("Export"), action: export).buttonStyle(.keyed(.borderedProminent))
            }
        }
        .onAppear { InputMonitor.tabsBack = false }
        .background { KeyRows(step: move) }
        .onChange(of: hasKeys) { _, isHere in
            // Shift-Tab comes from below, so it starts at the last one.
            if isHere { spot = InputMonitor.tabsBack ? spots.last ?? .target : .target }
        }
        .defaultFocus($hasKeys, true)
        .task {
            // The sheet takes the keyboard only once it is on screen, and would give it to the photographer's name.
            try? await Task.sleep(for: .milliseconds(50))
            hasKeys = true
        }
        .allowsQuitting()
    }

    /// Those that can be chosen now.
    private var targets: [ExportTarget] { ExportTarget.allCases.filter { $0 != .lightroom || lightroom.isInstalled } }

    /// Those that are on screen now.
    private var spots: [Spot] { target == .lightroom ? [.target] : kind == .small ? [.target, .kind, .edge] : [.target, .kind] }
    private func rings(_ each: Spot) -> Bool { hasKeys && spot == each }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        let arrows: [KeyEquivalent: Int] = [.leftArrow: -1, .upArrow: -1, .rightArrow: 1, .downArrow: 1]
        if let step = arrows[press.key] {
            switch spot {
            case .target: saved = Self.step(from: target, by: step, in: targets)
            case .kind: kind = Self.step(from: kind, by: step, in: ExportKind.allCases)
            case .edge: longEdge = Self.step(from: longEdge, by: step, in: Self.edges)
            }
            return .handled
        }
        // Shift-Tab arrives as a character of its own. Before the first and after the last, the Mac goes on.
        let isBack = press.characters == "\u{19}" || press.modifiers.contains(.shift)
        return (press.key == .tab || press.characters == "\u{19}") && move(isBack ? -1 : 1) ? .handled : .ignored
    }

    /// - Returns: false where there is no other row in this direction.
    private func move(_ step: Int) -> Bool {
        guard hasKeys, let index = spots.firstIndex(of: spot), spots.indices.contains(index + step) else { return false }
        spot = spots[index + step]
        return true
    }

    /// The one before or after it. It ends at the last one, as a menu does.
    nonisolated static func step<Value: Equatable>(from value: Value, by step: Int, in all: [Value]) -> Value {
        guard let index = all.firstIndex(of: value) else { return all.first ?? value }
        return all[min(max(index + step, 0), all.count - 1)]
    }

    private func button(_ each: ExportTarget) -> some View {
        let isChosen = target == each, isMissing = each == .lightroom && !lightroom.isInstalled
        return Button { (saved, hasKeys, spot) = (each, true, .target) } label: {
            VStack(spacing: 6) {
                Image(systemName: each.symbol).font(.system(size: 20)).foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(height: 26)
                Text(each == .lightroom ? loc("Lightroom") : loc(key: each.rawValue)).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(.quaternary.opacity(isChosen ? 0.7 : 0.35), in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), lineWidth: isChosen ? 2 : 1) }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        // With Keyboard Navigation on, Tab would stop at each of them. They are one stop, and the arrows go through them.
        .focusable(false)
        .disabled(isMissing).opacity(isMissing ? 0.45 : 1)
        .help(isMissing ? loc("Set up Lightroom Classic in Settings > Lightroom") : "")
        .accessibilityLabel(loc(key: each.rawValue))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func export() {
        if asksName, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            shoots.keepCredit(of: PhotoNotes(creator: name, copyright: shoots.credit?.copyright ?? ""))
        }
        // The panel for a folder can be canceled, and then this stays open.
        if model.export(request.photos, to: target, as: kind, longEdge: longEdge) { dismiss() }
    }
}

extension ShootingModel {
    /// Opens the sheet for these photos.
    func export(_ photos: [CullItem]) {
        finishEdits()
        let photos = photos.filter { !$0.record.files.isEmpty }
        if !photos.isEmpty { exported = ExportRequest(photos: photos) }
    }

    func finishEdits() {
        desk.finishEdits()
        library.desk.finishEdits()
    }

    /// What is written into a copy of the photo: the photographer and copyright, and the caption and keywords of its shoot or its own.
    func exportNotes(for photo: CullItem) -> PhotoNotes {
        let filed = library.shoot(for: photo.id)
        var target = shoots.recent.first { photo.id.path.hasPrefix($0.folder.path + "/") } ?? filed
        // The shoot may have gone on to another set since.
        target.set = filed.set
        var notes = (shoots.credited(target).notes ?? PhotoNotes()).filled(for: target)
        // What the Mac wrote may be wrong, so only what someone wrote or corrected goes out of the house.
        if let words = library.describer[photo.id], words.isEdited {
            if !words.caption.isEmpty { notes.caption = words.caption }
            notes.keywords = PhotoNotes(keywords: ([notes.keywords] + words.keywords).joined(separator: ",")).keywordList.joined(separator: ",")
        }
        return notes
    }

    /// - Returns: false if no folder was chosen for them.
    func export(_ photos: [CullItem], to target: ExportTarget, as kind: ExportKind, longEdge: Int) -> Bool {
        let copier = library.copier
        guard copier.progress == nil else {
            report(loc("The last photos are still being copied. Export these when they are done."))
            return true
        }
        if target == .lightroom {
            library.sendToLightroom(photos.map(\.record))
            library.copier.say(photos.count == 1 ? loc("1 photo sent to Lightroom") : loc("\(photos.count) photos sent to Lightroom"))
            return true
        }
        let sharing = library.sharing
        sharing.onProblem = { [weak self] in self?.report($0) }
        if target == .folder {
            if kind == .original { return library.copy(photos) }
            let last = Storage.defaults.string(forKey: "exportFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
            guard let folder = ImportModel.pickFolder(from: last, message: loc("Choose a folder for the exported photos. Nothing in it is replaced.")) else { return false }
            Storage.defaults.set(folder.path, forKey: "exportFolder")
            copier.export(exported(photos), longEdge: kind == .small ? longEdge : nil, to: folder)
        } else if kind == .original {
            sharing.share(photos.flatMap(\.record.files), with: target)
        } else {
            do {
                copier.export(exported(photos), longEdge: kind == .small ? longEdge : nil, to: try ShareDesk.makeFolder()) { sharing.share($0, with: target) }
            } catch {
                report(loc("The photos could not be prepared. \(error.localizedDescription)"))
            }
        }
        return true
    }

    private func exported(_ photos: [CullItem]) -> [ExportedPhoto] {
        photos.map { ExportedPhoto(record: $0.record, turn: marks.turn(of: $0.id), notes: exportNotes(for: $0), look: marks.adjustment(of: $0.id)) }
    }
}

/// The Mac's ring around the row that the arrow keys change. The Mac draws its own only around a whole control.
private struct KeyRing: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if isOn { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3).padding(-5).allowsHitTesting(false) }
        }
    }
}

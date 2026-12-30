import AppKit
import Assist
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Shoots
import SwiftUI
import UniformTypeIdentifiers
import Vision
import Words

/// What goes behind the product or person in a rough preview for the client.
struct Backdrop: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case clean = "Clean Up", blur = "Blur", plain = "Color", picture = "Picture" }

    var kind = Kind.clean
    /// How smooth the own backdrop becomes, from 0 to 1.
    var smoothness = 0.4
    /// How strong the shadow below is, from 0 to 1. Only for another backdrop, as one's own has its shadow already.
    var shadow = 0.4
    var red = 1.0, green = 1.0, blue = 1.0

    var color: Color {
        get { Color(.sRGB, red: red, green: green, blue: blue) }
        set {
            guard let plain = NSColor(newValue).usingColorSpace(.sRGB) else { return }
            (red, green, blue) = (plain.redComponent, plain.greenComponent, plain.blueComponent)
        }
    }
}

/// Puts another background behind a copy of a photo. The photo itself is only read.
enum PreviewStudio {
    struct Cut: @unchecked Sendable {
        let photo: CIImage
        /// White where the subject is.
        let mask: CIImage
        let colors: CGColorSpace
        /// How high up the subject starts and ends, from the lower edge. Nil if it goes on below the picture, like most portraits.
        let stand: ClosedRange<Double>?
        /// Whether Vision itself doubts what belongs to the subject.
        let isUnsure: Bool
    }

    static let context = CIContext(options: [.cacheIntermediates: false])

    /// Nil if nothing stands out from the background.
    static func cut(_ picture: Picture) -> Cut? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cvPixelBuffer: picture.buffer)
        try? handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty, let rough = try? found.generateMask(forInstances: found.allInstances) else { return nil }
        let photo = CIImage(cvPixelBuffer: picture.buffer), (mask, stand) = fittedMask(rough, for: photo)
        return Cut(photo: photo, mask: mask, colors: photo.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, stand: stand, isUnsure: found.confidence < 0.5)
    }

    /// The mask that Vision finds is small, so it is fitted to the edges in the photo.
    private static func fittedMask(_ rough: CVPixelBuffer, for photo: CIImage) -> (CIImage, stand: ClosedRange<Double>?) {
        let size = photo.extent, scale = min(1, 2400 / max(size.width, size.height))
        let (width, height) = (Int((size.width * scale).rounded()), Int((size.height * scale).rounded()))
        // Plain numbers, which are not to be converted like colors.
        let small = CIImage(cvPixelBuffer: rough, options: [.colorSpace: NSNull()])
        func values(_ image: CIImage) -> [Float] {
            var values = [Float](repeating: 0, count: width * height)
            let fitted = image.clampedToExtent().transformed(by: CGAffineTransform(scaleX: Double(width) / image.extent.width, y: Double(height) / image.extent.height))
            values.withUnsafeMutableBytes {
                context.render(fitted, toBitmap: $0.baseAddress!, rowBytes: width * 4, bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .Rf, colorSpace: nil)
            }
            return values
        }
        let eye = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        let tones = photo.applyingFilter("CILinearToSRGBToneCurve").applyingFilter("CIColorMatrix", parameters: ["inputRVector": eye, "inputGVector": eye, "inputBVector": eye])
        let reach = min(max(Int((Double(width) / small.extent.width * 2).rounded(.up)), 4), 24)
        let fitted = EdgeFit.fit(values(small), to: values(tones), width: width, height: height, reach: reach)
        let mask = CIImage(bitmapData: fitted.withUnsafeBytes { Data($0) }, bytesPerRow: width * 4, size: CGSize(width: width, height: height), format: .Lf, colorSpace: nil)
        // Rows with more than a stray hair of the subject, from the top.
        let rows = (0..<height).filter { row in fitted[(row * width)..<((row + 1) * width)].count { $0 > 0.5 } * 200 > width }
        let foot = rows.last.map { height - 1 - $0 } ?? 0, head = rows.first.map { height - $0 } ?? 0
        let up = size.height / Double(height)
        return (mask.clampedToExtent().transformed(by: CGAffineTransform(scaleX: size.width / Double(width), y: up)).cropped(to: size),
                foot * 100 > height ? Double(foot) * up...Double(max(head, foot)) * up : nil)
    }

    static func compose(_ cut: Cut, _ backdrop: Backdrop, picture: CIImage?) -> CIImage {
        let size = cut.photo.extent, long = max(size.width, size.height)
        let behind: CIImage
        switch backdrop.kind {
        case .clean:
            behind = grounded(own(cut, blur: long * (0.004 + 0.05 * backdrop.smoothness)), cut, reach: long * (0.045 - 0.03 * backdrop.smoothness))
        case .blur: behind = grounded(own(cut, blur: long * (0.01 + 0.06 * backdrop.smoothness)), cut, reach: long * 0.04)
        case .plain: behind = shaded(CIImage(color: CIColor(red: backdrop.red, green: backdrop.green, blue: backdrop.blue)).cropped(to: size), cut, backdrop.shadow)
        case .picture:
            guard let picture, picture.extent.width > 0, picture.extent.height > 0 else { return cut.photo }
            // Fills the frame, and what does not fit is cut off evenly.
            let scale = max(size.width / picture.extent.width, size.height / picture.extent.height)
            let large = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let placed = large.transformed(by: CGAffineTransform(translationX: size.midX - large.extent.midX, y: size.midY - large.extent.midY)).cropped(to: size)
            behind = shaded(placed, cut, backdrop.shadow)
        }
        let blend = CIFilter.blendWithMask()
        (blend.inputImage, blend.backgroundImage, blend.maskImage) = ([.clean, .blur].contains(backdrop.kind) ? cut.photo : clearEdge(cut), behind, cut.mask)
        return (blend.outputImage ?? cut.photo).cropped(to: size)
    }

    /// Where the subject stands, the photo stays as it is, with the shadow below. Without it, the subject floats.
    private static func grounded(_ behind: CIImage, _ cut: Cut, reach: Double) -> CIImage {
        guard let stand = cut.stand else { return behind }
        let size = cut.photo.extent, high = stand.upperBound - stand.lowerBound
        let around = cut.mask.clampedToExtent().applyingGaussianBlur(sigma: reach)
        let below = around.transformed(by: CGAffineTransform(translationX: 0, y: -reach * 0.6))
        let near = around.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: below])
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 2]).applyingFilter("CIColorClamp")
        // Only around the foot. Higher up it would leave a sharp ring of the old background.
        let fade = CIFilter.smoothLinearGradient()
        (fade.point0, fade.point1) = (CGPoint(x: 0, y: stand.lowerBound + high * 0.12), CGPoint(x: 0, y: stand.lowerBound + high * 0.4))
        (fade.color0, fade.color1) = (.white, .black)
        guard let foot = fade.outputImage else { return behind }
        let blend = CIFilter.blendWithMask()
        (blend.inputImage, blend.backgroundImage) = (cut.photo, behind)
        blend.maskImage = near.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: foot]).cropped(to: size)
        return blend.outputImage ?? behind
    }

    /// The outermost pixels still carry some of the old background, which shows as a thin line in front of another color.
    /// They get the color from a little further inside.
    private static func clearEdge(_ cut: Cut) -> CIImage {
        let size = cut.photo.extent, step = max(size.width, size.height) / 2400
        let inner = cut.mask.clampedToExtent().applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: max(step * 2.8, 1)]).cropped(to: size)
        let clear = CIImage(color: .clear).cropped(to: size)
        let inside = CIFilter.blendWithMask(), whole = CIFilter.blendWithMask()
        (inside.inputImage, inside.backgroundImage, inside.maskImage) = (cut.photo, clear, inner)
        let spread = (inside.outputImage ?? cut.photo).clampedToExtent().applyingGaussianBlur(sigma: max(step * 3, 1)).cropped(to: size).unpremultiplyingAlpha().settingAlphaOne(in: size)
        (whole.inputImage, whole.backgroundImage, whole.maskImage) = (cut.photo, spread, inner)
        return whole.outputImage ?? cut.photo
    }

    /// The photo's own background without the subject and without small marks. The subject leaves a hole that is filled from around it.
    private static func own(_ cut: Cut, blur: Double) -> CIImage {
        let size = cut.photo.extent
        let wide = cut.mask.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: min(blur * 0.4, 40)]).cropped(to: size)
        let clear = CIImage(color: .clear).cropped(to: size)
        func filled(_ sigma: Double) -> CIImage {
            let blend = CIFilter.blendWithMask()
            (blend.inputImage, blend.backgroundImage, blend.maskImage) = (clear, cut.photo, wide)
            // Colors are weighted by how much background there is, so dividing by that fills the hole.
            return (blend.outputImage ?? cut.photo).clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: size)
                .unpremultiplyingAlpha().settingAlphaOne(in: size)
        }
        return filled(blur)
    }

    /// Below the subject and a little soft, as from a light above.
    private static func shaded(_ behind: CIImage, _ cut: Cut, _ strength: Double) -> CIImage {
        guard strength > 0 else { return behind }
        let size = cut.photo.extent, long = max(size.width, size.height)
        let soft = cut.mask.clampedToExtent().applyingGaussianBlur(sigma: long * 0.012).transformed(by: CGAffineTransform(translationX: 0, y: -long * 0.008)).cropped(to: size)
        let dark = behind.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0]).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -2.2 * strength])
        let blend = CIFilter.blendWithMask()
        (blend.inputImage, blend.backgroundImage, blend.maskImage) = (dark, behind, soft)
        return blend.outputImage ?? behind
    }

    static func render(_ image: CIImage, _ colors: CGColorSpace) -> CGImage? { context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: colors) }

    /// Writes a new file and never replaces one.
    static func save(_ image: CGImage, as name: String, in folder: URL) throws -> URL {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 1... {
            let file = folder.appendingPathComponent(name + ShootFiles.previewEnding + (number == 1 ? "" : " \(number)") + ".jpg")
            if FileManager.default.fileExists(atPath: file.path) { continue }
            do {
                try (data as Data).writeNew(to: file)
                return file
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteUnknown)
    }
}

/// One photo and the background it gets.
@MainActor
final class PreviewMaker: ObservableObject {
    @Published var backdrop: Backdrop {
        didSet {
            guard backdrop != oldValue else { return }
            if let data = try? JSONEncoder().encode(backdrop) { Storage.defaults.set(data, forKey: "clientPreview") }
            draw()
        }
    }
    @Published var picture: URL? { didSet { draw() } }
    @Published private(set) var original: CGImage?
    @Published private(set) var shown: CGImage?
    @Published private(set) var isBusy = true
    @Published private(set) var problem: String?
    @Published private(set) var saved: URL?
    @Published private(set) var isUnsure = false

    let item: CullItem
    private let loader: PhotoLoader
    /// Where the copies go.
    private let folder: URL
    private var cut: PreviewStudio.Cut?
    private var drawing: Task<Void, Never>?

    init(_ item: CullItem, loader: PhotoLoader, folder: URL) {
        (self.item, self.loader, self.folder) = (item, loader, folder)
        backdrop = Storage.defaults.data(forKey: "clientPreview").flatMap { try? JSONDecoder().decode(Backdrop.self, from: $0) } ?? Backdrop()
        // The picture from last time may be gone, and belongs to another photo.
        if backdrop.kind == .picture { backdrop.kind = .clean }
    }

    var canSave: Bool { cut != nil && !isBusy && (backdrop.kind != .picture || picture != nil) }

    func open() async {
        guard let photo = await loader.load(item, .screen) else { return fail(loc("The photo could not be opened.")) }
        let (cut, original) = await Task.detached(priority: .userInitiated) {
            (PreviewStudio.cut(photo), PreviewStudio.render(CIImage(cvPixelBuffer: photo.buffer), CGColorSpace(name: CGColorSpace.sRGB)!))
        }.value
        self.original = original
        guard let cut else { return fail(loc("Nothing stands out from the background here, so there is nothing to put another one behind.")) }
        self.cut = cut
        isUnsure = cut.isUnsure
        draw()
    }

    private func fail(_ words: String) { (problem, isBusy) = (words, false) }

    private func draw() {
        saved = nil
        guard let cut else { return }
        drawing?.cancel()
        drawing = Task {
            isBusy = true
            let (backdrop, picture) = (backdrop, picture)
            let new = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                PreviewStudio.render(PreviewStudio.compose(cut, backdrop, picture: Self.open(picture)), cut.colors)
            }.value
            guard !Task.isCancelled else { return }
            (shown, isBusy) = (new, false)
        }
    }

    private nonisolated static func open(_ picture: URL?) -> CIImage? {
        picture.flatMap { PhotoDecoder.picture(of: $0, maxPixels: 6000) }.map { CIImage(cgImage: $0) }
    }

    /// Makes it again at every pixel.
    func save() async {
        isBusy = true
        defer { isBusy = false }
        let (backdrop, picture, folder, name) = (backdrop, picture, folder, item.name)
        guard let photo = await loader.load(item, .full) else { return fail(loc("The photo could not be opened.")) }
        do {
            saved = try await Task.detached(priority: .userInitiated) {
                guard let cut = PreviewStudio.cut(photo), let image = PreviewStudio.render(PreviewStudio.compose(cut, backdrop, picture: Self.open(picture)), cut.colors) else { throw CocoaError(.fileWriteUnknown) }
                return try PreviewStudio.save(image, as: name, in: folder)
            }.value
            problem = nil
        } catch {
            problem = loc("The copy was not saved. \(error.localizedDescription)")
        }
    }

    func choosePicture() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = loc("Use")
        panel.message = loc("Choose a picture to put behind the subject.")
        if panel.runModal() == .OK { picture = panel.url }
    }
}

struct ClientPreviewSheet: View {
    @StateObject private var maker: PreviewMaker
    @Environment(\.dismiss) private var dismiss
    @ViewState private var showsOriginal = false

    init(item: CullItem, loader: PhotoLoader, folder: URL) { _maker = StateObject(wrappedValue: PreviewMaker(item, loader: loader, folder: folder)) }

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Theme.photoGround
                if let image = (showsOriginal ? nil : maker.shown) ?? maker.original {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                }
                if maker.isBusy { ProgressView() }
            }
            .frame(minWidth: 420, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel(loc("Preview of \(maker.item.name)"))
            Divider()
            choices.frame(width: 320)
        }
        .frame(minWidth: 860, idealWidth: 1080, minHeight: 540, idealHeight: 680)
        .navigationTitle("Client Preview")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(maker.saved == nil ? loc("Cancel") : loc("Done")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save Copy") { Task { await maker.save() } }.buttonStyle(.keyed(.borderedProminent)).disabled(!maker.canSave || maker.saved != nil)
            }
        }
        .task { await maker.open() }
    }

    private var choices: some View {
        Form {
            Section {
                Picker("Background", selection: $maker.backdrop.kind) { ForEach(Backdrop.Kind.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                switch maker.backdrop.kind {
                case .clean, .blur:
                    Slider(value: $maker.backdrop.smoothness, in: 0...1) { Text(maker.backdrop.kind == .clean ? loc("Smoothness") : loc("Blur")) }
                case .plain:
                    ColorPicker("Color", selection: $maker.backdrop.color, supportsOpacity: false).colorByKeys()
                    Slider(value: $maker.backdrop.shadow, in: 0...1) { Text("Shadow") }
                case .picture:
                    LabeledContent(maker.picture?.lastPathComponent ?? loc("No picture yet")) { Button("Choose…", action: maker.choosePicture) }
                    Slider(value: $maker.backdrop.shadow, in: 0...1) { Text("Shadow") }
                }
                Toggle("Show original", isOn: $showsOriginal)
            } footer: {
                Text("A rough copy to agree on a direction, not a retouch. The photo itself stays as it is.").formFooter()
            }
            if maker.isUnsure {
                Section { Label("Parts of the subject may be missing here, because it is hard to tell from the background. Look at its edge before you send this.", systemImage: "exclamationmark.triangle") }
            }
            if let problem = maker.problem { Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert) } }
            if let saved = maker.saved {
                Section("Saved") {
                    Text(saved.lastPathComponent).textSelection(.enabled)
                    HStack {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                        ShareLink("Share…", item: saved)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

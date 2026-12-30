import AppKit
import ImageIO
import Shoots
import Shortcuts
import SwiftUI
import UniformTypeIdentifiers
import Words

/// What the pointer draws with.
struct Pen: Equatable {
    var tool: Sketch.Tool
    var color: PhotoMarks.Color

    static let tool = "penTool", color = "penColor", shows = "showsDrawings"

    /// Hidden drawings stay with their photos.
    @MainActor static func toggleShown(_ desk: PhotoDesk) {
        let isShown = !(Storage.defaults.object(forKey: shows) as? Bool ?? true)
        Storage.defaults.set(isShown, forKey: shows)
        desk.say(isShown ? loc("Drawings shown") : loc("Drawings hidden"), canUndo: false)
    }
}

extension Sketch.Tool {
    var symbol: String {
        switch self {
        case .pen: return "scribble"
        case .arrow: return "arrow.up.right"
        case .circle: return "circle"
        }
    }
}

extension Sketch.Line {
    /// The dark edge keeps a line visible on a photo of its own color.
    static let edge: (color: CGColor, width: CGFloat) = (CGColor(gray: 0, alpha: 0.35), 1.6)

    func thickness(in size: CGSize) -> CGFloat { width * max(size.width, size.height) }

    /// Counted from the top.
    func path(in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        for step in steps(width: size.width, height: size.height) {
            switch step {
            case .move(let x, let y): path.move(to: CGPoint(x: x, y: y))
            case .line(let x, let y): path.addLine(to: CGPoint(x: x, y: y))
            case .curve(let x, let y, let bendX, let bendY): path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: bendX, y: bendY))
            case .oval(let x, let y, let width, let height): path.addEllipse(in: CGRect(x: x, y: y, width: width, height: height))
            }
        }
        return path
    }

    func layers(in size: CGSize) -> [CALayer] {
        let path = path(in: size), thickness = thickness(in: size)
        return [(Self.edge.color, thickness * Self.edge.width), (color.ink, thickness)].map { color, width in
            let layer = CAShapeLayer()
            (layer.path, layer.strokeColor, layer.lineWidth) = (path, color, width)
            (layer.fillColor, layer.lineCap, layer.lineJoin) = (nil, .round, .round)
            return layer
        }
    }
}

/// A copy of a photo with the drawing on it, for someone who does not use Clickstop.
enum SketchPicture {
    static func jpeg(of file: URL, with sketch: Sketch) throws -> Data {
        try autoreleasepool {
            guard let photo = PhotoDecoder.picture(of: file, maxPixels: nil) else { throw CocoaError(.fileReadCorruptFile) }
            let size = CGSize(width: photo.width, height: photo.height)
            let colors = photo.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
            guard let context = CGContext(data: nil, width: photo.width, height: photo.height, bitsPerComponent: 8, bytesPerRow: 0, space: colors,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
            context.draw(photo, in: CGRect(origin: .zero, size: size))
            // This canvas counts from the bottom.
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            for line in sketch.lines {
                let path = line.path(in: size), thickness = line.thickness(in: size)
                for (color, width) in [(Sketch.Line.edge.color, thickness * Sketch.Line.edge.width), (line.color.ink, thickness)] {
                    context.addPath(path)
                    context.setStrokeColor(color)
                    context.setLineWidth(width)
                    context.strokePath()
                }
            }
            guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
            return try write(image, notesOf: file, quality: 0.9)
        }
    }

    static func write(_ image: CGImage, notesOf file: URL, quality: Double) throws -> Data {
        let output = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        var notes = notes(of: file)
        notes[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(target, image, notes as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
        return output as Data
    }

    /// The date, the camera and the copyright, so that the copy sorts beside its photo. Where it was taken stays out.
    static func notes(of file: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [:] }
        var notes = all.filter { [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary].contains($0.key) }
        // The picture is upright already, and a RAW counts more pixels than the picture in it.
        func leaveOut(_ names: [CFString], of part: CFString) {
            notes[part] = (notes[part] as? [CFString: Any])?.filter { !names.contains($0.key) }
        }
        leaveOut([kCGImagePropertyTIFFOrientation], of: kCGImagePropertyTIFFDictionary)
        leaveOut([kCGImagePropertyExifPixelXDimension, kCGImagePropertyExifPixelYDimension], of: kCGImagePropertyExifDictionary)
        notes[kCGImagePropertyOrientation] = 1
        return notes
    }
}

/// The pens, in place of the marking bar while drawing.
struct DrawBar: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook

    @AppStorage(Pen.tool, store: Storage.defaults) private var tool = Sketch.Tool.pen
    @AppStorage(Pen.color, store: Storage.defaults) private var color = PhotoMarks.Color.red

    var body: some View {
        if let current = desk.current {
            HStack(spacing: 2) {
                ForEach(Sketch.Tool.allCases, id: \.self) { each in
                    BarButton(name: loc(key: each.rawValue), symbol: each.symbol, isOn: tool == each) { tool = each }
                }
                BarDivider()
                ForEach(PhotoMarks.Color.allCases, id: \.self) { each in
                    Button { color = each } label: {
                        Circle().fill(each.shade).frame(width: 18, height: 18)
                            .overlay { if color == each { Circle().strokeBorder(.primary, lineWidth: 2).padding(-4) } }
                            .frame(width: 34, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.keyed(.plain))
                    .help(loc(key: each.rawValue.capitalized))
                    .accessibilityLabel(loc(key: each.rawValue.capitalized))
                    .accessibilityAddTraits(color == each ? .isSelected : [])
                }
                BarDivider()
                BarButton(name: loc("Undo"), symbol: "arrow.uturn.backward") { marks.undo?.undo() }.dimmed(marks.undo?.canUndo != true)
                BarButton(name: loc("Remove the whole drawing"), symbol: "trash") { marks.draw(Sketch(), on: current.id, name: loc("Remove Drawing")) }
                    .dimmed(marks.sketch(on: current.id).isEmpty)
                BarDivider()
                Button(action: desk.toggleDrawing) { Text("Done").font(Theme.text(13, .semibold)).padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.keyed(.plain))
                    .tip(loc("Stop drawing"), .draw)
            }
            .padding(.horizontal, 10)
            .frame(height: 56)
            .floatingGlass(in: Capsule(), isInteractive: true)
        }
    }
}

/// One control in a bar over the photo, large enough for a finger.
struct BarButton: View {
    let name: String
    let symbol: String
    /// The command whose key does the same.
    var command: KeyCommand?
    /// The same command can have another key elsewhere.
    var place: KeyPlace?
    var width: CGFloat = 44
    var isOn = false
    /// Whether it opens the window that sells Premium.
    var isLocked = false
    let action: () -> Void
    @Environment(\.keys) private var keys

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).premiumStar(isLocked)
                .foregroundStyle(isOn ? AnyShapeStyle(Theme.ground) : AnyShapeStyle(.primary))
                .frame(width: width, height: 44)
                .background { if isOn { Circle().fill(Theme.ink.opacity(0.85)).frame(width: 36, height: 36) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .help(isLocked ? "\(name). \(Premium.needed)" : command.map { keys.tip(name, $0, in: place) } ?? name)
        .accessibilityLabel(isLocked ? loc("\(name), Premium") : name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct BarDivider: View {
    var body: some View { Divider().frame(height: 24).padding(.horizontal, 6) }
}

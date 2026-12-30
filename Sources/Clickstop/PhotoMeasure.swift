import CoreGraphics
import CoreVideo
import LiveTools
import SwiftUI
import Words

/// A color in the photo, in the ways photographers and retouchers give it.
struct ColorReading: Equatable {
    /// From 0 to 255, in the photo's own colors.
    let patch: Patch
    let space: CGColorSpace
    /// Lightness from 0 to 100, green to red, and blue to yellow, under the same light as in Lightroom and Photoshop.
    let lab: [Double]

    init(_ patch: Patch, _ space: CGColorSpace) {
        (self.patch, self.space) = (patch, space)
        let labSpace = CGColorSpace(name: CGColorSpace.genericLab)
        let parts = labSpace.flatMap { Self.color(patch, space).converted(to: $0, intent: .relativeColorimetric, options: nil)?.components }
        lab = parts.map { $0.prefix(3).map(Double.init) } ?? []
    }

    var color: CGColor { Self.color(patch, space) }

    private static func color(_ patch: Patch, _ space: CGColorSpace) -> CGColor {
        CGColor(colorSpace: space, components: [patch.red / 255, patch.green / 255, patch.blue / 255, 1]) ?? CGColor(gray: 0, alpha: 1)
    }

    /// "sRGB" and not only "RGB", because the same color has other numbers in Adobe RGB.
    var spaceName: String {
        switch space.name {
        case CGColorSpace.sRGB: return "sRGB"
        case CGColorSpace.adobeRGB1998: return loc("Adobe RGB")
        case CGColorSpace.displayP3: return loc("Display P3")
        default: return loc("RGB")
        }
    }
}

extension Picture {
    /// What the numbers of its pixels mean.
    var colors: CGColorSpace? {
        guard let value = CVBufferCopyAttachment(buffer, kCVImageBufferCGColorSpaceKey, nil), CFGetTypeID(value) == CGColorSpace.typeID else { return nil }
        return (value as! CGColorSpace)
    }

    /// Lends the pixels as they are in memory. Nil for a form that no photo is opened in.
    private func pixels<Result>(_ use: (PhotoPixels) -> Result) -> Result? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        func bytes(_ start: UnsafeMutableRawPointer?) -> UnsafePointer<UInt8>? { start.map { UnsafePointer($0.assumingMemoryBound(to: UInt8.self)) } }
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            guard let luma = bytes(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)), let color = bytes(CVPixelBufferGetBaseAddressOfPlane(buffer, 1)) else { return nil }
            return use(PhotoPixels(luma: luma, lumaRow: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0),
                                   color: color, colorRow: CVPixelBufferGetBytesPerRowOfPlane(buffer, 1), width: width, height: height))
        case kCVPixelFormatType_32BGRA:
            return bytes(CVPixelBufferGetBaseAddress(buffer)).map { use(PhotoPixels(bgra: $0, row: CVPixelBufferGetBytesPerRow(buffer), width: width, height: height)) }
        default:
            return nil
        }
    }

    func read(_ wish: ScopeWish) -> ScopeReading? { pixels { ScopeReading(of: $0, wish) } }

    /// - Parameter spot: in parts of the photo from its top left.
    func color(at spot: CGPoint) -> ColorReading? {
        guard width > 0, height > 0, let space = colors ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return pixels { ColorReading($0.patch(at: (spot.x, spot.y)), space) }
    }

    /// Red where highlights are blown, blue where shadows are blocked and yellow in a marked zone, and clear elsewhere, to lay over the photo.
    func paint(_ wish: PhotoMeter.Paint) -> Picture? {
        pixels { pixels -> Picture? in
            let size = TonePaint.size(for: pixels)
            guard let target = Self.buffer(size.width, size.height, kCVPixelFormatType_32BGRA, CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }
            CVPixelBufferLockBaseAddress(target, [])
            defer { CVPixelBufferUnlockBaseAddress(target, []) }
            guard let start = CVPixelBufferGetBaseAddress(target) else { return nil }
            TonePaint.paint(pixels, wish.limits, highlights: wish.highlights, shadows: wish.shadows, zone: wish.zone,
                            into: start.assumingMemoryBound(to: UInt32.self), row: CVPixelBufferGetBytesPerRow(target) / 4)
            return Picture(target)
        } ?? nil
    }
}

/// Measures the photo on show, after it is on screen and only what someone has asked for. Going from photo to photo never waits for it.
@MainActor
final class PhotoMeter: ObservableObject {
    struct Paint: Equatable {
        var limits = ToneLimits()
        var highlights = true
        var shadows = true
        /// Levels of brightness to mark.
        var zone: ClosedRange<Int>?
    }

    struct Wish: Equatable {
        var photo: URL?
        var picture: Picture?
        var scope: ScopeWish?
        var paint: Paint?
    }

    /// Of the last photo until the next one is measured, so that the histogram does not blink.
    let feed = ScopeFeed()
    var tones: PhotoTones? { feed.reading?.tones }
    /// With the photo it belongs to, because it must never lie on another one.
    @Published private(set) var paint: (photo: URL, picture: Picture)?

    private var photo: URL?
    private var changed = ContinuousClock.now - .seconds(1)
    private var isHurried = false

    func follow(_ wish: Wish) async {
        if wish.photo != photo {
            isHurried = ContinuousClock.now - changed < .milliseconds(300)
            (photo, changed) = (wish.photo, .now)
        }
        if wish.photo == nil || wish.scope == nil, feed.reading != nil { feed.reading = nil }
        if paint != nil, wish.paint == nil || paint?.photo != wish.photo { paint = nil }
        guard let picture = wish.picture, let photo = wish.photo, wish.scope != nil || wish.paint != nil else { return }
        // While an arrow key is held down, all cores are for opening the next photos. The one it stops at is measured.
        if isHurried { try? await Task.sleep(until: changed + .milliseconds(100), clock: .continuous) }
        guard !Task.isCancelled else { return }
        let found = await Self.bench.measure(picture, wish)
        guard !Task.isCancelled else { return }
        if wish.scope != nil { feed.reading = found.reading }
        if wish.paint != nil { paint = found.paint.map { (photo, $0) } }
    }

    private static let bench = Bench()

    /// One photo at a time, on all cores. While an arrow key is held down, the photos that have gone by are left out.
    private actor Bench {
        func measure(_ picture: Picture, _ wish: Wish) -> (reading: ScopeReading?, paint: Picture?) {
            guard !Task.isCancelled else { return (nil, nil) }
            let reading = wish.scope.flatMap(picture.read)
            guard !Task.isCancelled else { return (nil, nil) }
            return (reading, wish.paint.flatMap(picture.paint))
        }
    }
}

/// The color under the pointer. Only the readout watches it, because it changes with every move.
@MainActor
final class PointedColor: ObservableObject {
    @Published private(set) var reading: ColorReading?
    /// Side by side, only the photo under the pointer may say that the pointer has left.
    private weak var source: AnyObject?

    func show(_ new: ColorReading?, from view: AnyObject) {
        if new == nil, source !== view { return }
        source = view
        // The photo can change in the middle of drawing the window, when nothing else may.
        DispatchQueue.main.async { [self] in if reading != new { reading = new } }
    }
}

/// The lines and the crop of an overlay set, on a photo that has been taken.
struct PhotoGuides: Equatable {
    var overlays: [Overlay]
    var crop: CropMask

    /// Counted from the top.
    func layers(in size: CGSize) -> [CALayer] {
        var layers: [CALayer] = []
        if let ratio = crop.ratio {
            let inside = ratio.frame(in: size), path = CGMutablePath(), outside = CAShapeLayer()
            path.addRect(CGRect(origin: .zero, size: size))
            path.addRect(inside)
            (outside.path, outside.fillRule, outside.fillColor) = (path, .evenOdd, CGColor(gray: 0, alpha: crop.darkness))
            layers.append(outside)
            if crop.hasBorder { layers.append(line(CGPath(rect: inside, transform: nil), CGColor(gray: 1, alpha: 1), 1.5)) }
        }
        for overlay in overlays where overlay.isOn {
            let path = CGMutablePath(), dash = overlay.dash.map { NSNumber(value: Double($0)) }
            for points in overlay.strokes(in: size) { path.addLines(between: points) }
            layers.append(line(path, CGColor(gray: 0, alpha: 0.5 * overlay.opacity), overlay.width + 1.5, dash))
            layers.append(line(path, NSColor(Color(hex: overlay.color).opacity(overlay.opacity)).cgColor, overlay.width, dash))
        }
        return layers
    }

    private func line(_ path: CGPath, _ color: CGColor, _ width: CGFloat, _ dash: [NSNumber] = []) -> CAShapeLayer {
        let layer = CAShapeLayer()
        (layer.path, layer.strokeColor, layer.lineWidth, layer.fillColor) = (path, color, width, nil)
        if !dash.isEmpty { layer.lineDashPattern = dash }
        return layer
    }
}

/// The measuring points and the part that is measured, on a photo as it is turned on screen.
struct MeterSpots: Equatable {
    var points: [MeterPoint]
    /// Nil where nothing has to be outlined.
    var area: CGRect?
    /// Whether the next click places a point.
    var isPlacing = false

    private static let radius: CGFloat = 11

    /// The point within reach of a finger.
    func point(near place: CGPoint, in frame: CGRect) -> Int? {
        let all = points.map { ($0.id, hypot(place.x - frame.minX - $0.x * frame.width, place.y - frame.minY - $0.y * frame.height)) }
        return all.filter { $0.1 < Self.radius + 6 }.min { $0.1 < $1.1 }?.0
    }

    /// Counted from the top.
    func layers(in size: CGSize, scale: CGFloat) -> [CALayer] {
        var layers: [CALayer] = []
        if let area {
            let frame = CGPath(rect: CGRect(x: area.minX * size.width, y: area.minY * size.height, width: area.width * size.width, height: area.height * size.height), transform: nil)
            for (color, width, dash) in [(CGColor(gray: 0, alpha: 0.5), 3.0, []), (CGColor(gray: 1, alpha: 1), 1.5, [6, 4])] as [(CGColor, CGFloat, [NSNumber])] {
                let line = CAShapeLayer()
                (line.path, line.strokeColor, line.lineWidth, line.fillColor, line.lineDashPattern) = (frame, color, width, nil, dash.isEmpty ? nil : dash)
                layers.append(line)
            }
        }
        for point in points {
            let ring = CAShapeLayer(), letter = CATextLayer(), radius = Self.radius
            ring.frame = CGRect(x: point.x * size.width - radius, y: point.y * size.height - radius, width: 2 * radius, height: 2 * radius)
            ring.path = CGPath(ellipseIn: ring.bounds.insetBy(dx: 0.75, dy: 0.75), transform: nil)
            (ring.fillColor, ring.strokeColor, ring.lineWidth, ring.contentsScale) = (CGColor(gray: 0, alpha: 0.45), CGColor(gray: 1, alpha: 1), 1.5, scale)
            (letter.string, letter.font, letter.fontSize) = (point.letter, NSFont.systemFont(ofSize: 11, weight: .bold), 11)
            (letter.foregroundColor, letter.alignmentMode, letter.contentsScale) = (CGColor(gray: 1, alpha: 1), .center, scale)
            letter.frame = CGRect(x: 0, y: radius - 7, width: 2 * radius, height: 14)
            ring.addSublayer(letter)
            layers.append(ring)
        }
        return layers
    }
}

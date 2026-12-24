import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Clickstop

/// Photos opened by the video hardware must have the colors that Preview and Lightroom show.
@Suite struct PictureColorTests {
    /// Strong and soft colors in squares, so that wrong colors, brightness or a wrong profile all show.
    private static let squares: [(CGFloat, CGFloat, CGFloat)] = [
        (0.85, 0.15, 0.15), (0.15, 0.8, 0.2), (0.15, 0.2, 0.85), (0.9, 0.85, 0.1), (0.1, 0.8, 0.8), (0.8, 0.15, 0.75),
        (0.8, 0.6, 0.5), (0.35, 0.25, 0.2), (0.1, 0.1, 0.1), (0.5, 0.5, 0.5), (0.95, 0.95, 0.95), (0.25, 0.45, 0.3),
    ]

    private func photo(_ space: CGColorSpace) throws -> URL {
        let context = try #require(CGContext(data: nil, width: 1920, height: 1280, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for (index, color) in Self.squares.enumerated() {
            context.setFillColor(try #require(CGColor(colorSpace: space, components: [color.0, color.1, color.2, 1])))
            context.fill(CGRect(x: index % 4 * 480, y: index / 4 * 427, width: 480, height: 427))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:24 05:00:00"],
        ] as CFDictionary)
        try #require(CGImageDestinationFinalize(target))
        return file
    }

    /// The middle of each square, in the colors of a Mac's display.
    private func colors(_ image: CIImage) throws -> [[Float]] {
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAh])
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        return Self.squares.indices.map { index in
            var pixel = [Float](repeating: 0, count: 4)
            let spot = CGRect(x: index % 4 * 480 + 240, y: index / 4 * 427 + 213, width: 1, height: 1)
            context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: spot, format: .RGBAf, colorSpace: space)
            // Strong Adobe RGB colors lie outside of what the display has, and are cut off there.
            return pixel[0..<3].map { min(max($0, 0), 1) }
        }
    }

    @Test(arguments: [CGColorSpace.sRGB, CGColorSpace.adobeRGB1998, CGColorSpace.displayP3])
    func hasTheColorsOfThePhoto(name: CFString) throws {
        let space = try #require(CGColorSpace(name: name)), display = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let file = try photo(space)
        defer { try? FileManager.default.removeItem(at: file) }
        // What was painted, and not what another reader of the file makes of it, which could be wrong in the same way.
        let painted = try Self.squares.map { color in
            let color = try #require(CGColor(colorSpace: space, components: [color.0, color.1, color.2, 1]))
            return try #require(color.converted(to: display, intent: .relativeColorimetric, options: nil)?.components).prefix(3).map(Float.init)
        }
        let shown = try #require(PhotoDecoder.surface(of: file, isPreview: false))
        let found = try colors(CIImage(cvPixelBuffer: shown.buffer))
        let farthest = zip(painted, found).flatMap { zip($0, $1).map { abs($0 - $1) } }.max() ?? 1
        let isHardware = CVPixelBufferGetPixelFormatType(shown.buffer) != kCVPixelFormatType_32BGRA
        // A JPEG keeps colors to about one step of 255, and a wide one is spread out further.
        #expect(farthest <= 3 / 255, "\(name): \(farthest * 255) of 255 apart, by hardware: \(isHardware)")
    }
}

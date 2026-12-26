import Accelerate
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Library
import LiveTools
import Shoots
import UniformTypeIdentifiers

extension PhotoAdjustment.Curve {
    init(_ colors: CGColorSpace?) { self = colors?.name == CGColorSpace.adobeRGB1998 ? .power(2.19921875) : .srgb }
}

extension LightroomLook {
    /// - Parameter file: reads how the camera was held, as Lightroom counts a crop on the sensor.
    init(_ look: PhotoAdjustment, of file: URL) {
        let balance: Balance = if PhotoKinds.isRaw(file) { look.balance.map { .kelvin($0.kelvin, $0.tint) } ?? .asShot } else {
            look.warmth == 0 && look.tint == 0 ? .asShot : .relative(look.warmth, look.tint)
        }
        let crop = look.crop.map { crop in
            Crop(left: crop.x, top: crop.y, right: crop.x + crop.width, bottom: crop.y + crop.height).onSensor(PhotoFile(file)?.facts.orientation ?? 1)
        }
        self.init(exposure: look.exposure, balance: balance, crop: crop)
    }
}

extension Picture {
    /// The same picture as it is adjusted, in memory of its own. A 45 megapixel photo takes some hundredths of a second, one as large as the screen a few thousandths.
    ///
    /// This works on the camera's finished picture. Exposure and white balance of a RAW come from RawPhoto, and this only stands in until that is open.
    /// - Parameter light: of a RAW, for its white balance.
    func adjusted(_ look: PhotoAdjustment, light: RawLight? = nil) -> Picture {
        guard !look.isEmpty else { return self }
        return changed(look, light) ?? self
    }

    /// The same in red, green and blue, and not as a JPEG keeps it.
    var unpacked: Picture? { CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA ? self : changed(PhotoAdjustment(), nil) }

    private func changed(_ look: PhotoAdjustment, _ light: RawLight?) -> Picture? {
        let colors = colors ?? CGColorSpace(name: CGColorSpace.sRGB)
        let wanted = look.crop?.size(of: size) ?? size, start = look.crop?.area.origin ?? .zero
        let (wide, high) = (min(Int(wanted.width), width), min(Int(wanted.height), height))
        // On even pixels, because color is kept for two by two.
        let x = min(Int((start.x * size.width).rounded()), width - wide) / 2 * 2, y = min(Int((start.y * size.height).rounded()), height - high) / 2 * 2
        guard let result = Self.buffer(wide, high, kCVPixelFormatType_32BGRA, colors) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        CVPixelBufferLockBaseAddress(result, [])
        defer {
            CVPixelBufferUnlockBaseAddress(result, [])
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        }
        guard let place = CVPixelBufferGetBaseAddress(result) else { return nil }
        var target = vImage_Buffer(data: place, height: vImagePixelCount(high), width: vImagePixelCount(wide), rowBytes: CVPixelBufferGetBytesPerRow(result))
        let flags = vImage_Flags(kvImageNoFlags)
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            guard let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0), let color = CVPixelBufferGetBaseAddressOfPlane(buffer, 1), var rules = Self.rules else { return nil }
            let (lumaRow, colorRow) = (CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), CVPixelBufferGetBytesPerRowOfPlane(buffer, 1))
            var brightness = vImage_Buffer(data: luma + y * lumaRow + x, height: vImagePixelCount(high), width: vImagePixelCount(wide), rowBytes: lumaRow)
            var hues = vImage_Buffer(data: color + y / 2 * colorRow + x, height: vImagePixelCount((high + 1) / 2), width: vImagePixelCount((wide + 1) / 2), rowBytes: colorRow)
            // Blue first, as the graphics card wants it.
            let order: [UInt8] = [3, 2, 1, 0]
            guard vImageConvert_420Yp8_CbCr8ToARGB8888(&brightness, &hues, &target, &rules, order, 255, flags) == kvImageNoError else { return nil }
        case kCVPixelFormatType_32BGRA:
            guard let bytes = CVPixelBufferGetBaseAddress(buffer) else { return nil }
            let row = CVPixelBufferGetBytesPerRow(buffer)
            var source = vImage_Buffer(data: bytes + y * row + x * 4, height: vImagePixelCount(high), width: vImagePixelCount(wide), rowBytes: row)
            guard vImageCopyBuffer(&source, &target, 4, flags) == kvImageNoError else { return nil }
        default:
            return nil
        }
        if look.changesLight {
            let tables = look.tables(PhotoAdjustment.Curve(colors), light: light)
            // In the order of the bytes in memory: blue, green, red. The last one is not used.
            guard vImageTableLookUp_ARGB8888(&target, &target, tables.blue, tables.green, tables.red, nil, flags) == kvImageNoError else { return nil }
        }
        return Picture(result)
    }

    /// How a JPEG keeps color.
    private static let rules: vImage_YpCbCrToARGB? = {
        var range = vImage_YpCbCrPixelRange(Yp_bias: 0, CbCr_bias: 128, YpRangeMax: 255, CbCrRangeMax: 255, YpMax: 255, YpMin: 0, CbCrMax: 255, CbCrMin: 0)
        var rules = vImage_YpCbCrToARGB()
        guard let matrix = kvImage_YpCbCrToARGBMatrix_ITU_R_601_4,
              vImageConvert_YpCbCrToARGB_GenerateConversion(matrix, &range, &rules, kvImage420Yp8_CbCr8, kvImageARGB8888, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return rules
    }()

    /// For what draws a CGImage, as the small pictures.
    var image: CGImage? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                         space: colors ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)?.makeImage()
    }
}

/// Finishes whole photos away from the main thread, one after the other.
actor PhotoLab {
    static let shared = PhotoLab()

    /// - Parameter raw: where exposure and white balance come from. Without it, they are worked out from the camera's picture.
    func adjust(_ picture: Picture, _ look: PhotoAdjustment, raw: RawPhoto? = nil, staysReady: Bool = false) -> Picture {
        look.changesLight ? raw?.finished(look, size: picture.size, staysReady: staysReady) ?? picture.adjusted(look, light: raw?.light) : picture.adjusted(look)
    }
}

/// A copy of a photo as it is adjusted and turned on screen, for someone who does not use Clickstop.
enum AdjustedPicture {
    /// All of its pixels, or as many as the crop leaves. Not turned.
    static func image(of file: URL, with look: PhotoAdjustment) -> CGImage? {
        guard let photo = PhotoDecoder.surface(of: file, isPreview: false) else { return nil }
        let raw = look.changesLight ? photo.shrunk(to: 2048).flatMap { RawPhoto(file, shown: $0) } : nil
        return (raw?.finished(look, size: photo.size) ?? photo.adjusted(look, light: raw?.light ?? RawPhoto.light(of: file))).image
    }

    static func jpeg(of file: URL, with look: PhotoAdjustment, turn: LiveTurn) throws -> Data {
        try autoreleasepool {
            let orientation = [LiveTurn.none: 1, .right: 6, .half: 3, .left: 8][turn] ?? 1
            guard let image = image(of: file, with: look), let turned = PhotoDecoder.turned(image, orientation) else { throw CocoaError(.fileReadCorruptFile) }
            return try SketchPicture.write(turned, notesOf: file, quality: 0.95)
        }
    }
}

import Accelerate
import CoreGraphics
import CoreVideo
import ImageIO
import IOSurface
import Library
import VideoToolbox

/// An unpacked photo in memory that the graphics card reads as it is. Putting one on screen takes the main
/// thread less than a millisecond, where a CGImage of 45 megapixels takes over fifty.
struct Picture: @unchecked Sendable, Equatable {
    let buffer: CVPixelBuffer

    var width: Int { CVPixelBufferGetWidth(buffer) }
    var height: Int { CVPixelBufferGetHeight(buffer) }
    var size: CGSize { CGSize(width: width, height: height) }
    var surface: IOSurface? { CVPixelBufferGetIOSurface(buffer).map { unsafeBitCast($0.takeUnretainedValue(), to: IOSurface.self) } }
    var bytes: Int { surface?.allocationSize ?? CVPixelBufferGetDataSize(buffer) }

    static func == (a: Picture, b: Picture) -> Bool { a.buffer === b.buffer }

    init(_ buffer: CVPixelBuffer) { self.buffer = buffer }

    /// For pictures that the video hardware cannot open.
    init?(_ image: CGImage) {
        let colors = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let buffer = Self.buffer(image.width, image.height, kCVPixelFormatType_32BGRA, colors) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colors,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        self.buffer = buffer
    }

    fileprivate static func buffer(_ width: Int, _ height: Int, _ format: OSType, _ colors: CGColorSpace?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any], kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary, &buffer)
        if let buffer, let colors { CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, colors, .shouldPropagate) }
        return buffer
    }

    /// The same picture with its long side this many pixels, for showing the whole photo without shimmering patterns.
    func shrunk(to pixels: Int) -> Picture? {
        let long = max(width, height)
        guard long > pixels else { return self }
        // Even sizes, because color is stored for two pixels at a time.
        func fit(_ side: Int) -> Int { max(2, side * pixels / long / 2 * 2) }
        guard let target = Self.buffer(fit(width), fit(height), CVPixelBufferGetPixelFormatType(buffer), nil) else { return nil }
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        guard let session else { return nil }
        defer { VTPixelTransferSessionInvalidate(session) }
        guard VTPixelTransferSessionTransferImage(session, from: buffer, to: target) == noErr else { return nil }
        CVBufferPropagateAttachments(buffer, target)
        return Picture(target)
    }

    /// The number is the one Exif uses. Nil for mirrored pictures, which cameras do not write.
    fileprivate func turned(_ orientation: Int) -> Picture? {
        let rotation: CFString
        switch orientation {
        case 3: rotation = kVTRotation_180
        case 6: rotation = kVTRotation_CW90
        case 8: rotation = kVTRotation_CCW90
        case 2, 4, 5, 7: return nil
        default: return self
        }
        let isSideways = orientation != 3
        guard let target = Self.buffer(isSideways ? height : width, isSideways ? width : height, CVPixelBufferGetPixelFormatType(buffer), nil) else { return nil }
        var session: VTPixelRotationSession?
        VTPixelRotationSessionCreate(nil, &session)
        guard let session else { return nil }
        defer { VTPixelRotationSessionInvalidate(session) }
        VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: rotation)
        guard VTPixelRotationSessionRotateImage(session, buffer, target) == noErr else { return nil }
        CVBufferPropagateAttachments(buffer, target)
        return Picture(target)
    }

    /// Its brightness, for measuring. The hardware keeps brightness apart from color, so nothing has to be worked out.
    func gray(maxPixels: Int) -> GrayPicture? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        var source = vImage_Buffer(data: start, height: vImagePixelCount(height), width: vImagePixelCount(width),
                                   rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0))
        let scale = min(1, Double(maxPixels) / Double(max(width, height)))
        let (small, low) = (Int(Double(width) * scale), Int(Double(height) * scale))
        var levels = [UInt8](repeating: 0, count: small * low)
        let isDone = levels.withUnsafeMutableBytes { memory -> Bool in
            var target = vImage_Buffer(data: memory.baseAddress, height: vImagePixelCount(low), width: vImagePixelCount(small), rowBytes: small)
            return vImageScale_Planar8(&source, &target, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
        return isDone ? GrayPicture(width: small, height: low, levels: levels) : nil
    }
}

extension PhotoDecoder {
    /// The photo at every pixel, or its smaller preview. Opened by the Mac's video hardware where possible,
    /// which is five times as fast as the usual way for a 45 megapixel photo.
    static func surface(of file: URL, isPreview: Bool) -> Picture? {
        guard let photo = PhotoFile(file), photo.isUnderstood, let part = photo.picture(filling: isPreview ? 1000 : .max),
              let data = PhotoFile.data(of: part, in: file) else { return picture(of: file, maxPixels: isPreview ? 1620 : nil).flatMap(Picture.init) }
        // Without a small picture inside, a JPEG is shrunk while it is opened, which takes less memory.
        if isPreview, (part.longSide ?? 0) > 3000 { return picture(of: file, maxPixels: 1620).flatMap(Picture.init) }
        if let picture = JPEGHardware.shared.open(data, colors: colors(of: data, photo, file))?.turned(photo.facts.orientation) { return picture }
        return picture(of: file, maxPixels: isPreview ? 1620 : nil).flatMap(Picture.init)
    }

    private static func colors(of data: Data, _ photo: PhotoFile, _ file: URL) -> CGColorSpace? {
        // The pictures inside a RAW do not say which colors they use.
        if PhotoKinds.isRaw(file) { return CGColorSpace(name: photo.facts.isAdobeRGB ? CGColorSpace.adobeRGB1998 : CGColorSpace.sRGB) }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
    }
}

/// Opens JPEGs on the part of the chip that is made for them. It handles several at once.
final class JPEGHardware: @unchecked Sendable {
    static let shared = JPEGHardware()

    private struct Shape: Hashable { let width, height: Int32 }

    private let lock = NSLock()
    /// Sessions that are free, as starting one takes longer than opening a small picture.
    private var free: [Shape: [(VTDecompressionSession, CMVideoFormatDescription)]] = [:]

    /// Nil if the hardware cannot do it. ImageIO can open every JPEG.
    func open(_ data: Data, colors: CGColorSpace?) -> Picture? {
        guard let colors, let shape = Self.shape(of: data), let (session, format) = take(shape) else { return nil }
        var block: CMBlockBuffer?
        // The data stays alive until the call returns, and nothing is copied.
        let made = data.withUnsafeBytes { bytes -> CVPixelBuffer? in
            guard let start = bytes.baseAddress else { return nil }
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: UnsafeMutableRawPointer(mutating: start), blockLength: data.count,
                                               blockAllocator: kCFAllocatorNull, customBlockSource: nil, offsetToData: 0, dataLength: data.count,
                                               flags: 0, blockBufferOut: &block)
            var sample: CMSampleBuffer?
            var length = data.count
            guard let block, CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                                       sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
                                                       sampleSizeArray: &length, sampleBufferOut: &sample) == noErr, let sample else { return nil }
            var result: CVPixelBuffer?
            // Without the asynchronous flag the handler has run when this returns.
            VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
                if status == noErr { result = image }
            }
            return result
        }
        guard let made else {
            VTDecompressionSessionInvalidate(session)
            return nil
        }
        give(back: session, format, shape)
        // The session takes the picture for video, which would show it too bright.
        CVBufferSetAttachment(made, kCVImageBufferCGColorSpaceKey, colors, .shouldPropagate)
        return Picture(made)
    }

    private func take(_ shape: Shape) -> (VTDecompressionSession, CMVideoFormatDescription)? {
        lock.lock()
        let known = free[shape]?.popLast()
        lock.unlock()
        if let known { return known }
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_JPEG, width: shape.width, height: shape.height,
                                       extensions: nil, formatDescriptionOut: &format)
        guard let format else { return nil }
        var session: VTDecompressionSession?
        VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any], kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary, outputCallback: nil, decompressionSessionOut: &session)
        return session.map { ($0, format) }
    }

    private func give(back session: VTDecompressionSession, _ format: CMVideoFormatDescription, _ shape: Shape) {
        lock.lock()
        defer { lock.unlock() }
        if free.count > 6, free[shape] == nil { free.removeAll() }
        free[shape, default: []].append((session, format))
    }

    /// The size of an ordinary color JPEG. Nil for progressive ones and grays, which the hardware refuses.
    private static func shape(of data: Data) -> Shape? {
        data.withUnsafeBytes { bytes -> Shape? in
            var place = 2
            while place + 9 < bytes.count {
                guard bytes[place] == 0xFF else { return nil }
                let mark = bytes[place + 1]
                if mark == 0xFF { place += 1; continue }
                let length = Int(bytes[place + 2]) << 8 | Int(bytes[place + 3])
                if mark == 0xC0 {
                    guard bytes[place + 4] == 8, bytes[place + 9] == 3 else { return nil }
                    return Shape(width: Int32(bytes[place + 7]) << 8 | Int32(bytes[place + 8]), height: Int32(bytes[place + 5]) << 8 | Int32(bytes[place + 6]))
                }
                guard mark != 0xDA, !(0xC1...0xCF).contains(mark) || mark == 0xC4 || mark == 0xCC, length >= 2 else { return nil }
                place += 2 + length
            }
            return nil
        }
    }
}

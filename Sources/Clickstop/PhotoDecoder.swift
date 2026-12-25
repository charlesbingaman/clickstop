import Accelerate
import CoreGraphics
import ImageIO
import Library
import UniformTypeIdentifiers

/// Opens photos. A RAW is shown by the finished JPEG inside it, which opens many times faster
/// than developing the RAW would.
enum PhotoDecoder {
    /// The picture at about this size, or at its full size for nil. Upright, and fully unpacked,
    /// so that showing it does not hold up the screen.
    static func picture(of file: URL, maxPixels: Int?) -> CGImage? {
        guard let photo = PhotoFile(file), photo.isUnderstood, let part = photo.picture(showing: maxPixels),
              let data = PhotoFile.data(of: part, in: file),
              let source = CGImageSourceCreateWithData(data as CFData, plain) else { return other(file, maxPixels) }
        var image = open(source, maxPixels: maxPixels, turns: false)
        if photo.facts.isAdobeRGB, PhotoKinds.isRaw(file), let space = CGColorSpace(name: CGColorSpace.adobeRGB1998) {
            image = image?.copy(colorSpace: space) ?? image
        }
        return image.flatMap { turned($0, photo.facts.orientation) } ?? other(file, maxPixels)
    }

    /// For the formats that only macOS knows.
    private static func other(_ file: URL, _ maxPixels: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, plain) else { return nil }
        if maxPixels == nil, !PhotoKinds.isRaw(file) { return open(source, maxPixels: nil, turns: true) }
        let long = maxPixels ?? 20_000
        // A RAW's own preview, unless it is too small to be of use. In full, that is anything but the whole photo.
        let enough = maxPixels == nil ? wholeSide(source) * 9 / 10 : min(long, 1000)
        if let ready = open(source, maxPixels: long, turns: true, ifAbsent: true), max(ready.width, ready.height) >= enough { return ready }
        return open(source, maxPixels: long, turns: true)
    }

    private static func wholeSide(_ source: CGImageSource) -> Int {
        let notes = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return max(notes?[kCGImagePropertyPixelWidth] as? Int ?? 0, notes?[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }

    private static let plain = [kCGImageSourceShouldCache: false] as CFDictionary

    private static func open(_ source: CGImageSource, maxPixels: Int?, turns: Bool, ifAbsent: Bool = false) -> CGImage? {
        guard let maxPixels else {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
            guard turns, let notes = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return image }
            return turned(image, notes[kCGImagePropertyOrientation] as? Int ?? 1)
        }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            ifAbsent ? kCGImageSourceCreateThumbnailFromImageIfAbsent : kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: turns,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    /// Turns a picture upright. The number is the one Exif uses.
    static func turned(_ image: CGImage, _ orientation: Int) -> CGImage? {
        guard (2...8).contains(orientation) else { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let format = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: space,
                                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)),
              var source = try? vImage_Buffer(cgImage: image, format: format) else { return nil }
        defer { source.free() }
        // Exif 2, 4, 5 and 7 are mirrored, which cameras do not write but editors do.
        if [2, 4, 5, 7].contains(orientation) { vImageHorizontalReflect_ARGB8888(&source, &source, vImage_Flags(kvImageNoFlags)) }
        let quarters: UInt8 = [3: 2, 4: 2, 5: 1, 6: 3, 7: 3, 8: 1][orientation] ?? 0
        let isSideways = quarters % 2 == 1
        guard var target = try? vImage_Buffer(width: Int(isSideways ? source.height : source.width),
                                              height: Int(isSideways ? source.width : source.height), bitsPerPixel: 32) else { return nil }
        defer { target.free() }
        let black: [UInt8] = [0, 0, 0, 255]
        guard vImageRotate90_ARGB8888(&source, &target, quarters, black, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return try? target.createCGImage(format: format)
    }

    /// The brightness of a picture, for measuring.
    static func gray(_ image: CGImage) -> GrayPicture? {
        let (width, height) = (image.width, image.height)
        var levels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = levels.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? GrayPicture(width: width, height: height, levels: levels) : nil
    }
}

/// Small pictures of every photo seen before, so that a large shoot, or one on a slow drive, shows at once.
/// macOS may clear it; everything in it can be made again.
struct ThumbnailStore: Sendable {
    private let folder = Storage.caches.appendingPathComponent("Thumbnails", isDirectory: true)

    /// Changes when the photo does.
    private func file(for record: PhotoRecord) -> URL {
        let text = "\(record.id.path)\n\(record.size)\n\(record.modified.timeIntervalSince1970)"
        let name = text.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return folder.appendingPathComponent(String(name, radix: 16) + ".jpg")
    }

    func read(_ record: PhotoRecord) -> CGImage? {
        guard let data = try? Data(contentsOf: file(for: record)), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    func write(_ image: CGImage, for record: PhotoRecord) {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? (data as Data).write(to: file(for: record), options: .atomic)
    }

    /// Drops the pictures that were made longest ago once there are more than this many bytes.
    func trim(to limit: Int = 500_000_000) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? [])
            .filter { $0.pathExtension == "jpg" }
            .compactMap { file in (try? file.resourceValues(forKeys: keys)).map { (file, $0.fileSize ?? 0, $0.contentModificationDate ?? .distantPast) } }
            .sorted { $0.2 > $1.2 }
        var total = 0
        for (file, size, _) in files {
            total += size
            if total > limit { try? FileManager.default.removeItem(at: file) }
        }
    }
}

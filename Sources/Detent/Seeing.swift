import Assist
import CoreVideo
import Library
import Vision
import VideoToolbox

/// What the Mac can make out in a picture with its own Vision framework. Nothing leaves the Mac.
enum Seeing {
    /// Has every model look at an empty picture once, so that macOS loads them.
    static func warmUp() {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 512, 512, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &buffer)
        guard let buffer else { return }
        let words = VNRecognizeTextRequest()
        words.recognitionLevel = .accurate
        words.usesLanguageCorrection = false
        // One after the other, so that a slow one does not hold up what is ready.
        let requests: [VNRequest] = [VNDetectFaceRectanglesRequest(), VNDetectHumanRectanglesRequest(), VNGenerateForegroundInstanceMaskRequest(), words]
        for request in requests { try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request]) }
    }

    // MARK: Comparing

    /// A small copy in plain amounts of light. Always from the same kind of file, because a camera's JPEG and the
    /// preview in its RAW are not equally crisp.
    static func plate(of file: URL) -> (plate: Plate, people: [PhotoFacts.Area])? {
        guard let picture = autoreleasepool(invoking: { PhotoDecoder.surface(of: file, isPreview: true) }), let plate = plate(of: picture) else { return nil }
        return (plate, people(in: picture))
    }

    static func plate(of picture: Picture) -> Plate? {
        guard let small = picture.shrunk(to: SetCheck.pixels), let plain = small.plain() else { return nil }
        CVPixelBufferLockBaseAddress(plain, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(plain, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(plain)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let (width, height, row) = (CVPixelBufferGetWidth(plain), CVPixelBufferGetHeight(plain), CVPixelBufferGetBytesPerRow(plain))
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                // Blue comes first in the Mac's own pictures.
                let from = y * row + x * 4, to = (y * width + x) * 4
                (pixels[to], pixels[to + 1], pixels[to + 2]) = (start[from + 2], start[from + 1], start[from])
            }
        }
        return pixels.withUnsafeBufferPointer { Plate(width: width, height: height, pixels: $0) }
    }

    /// People move between two photos of a set, so what they cover is not compared.
    static func people(in picture: Picture) -> [PhotoFacts.Area] {
        guard let small = picture.shrunk(to: 1024) else { return [] }
        let bodies = VNDetectHumanRectanglesRequest(), faces = VNDetectFaceRectanglesRequest()
        bodies.upperBodyOnly = false
        try? VNImageRequestHandler(cvPixelBuffer: small.buffer).perform([bodies, faces])
        let found = (bodies.results ?? []).filter { $0.confidence > 0.5 }.map { area($0.boundingBox, room: 0.12) }
            + (faces.results ?? []).filter { $0.confidence > 0.6 }.map { area($0.boundingBox, room: 0.6) }
        return found
    }

    /// Vision counts from the bottom. The room around it is in parts of its own size.
    static func area(_ box: CGRect, room: Double = 0) -> PhotoFacts.Area {
        let left = max(0, box.minX - box.width * room), right = min(1, box.maxX + box.width * room)
        let top = max(0, 1 - box.maxY - box.height * room), bottom = min(1, 1 - box.minY + box.height * room)
        return PhotoFacts.Area(x: left, y: top, width: right - left, height: bottom - top)
    }

    // MARK: The subject

    /// Which part of a picture belongs to the things in front.
    struct Cutout: Sendable {
        let width, height: Int
        let levels: [UInt8]

        /// - Parameter room: how far from the edge it has to be, in parts of the width.
        func contains(_ x: Double, _ y: Double, room: Double = 0) -> Bool {
            let steps: [(Double, Double)] = room > 0 ? [(0, 0), (-room, 0), (room, 0), (0, -room), (0, room)] : [(0, 0)]
            return steps.allSatisfy { dx, dy in
                let column = Int((x + dx) * Double(width)), row = Int((y + dy * Double(width) / Double(height)) * Double(height))
                return column >= 0 && row >= 0 && column < width && row < height && levels[row * width + column] > 127
            }
        }
    }

    /// Nil if nothing stands out from the background.
    static func subject(in picture: Picture) -> Cutout? {
        guard let small = picture.shrunk(to: 1024) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cvPixelBuffer: small.buffer)
        try? handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty, let mask = try? found.generateMask(forInstances: found.allInstances) else { return nil }
        return cutout(mask)
    }

    static func cutout(_ mask: CVPixelBuffer) -> Cutout? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let (width, height, row) = (CVPixelBufferGetWidth(mask), CVPixelBufferGetHeight(mask), CVPixelBufferGetBytesPerRow(mask))
        var levels = [UInt8](repeating: 0, count: width * height)
        switch CVPixelBufferGetPixelFormatType(mask) {
        case kCVPixelFormatType_OneComponent32Float:
            for y in 0..<height {
                let line = (start + y * row).assumingMemoryBound(to: Float.self)
                for x in 0..<width { levels[y * width + x] = UInt8(min(max(line[x], 0), 1) * 255) }
            }
        case kCVPixelFormatType_OneComponent8:
            for y in 0..<height {
                let line = (start + y * row).assumingMemoryBound(to: UInt8.self)
                for x in 0..<width { levels[y * width + x] = line[x] }
            }
        default: return nil
        }
        return Cutout(width: width, height: height, levels: levels)
    }

    // MARK: Writing

    /// Lines of text with the angle they run at.
    static func writing(in picture: Picture) -> (lines: [LabelTilt.Line], areas: [PhotoFacts.Area]) {
        guard let small = picture.shrunk(to: 2048) else { return ([], []) }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cvPixelBuffer: small.buffer).perform([request])
        let found = (request.results ?? []).filter { $0.confidence > 0.4 }
        let (width, height) = (Double(small.width), Double(small.height))
        return (found.map { text in
            // The lower edge is steadier than the upper one, where capitals and accents stand out.
            let across = (text.bottomRight.x - text.bottomLeft.x) * width, up = (text.bottomRight.y - text.bottomLeft.y) * height
            return LabelTilt.Line(angle: -atan2(up, across) * 180 / .pi, length: hypot(across, up) / width)
        }, found.map { area($0.boundingBox) })
    }
}

extension Picture {
    /// The same picture as blue, green, red and an unused byte, for measuring colors.
    func plain() -> CVPixelBuffer? {
        if CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA { return buffer }
        var target: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &target)
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        guard let target, let session else { return nil }
        defer { VTPixelTransferSessionInvalidate(session) }
        return VTPixelTransferSessionTransferImage(session, from: buffer, to: target) == noErr ? target : nil
    }
}

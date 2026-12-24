import CoreGraphics
import Library
import Vision

/// Looks for closed eyes and missed focus with the Mac's own Vision framework. Nothing leaves the Mac,
/// and nothing here ever marks a photo.
enum PhotoChecker {
    /// Half of a 45 megapixel photo's long side. Smaller pictures look sharp when the photo is not.
    private static let pixels = 4096

    /// People are found on a picture this large, which is several times faster.
    private static let facePixels = 1620

    static func check(_ item: CullItem, _ picture: Picture?) async -> PhotoCheck? {
        // The photo is usually in memory already, as those around the one on show are checked first.
        var picture = picture
        if picture == nil {
            if let own = item.picture { picture = await own(pixels).flatMap(Picture.init) } else if let file = item.record.shown {
                picture = autoreleasepool { PhotoDecoder.surface(of: file, isPreview: false) }
            }
        }
        guard let picture, let gray = picture.gray(maxPixels: pixels) ?? slowGray(item), let small = picture.shrunk(to: facePixels) else { return nil }
        let faces = faces(in: small, gray)
        let sharpest = gray.sharpness()
        let subject = faces.first?.area ?? item.record.facts.flatMap(focusArea)
        let sharpness = faces.first.map(\.sharpness) ?? subject.map { gray.sharpness(in: $0) } ?? sharpest
        return PhotoCheck(faces: faces, sharpness: sharpness, sharpest: sharpest, burnt: subject.map { gray.burnt(in: $0) } ?? 0, tone: small.tone, look: look(of: small))
    }

    /// For the few pictures that the video hardware did not open.
    private static func slowGray(_ item: CullItem) -> GrayPicture? {
        guard let file = item.record.shown else { return nil }
        return autoreleasepool { PhotoDecoder.picture(of: file, maxPixels: pixels).flatMap(PhotoDecoder.gray) }
    }

    /// A little more than the focus points, as the subject seldom ends where they do.
    private static func focusArea(_ facts: PhotoFacts) -> PhotoFacts.Area? {
        guard let left = facts.focusAreas.map(\.x).min(), let top = facts.focusAreas.map(\.y).min(),
              let right = facts.focusAreas.map({ $0.x + $0.width }).max(), let bottom = facts.focusAreas.map({ $0.y + $0.height }).max()
        else { return nil }
        return PhotoFacts.Area(x: left - 0.02, y: top - 0.02, width: right - left + 0.04, height: bottom - top + 0.04)
    }

    /// The Mac's own idea of a good picture. Nil before macOS 15.
    private static func look(of picture: Picture) -> Double? {
        guard #available(macOS 15, *) else { return nil }
        let request = VNCalculateImageAestheticsScoresRequest()
        try? VNImageRequestHandler(cvPixelBuffer: picture.buffer).perform([request])
        return request.results?.first.map { Double($0.overallScore) }
    }

    /// Largest first. The heads are looked for on their own, because together with the eyes and mouth Vision only tells
    /// turned heads in steps of 45 degrees.
    private static func heads(_ handler: VNImageRequestHandler) -> [VNFaceObservation] {
        let heads = VNDetectFaceRectanglesRequest(), marks = VNDetectFaceLandmarksRequest()
        try? handler.perform([heads])
        guard let found = heads.results, !found.isEmpty else { return [] }
        marks.inputFaceObservations = found
        try? handler.perform([marks])
        return (marks.results ?? []).filter { $0.confidence > 0.6 && $0.boundingBox.height > 0.04 }.sorted { $0.boundingBox.height > $1.boundingBox.height }
    }

    /// Largest first. Faces in the background are left out.
    private static func faces(in picture: Picture, _ gray: GrayPicture) -> [PhotoCheck.Face] {
        let handler = VNImageRequestHandler(cvPixelBuffer: picture.buffer), found = heads(handler)
        guard let largest = found.first?.boundingBox.height else { return [] }
        let judge = VNDetectFaceCaptureQualityRequest()
        judge.inputFaceObservations = found
        try? handler.perform([judge])
        let qualities = Dictionary((judge.results ?? []).map { ($0.uuid, $0.faceCaptureQuality) }) { $1 }
        return found.filter { $0.boundingBox.height > largest * 0.35 }.prefix(24).map { face in
            let box = face.boundingBox
            // Vision counts from the bottom.
            let area = PhotoFacts.Area(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            // Focus is judged at the eyes, where it matters.
            let eyes = PhotoFacts.Area(x: area.x + area.width * 0.1, y: area.y + area.height * 0.2, width: area.width * 0.8, height: area.height * 0.35)
            return PhotoCheck.Face(area: area, eyes: openness(of: face, in: picture.size), sharpness: gray.sharpness(in: eyes),
                                   turn: face.yaw.map { $0.doubleValue * 180 / .pi }, quality: qualities[face.uuid].flatMap { $0.map(Double.init) },
                                   smile: smile(of: face, in: picture.size))
        }
    }

    /// Where the larger faces look and whether their eyes are shut, for finding a photo by it.
    static func looks(in picture: Picture) -> [(gaze: PhotoDescription.Gaze, hasClosedEyes: Bool, isSmiling: Bool?)] {
        heads(VNImageRequestHandler(cvPixelBuffer: picture.buffer)).prefix(24).map { face in
            let turn = (face.yaw?.doubleValue ?? 0) * 180 / .pi, tip = (face.pitch?.doubleValue ?? 0) * 180 / .pi
            // Someone at the edge of a group turns the head by up to 29 degrees and still looks into the camera.
            let gaze: PhotoDescription.Gaze = abs(turn) < 32 && abs(tip) < 25 ? .camera : abs(turn) >= abs(tip) ? (turn < 0 ? .left : .right) : tip > 0 ? .down : .up
            let known = PhotoCheck.Face(area: Seeing.area(face.boundingBox), eyes: openness(of: face, in: picture.size), sharpness: nil, smile: smile(of: face, in: picture.size))
            return (gaze, known.hasClosedEyes, known.isSmiling)
        }
    }

    /// The height of the eyes for their width. Nil from the side, where they cannot be judged.
    private static func openness(of face: VNFaceObservation, in size: CGSize) -> Double? {
        guard let marks = face.landmarks, marks.confidence > 0.5, abs(face.yaw?.doubleValue ?? 0) < 0.7 else { return nil }
        let eyes = [marks.leftEye, marks.rightEye].compactMap { eye -> Double? in
            guard let points = eye?.pointsInImage(imageSize: size), points.count >= 6 else { return nil }
            // The two points furthest apart are the corners.
            var corners = (points[0], points[1], CGFloat(0))
            for a in points { for b in points where hypot(a.x - b.x, a.y - b.y) > corners.2 { corners = (a, b, hypot(a.x - b.x, a.y - b.y)) } }
            guard corners.2 > 8 else { return nil }
            let (dx, dy) = ((corners.1.x - corners.0.x) / corners.2, (corners.1.y - corners.0.y) / corners.2)
            let heights = points.map { ($0.y - corners.0.y) * dx - ($0.x - corners.0.x) * dy }
            return Double((heights.max()! - heights.min()!) / corners.2)
        }
        // A wink is not a blink, so the more open eye counts.
        return eyes.count == 2 ? eyes.max() : nil
    }

    /// The width of the mouth for the distance between the eyes. Both shrink alike when the head turns.
    private static func smile(of face: VNFaceObservation, in size: CGSize) -> Double? {
        guard let marks = face.landmarks, marks.confidence > 0.5, abs(face.yaw?.doubleValue ?? 0) < 0.7,
              let mouth = marks.outerLips?.pointsInImage(imageSize: size), let left = marks.leftEye?.pointsInImage(imageSize: size), let right = marks.rightEye?.pointsInImage(imageSize: size),
              let start = mouth.map(\.x).min(), let end = mouth.map(\.x).max(), !left.isEmpty, !right.isEmpty else { return nil }
        func middle(_ points: [CGPoint]) -> CGPoint { CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count)) }
        let (a, b) = (middle(left), middle(right)), eyes = hypot(a.x - b.x, a.y - b.y)
        return eyes > 8 ? Double((end - start) / eyes) : nil
    }
}

extension Picture {
    /// How light, how contrasty and how warm it is. The hardware keeps brightness and color apart, which makes this quick.
    var tone: PhotoCheck.Tone? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let light = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)?.assumingMemoryBound(to: UInt8.self),
              let color = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let (row, colorRow) = (CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), CVPixelBufferGetBytesPerRowOfPlane(buffer, 1))
        var sum = 0.0, squares = 0.0, warm = 0.0, count = 0.0
        for y in stride(from: 0, to: height - 1, by: 8) {
            for x in stride(from: 0, to: width - 1, by: 8) {
                let level = Double(light[y * row + x]) / 255, pair = y / 2 * colorRow + x / 2 * 2
                sum += level
                squares += level * level
                // More red and less blue.
                warm += Double(Int(color[pair + 1]) - Int(color[pair])) / 255
                count += 1
            }
        }
        guard count > 0 else { return nil }
        let mean = sum / count
        return PhotoCheck.Tone(brightness: mean, contrast: max(0, squares / count - mean * mean).squareRoot(), warmth: 0.5 + warm / count / 2)
    }
}

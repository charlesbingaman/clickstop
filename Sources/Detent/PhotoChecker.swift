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
            if let own = item.picture { picture = await own(pixels).flatMap(Picture.init) } else if !item.record.files.isEmpty {
                picture = autoreleasepool { PhotoDecoder.surface(of: item.record.quickest, isPreview: false) }
            }
        }
        guard let picture, let gray = picture.gray(maxPixels: pixels) ?? slowGray(item), let small = picture.shrunk(to: facePixels) else { return nil }
        let faces = faces(in: small, gray)
        let sharpest = gray.sharpness()
        let subject = faces.first?.area ?? item.record.facts.flatMap(focusArea)
        let sharpness = faces.first.map(\.sharpness) ?? subject.map { gray.sharpness(in: $0) } ?? sharpest
        return PhotoCheck(faces: faces, sharpness: sharpness, sharpest: sharpest, burnt: subject.map { gray.burnt(in: $0) } ?? 0)
    }

    /// For the few pictures that the video hardware did not open.
    private static func slowGray(_ item: CullItem) -> GrayPicture? {
        guard !item.record.files.isEmpty else { return nil }
        return autoreleasepool { PhotoDecoder.picture(of: item.record.quickest, maxPixels: pixels).flatMap(PhotoDecoder.gray) }
    }

    /// A little more than the focus points, as the subject seldom ends where they do.
    private static func focusArea(_ facts: PhotoFacts) -> PhotoFacts.Area? {
        guard let left = facts.focusAreas.map(\.x).min(), let top = facts.focusAreas.map(\.y).min(),
              let right = facts.focusAreas.map({ $0.x + $0.width }).max(), let bottom = facts.focusAreas.map({ $0.y + $0.height }).max()
        else { return nil }
        return PhotoFacts.Area(x: left - 0.02, y: top - 0.02, width: right - left + 0.04, height: bottom - top + 0.04)
    }

    /// Largest first. Faces in the background are left out.
    private static func faces(in picture: Picture, _ gray: GrayPicture) -> [PhotoCheck.Face] {
        let request = VNDetectFaceLandmarksRequest()
        try? VNImageRequestHandler(cvPixelBuffer: picture.buffer).perform([request])
        let found = (request.results ?? []).filter { $0.confidence > 0.6 && $0.boundingBox.height > 0.04 }
            .sorted { $0.boundingBox.height > $1.boundingBox.height }
        guard let largest = found.first?.boundingBox.height else { return [] }
        return found.filter { $0.boundingBox.height > largest * 0.35 }.prefix(24).map { face in
            let box = face.boundingBox
            // Vision counts from the bottom.
            let area = PhotoFacts.Area(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            // Focus is judged at the eyes, where it matters.
            let eyes = PhotoFacts.Area(x: area.x + area.width * 0.1, y: area.y + area.height * 0.2, width: area.width * 0.8, height: area.height * 0.35)
            return PhotoCheck.Face(area: area, eyes: openness(of: face, in: picture.size),
                                   sharpness: gray.sharpness(in: eyes))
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
}

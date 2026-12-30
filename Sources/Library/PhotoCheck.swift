import Foundation
import Words

/// What the Mac noticed about a photo. It only ever suggests; a mark is always the photographer's.
public struct PhotoCheck: Codable, Equatable, Sendable {
    public struct Face: Codable, Equatable, Sendable {
        public var area: PhotoFacts.Area
        /// How far the eyes are open: about 0.3 is open, below 0.15 is mostly shut. Nil if the eyes could not be found.
        public var eyes: Double?
        /// Nil if there is too little detail to judge.
        public var sharpness: Double?
        /// How far the head is turned, in degrees: to the left of the picture below zero, to the right above. Nil if unknown.
        public var turn: Double?
        /// How well the face is caught by the Mac's own measure, from 0 to 1. It compares photos of one person, not people.
        public var quality: Double?
        /// The width of the mouth for the distance of the eyes, which grows with a smile.
        public var smile: Double?

        public init(area: PhotoFacts.Area, eyes: Double?, sharpness: Double?, turn: Double? = nil, quality: Double? = nil, smile: Double? = nil) {
            (self.area, self.eyes, self.sharpness, self.turn, self.quality, self.smile) = (area, eyes, sharpness, turn, quality, smile)
        }

        public var hasClosedEyes: Bool { eyes.map { $0 < PhotoCheck.shutEyes(smile: smile) } ?? false }
        /// Nil if the mouth could not be found.
        public var isSmiling: Bool? { smile.map { $0 > 0.9 } }
    }

    /// Below this the eyes count as shut. The wider the smile, the narrower are eyes that are open, down to 0.12 when laughing.
    static func shutEyes(smile: Double?) -> Double { 0.145 - 0.035 * min(max(((smile ?? 0) - 0.9) / 0.15, 0), 1) }

    /// Main people first.
    public var faces: [Face]
    /// How crisp the subject is: the faces, or else where the camera focused, or else the crispest part.
    /// Nil if there is too little detail to judge, as on a white dress.
    public var sharpness: Double?
    /// How crisp the crispest part of the photo is. Nil if the whole photo shows too little.
    public var sharpest: Double?
    /// The part of the subject with no detail left in the light areas, from 0 to 1.
    public var burnt: Double
    /// The mood of the light, for learning what the photographer likes.
    public var tone: Tone?
    /// How pleasing the Mac finds the picture, from -1 to 1. Nil before macOS 15.
    public var look: Double?

    /// All from 0 to 1. Warmth is above a half for a warm photo.
    public struct Tone: Codable, Equatable, Sendable {
        public var brightness, contrast, warmth: Double

        public init(brightness: Double, contrast: Double, warmth: Double) { (self.brightness, self.contrast, self.warmth) = (brightness, contrast, warmth) }
    }

    public init(faces: [Face] = [], sharpness: Double?, sharpest: Double?, burnt: Double = 0, tone: Tone? = nil, look: Double? = nil) {
        (self.faces, self.sharpness, self.sharpest, self.burnt, self.tone, self.look) = (faces, sharpness, sharpest, burnt, tone, look)
    }

    public enum Remark: String, Codable, CaseIterable, Sendable {
        case closedEyes = "Eyes closed"
        case focusElsewhere = "Focus may be elsewhere"
        case softer = "Softer than its group"
        case soft = "Looks soft"
        case burnt = "Subject has no detail in the highlights"
    }

    /// - Parameter best: how crisp the crispest photo of the same group is, if there is a group.
    public func remarks(comparedTo best: Double? = nil) -> [Remark] {
        var remarks: [Remark] = []
        if faces.contains(where: \.hasClosedEyes) { remarks.append(.closedEyes) }
        let isBestSharp = best.map { $0 > Self.clearlySharp } ?? false
        if let sharpest {
            if let best, let sharpness, isBestSharp, sharpness < best * 0.55 {
                remarks.append(.softer)
            } else if let sharpness, sharpest > Self.clearlySharp, sharpness < sharpest * 0.25 {
                remarks.append(.focusElsewhere)
            } else if sharpest < Self.soft {
                remarks.append(.soft)
            }
        } else if isBestSharp {
            // The others show the same thing with detail, so here it is lost in the blur.
            remarks.append(.softer)
        }
        if burnt > 0.12 { remarks.append(.burnt) }
        return remarks
    }

    /// "Sharp, eyes open"
    /// - Parameter isSofter: whether another photo of the group shows this face sharper.
    public func words(for face: Face, isSofter: Bool = false) -> String {
        if face.hasClosedEyes { return loc("Eyes closed") }
        if isSofter { return Remark.softer.rawValue }
        guard let sharpest, let sharpness = face.sharpness else { return face.eyes == nil ? loc("Face") : loc("Eyes open") }
        if sharpest < Self.soft || sharpest > Self.clearlySharp && sharpness < sharpest * 0.25 { return loc("Soft") }
        return face.eyes == nil ? loc("Sharp") : loc("Sharp, eyes open")
    }

    static let clearlySharp = 12.0
    static let soft = 3.0

    /// The place of the best photo of a group, or nil if none stands out as better to look at first.
    public static func best(of group: [PhotoCheck?]) -> Int? {
        let ready = group.enumerated().compactMap { index, check in check.map { (index, $0) } }
        guard ready.count == group.count, ready.count > 1, ready.contains(where: { $0.1.sharpness != nil }) else { return nil }
        // Open eyes come before focus: a sharp blink is still a blink.
        func score(_ check: PhotoCheck) -> Double {
            let shut = check.faces.isEmpty ? 0 : Double(check.faces.filter(\.hasClosedEyes).count) / Double(check.faces.count)
            return (check.sharpness ?? 0) * (1 - 0.8 * shut) * (1 - min(check.burnt, 0.5))
        }
        return ready.max { score($0.1) < score($1.1) }?.0
    }
}

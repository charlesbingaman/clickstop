import Foundation

/// Exposure, white balance and crop in the words of Lightroom's Develop module.
public struct LightroomLook: Equatable, Sendable {
    public enum Balance: Equatable, Sendable {
        case asShot
        /// Of a RAW: temperature and tint.
        case kelvin(Double, Double)
        /// Of a JPEG, from where it is: from -100 to 100 each.
        case relative(Double, Double)
    }

    /// The edges in parts of the photo, from its left and top.
    public struct Crop: Equatable, Sendable {
        public var left, top, right, bottom: Double

        public init(left: Double, top: Double, right: Double, bottom: Double) { (self.left, self.top, self.right, self.bottom) = (left, top, right, bottom) }

        /// Lightroom counts on the photo as the sensor saw it.
        /// - Parameter orientation: the number that Exif uses for how the photo is turned to be upright.
        public func onSensor(_ orientation: Int) -> Crop {
            switch orientation {
            case 2: Crop(left: 1 - right, top: top, right: 1 - left, bottom: bottom)
            case 3: Crop(left: 1 - right, top: 1 - bottom, right: 1 - left, bottom: 1 - top)
            case 4: Crop(left: left, top: 1 - bottom, right: right, bottom: 1 - top)
            case 5: Crop(left: top, top: left, right: bottom, bottom: right)
            case 6: Crop(left: top, top: 1 - right, right: bottom, bottom: 1 - left)
            case 7: Crop(left: 1 - bottom, top: 1 - right, right: 1 - top, bottom: 1 - left)
            case 8: Crop(left: 1 - bottom, top: left, right: 1 - top, bottom: right)
            default: self
            }
        }
    }

    public var exposure: Double
    public var balance: Balance
    /// On the sensor. Nil for all of the photo.
    public var crop: Crop?

    public init(exposure: Double, balance: Balance, crop: Crop?) { (self.exposure, self.balance, self.crop) = (exposure, balance, crop) }

    var note: String {
        func number(_ value: Double) -> String { String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), value) }
        var note = "look=yes\nexposure=\(number(exposure))\n"
        switch balance {
        case .asShot: break
        case .kelvin(let kelvin, let tint): note += "kelvin=\(number(kelvin))\ntint=\(number(tint))\n"
        case .relative(let warmth, let tint): note += "warmth=\(number(warmth))\ntint=\(number(tint))\n"
        }
        if let crop { note += "left=\(number(crop.left))\ntop=\(number(crop.top))\nright=\(number(crop.right))\nbottom=\(number(crop.bottom))\n" }
        return note
    }
}

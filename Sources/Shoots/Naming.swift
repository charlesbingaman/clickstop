import Foundation
import Words

/// Something a name can be made of, which is filled in for each photo.
public enum NameToken: String, CaseIterable, Sendable {
    case shoot, set, date, year, month, day, time, hours, minutes, seconds, camera, number, file, counter, iso, shutter, aperture

    public var title: String { loc(key: english) }

    private var english: String {
        switch self {
        case .shoot: "Shoot Name"
        case .set: "Set"
        case .date: "Date"
        case .year: "Year"
        case .month: "Month"
        case .day: "Day"
        case .time: "Time"
        case .hours: "Hours"
        case .minutes: "Minutes"
        case .seconds: "Seconds"
        case .camera: "Camera"
        case .number: "Camera Number"
        case .file: "Camera File Name"
        case .counter: "Counter"
        case .iso: "ISO"
        case .shutter: "Shutter Speed"
        case .aperture: "Aperture"
        }
    }

    /// As it is written in a pattern: "{shoot}".
    public var text: String { "{\(rawValue)}" }

    /// Known only once the photo itself can be read. The camera's dials may have moved on by then.
    var isInPhoto: Bool { [.time, .hours, .minutes, .seconds, .camera, .iso, .shutter, .aperture].contains(self) }

    /// What a folder can be named after. It is made before the first photo, and always starts with the date.
    public static let forFolders: [NameToken] = [.shoot, .year, .month, .day, .time, .hours, .minutes, .seconds, .camera]
}

/// How a name is put together, such as "{date}_{shoot}_{number}".
public struct NamePattern: Equatable, Sendable {
    public enum Piece: Equatable, Sendable { case text(String), token(NameToken) }

    public var text: String

    public init(_ text: String) { self.text = text }

    public var pieces: [Piece] {
        var pieces: [Piece] = [], plain = "", rest = text[...]
        while let character = rest.first {
            if character == "{", let end = rest.firstIndex(of: "}"), let token = NameToken(rawValue: String(rest[rest.index(after: rest.startIndex)..<end])) {
                if !plain.isEmpty { pieces.append(.text(plain)) }
                plain = ""
                pieces.append(.token(token))
                rest = rest[rest.index(after: end)...]
            } else {
                plain.append(character)
                rest.removeFirst()
            }
        }
        return plain.isEmpty ? pieces : pieces + [.text(plain)]
    }

    public var tokens: [NameToken] { pieces.compactMap { if case .token(let token) = $0 { token } else { nil } } }
    public func contains(_ token: NameToken) -> Bool { tokens.contains(token) }
    /// Whether photos get different names by themselves. Otherwise they are told apart by "-2", "-3" and so on.
    public var tellsPhotosApart: Bool { [.number, .file, .counter].contains(where: contains) }

    /// Fills the tokens in. One that is empty takes a separator beside it along, so that none is left over.
    func filled(_ value: (NameToken) -> String) -> String {
        func isSeparator(_ character: Character) -> Bool { " _-.,".contains(character) }
        var name = "", separator = "", isAfterEmpty = false
        for piece in pieces {
            switch piece {
            case .token(let token):
                let word = Shoot.folderName(value(token))
                isAfterEmpty = word.isEmpty
                if word.isEmpty { continue }
                name += separator + word
                separator = ""
            case .text(let text):
                var part = text[...]
                if isAfterEmpty, name.isEmpty || !separator.isEmpty { part = part.drop(while: isSeparator) }
                isAfterEmpty = false
                if part.isEmpty { continue }
                if part.allSatisfy(isSeparator) {
                    separator += part
                } else {
                    name += separator + part
                    separator = ""
                }
            }
        }
        return Shoot.folderName(isAfterEmpty ? name : name + separator, longest: 200)
    }
}

extension NamePattern: Codable {
    public init(from decoder: any Decoder) throws { text = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// How folders and files are named, for photos taken with the app and for imported ones alike.
public struct Naming: Codable, Equatable, Sendable {
    /// Photos "2026.12.24_Pears_0156" in a folder "2026.12.24 Pears".
    public static let standard = Naming()

    public var file = NamePattern("{date}_{shoot}_{number}")
    /// What follows the date in the name of a shoot's folder.
    public var folder = NamePattern("{shoot}")
    public var counterStart = 1
    public var counterDigits = 4
    /// Whether each shoot begins again at the start.
    public var restartsInEachShoot = false

    public init() {}

    func counterText(_ count: Int) -> String {
        let digits = String(count)
        return String(repeating: "0", count: max(0, counterDigits - digits.count)) + digits
    }
}

/// What a photo says about itself that can be part of its name.
public struct NameDetails: Equatable, Sendable {
    /// By the camera's own clock, read as if it were UTC.
    public var taken: Date?
    public var camera: String?
    public var iso: Int?
    /// Seconds.
    public var shutter: Double?
    public var aperture: Double?

    public init(taken: Date? = nil, camera: String? = nil, iso: Int? = nil, shutter: Double? = nil, aperture: Double? = nil) {
        (self.taken, self.camera, self.iso, self.shutter, self.aperture) = (taken, camera, iso, shutter, aperture)
    }

    /// Without characters that a file name cannot have: "1-250s" for 1/250 s, and "14.30.05" for the time.
    func text(_ token: NameToken) -> String {
        func clock(_ parts: Calendar.Component...) -> String {
            guard let taken else { return "" }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return parts.map { String(format: "%02d", calendar.component($0, from: taken)) }.joined(separator: ".")
        }
        func short(_ value: Double) -> String {
            let tenths = (value * 10).rounded() / 10
            return tenths == tenths.rounded() ? "\(Int(tenths))" : "\(tenths)"
        }
        switch token {
        case .time: return clock(.hour, .minute, .second)
        case .hours: return clock(.hour)
        case .minutes: return clock(.minute)
        case .seconds: return clock(.second)
        case .camera:
            let name = camera ?? ""
            return name.hasPrefix("Canon ") ? String(name.dropFirst(6)) : name
        case .iso: return iso.map { "ISO\($0)" } ?? ""
        case .shutter:
            guard let shutter, shutter > 0 else { return "" }
            return shutter < 0.3 ? "1-\(Int((1 / shutter).rounded()))s" : "\(short(shutter))s"
        case .aperture: return aperture.map { "f\(short($0))" } ?? ""
        default: return ""
        }
    }
}

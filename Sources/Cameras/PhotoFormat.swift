import Foundation
import Words

/// The two files of a photo, chosen apart from each other: "cRAW" beside "Large Fine".
public struct PhotoFormat: Sendable, Equatable {
    public let raw: String?
    public let jpeg: String?

    /// - Parameter value: a value of the quality setting, such as "RAW + Large Fine" or "Large Fine JPEG".
    public init(_ value: SettingValue) {
        let files = value.name.components(separatedBy: " + ")
        raw = files.first { $0.hasSuffix("RAW") }
        jpeg = files.first { !$0.hasSuffix("RAW") }.map { $0.hasSuffix(" JPEG") ? String($0.dropLast(5)) : $0 }
    }

    /// Short enough for a small button.
    public var name: String { [raw, jpeg.map { raw == nil ? "\(loc(key: $0)) JPEG" : loc(key: $0) }].compactMap { $0 }.joined(separator: " + ") }

    /// As on the camera's own screen: "RAW + L Fine", "S1 Fine JPEG".
    public var shortName: String {
        let size = jpeg.map { jpeg in
            let isNormal = jpeg.hasSuffix(" Normal"), isFine = jpeg.hasSuffix(" Fine")
            let short = jpeg.replacingOccurrences(of: " Normal", with: "").replacingOccurrences(of: " Fine", with: "")
                .replacingOccurrences(of: "Large", with: "L").replacingOccurrences(of: "Medium", with: "M").replacingOccurrences(of: "Small", with: "S").replacingOccurrences(of: "S ", with: "S")
            return short + (isNormal ? " \(loc("Normal"))" : isFine ? " \(loc("Fine"))" : "")
        }
        return [raw, size.map { raw == nil ? "\($0) JPEG" : $0 }].compactMap { $0 }.joined(separator: " + ")
    }

    /// The kinds of RAW among the values that a camera offers, in its order.
    public static func raws(in values: [SettingValue]) -> [String] { unique(values.compactMap { PhotoFormat($0).raw }) }
    public static func jpegs(in values: [SettingValue]) -> [String] { unique(values.compactMap { PhotoFormat($0).jpeg }) }

    private static func unique(_ names: [String]) -> [String] {
        names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// The value with another RAW. A photo needs at least one file, so without both the first JPEG comes on.
    /// Where a camera lacks the pair, the size of the JPEG gives way.
    public func with(raw: String?, in values: [SettingValue]) -> SettingValue? {
        Self.find(raw, jpeg, in: values) ?? (raw == nil ? Self.find(nil, Self.jpegs(in: values).first, in: values) : Self.pairs(raw, in: values).first ?? Self.find(raw, nil, in: values))
    }

    /// The value with another JPEG. Nil where the camera has it only without a RAW, which must never go off unnoticed.
    public func with(jpeg: String?, in values: [SettingValue]) -> SettingValue? {
        Self.find(raw, jpeg, in: values) ?? (raw == nil && jpeg == nil ? Self.find(Self.raws(in: values).first, nil, in: values) : nil)
    }

    private static func pairs(_ raw: String?, in values: [SettingValue]) -> [SettingValue] {
        values.filter { PhotoFormat($0).raw == raw && PhotoFormat($0).jpeg != nil }
    }

    private static func find(_ raw: String?, _ jpeg: String?, in values: [SettingValue]) -> SettingValue? {
        values.first { value in
            let format = PhotoFormat(value)
            return format.raw == raw && format.jpeg == jpeg
        }
    }
}

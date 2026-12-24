import Foundation

/// Where the photo strip and the camera controls sit around the live view.
public enum PanelLayout: String, Codable, CaseIterable, Sendable {
    case photosLeft, photosRight, controlsLeft, controlsRight

    /// True when the controls run along the bottom and the photos down one side.
    public var controlsBelow: Bool { self == .photosLeft || self == .photosRight }

    public var title: String {
        switch self {
        case .photosLeft: return "Photos Left, Controls Below"
        case .photosRight: return "Photos Right, Controls Below"
        case .controlsLeft: return "Controls Left, Photos Below"
        case .controlsRight: return "Controls Right, Photos Below"
        }
    }
}

/// The size of the two panels around the live view, in points across.
public struct PanelSizes: Codable, Equatable, Sendable {
    public enum Panel: Sendable { case photos, controls }

    /// Nil means the default for the layout.
    private var photos: Double?
    private var controls: Double?

    public init() {}

    public static func range(_ panel: Panel, in layout: PanelLayout) -> ClosedRange<Double> {
        switch (panel, layout.controlsBelow) {
        case (.photos, true): return 104...420
        case (.photos, false): return 92...260
        case (.controls, true): return 152...280
        case (.controls, false): return 264...440
        }
    }

    public static func standard(_ panel: Panel, in layout: PanelLayout) -> Double {
        switch (panel, layout.controlsBelow) {
        case (.photos, true): return 148
        case (.photos, false): return 128
        case (.controls, true): return 160
        case (.controls, false): return 296
        }
    }

    public func size(_ panel: Panel, in layout: PanelLayout) -> Double {
        let chosen = panel == .photos ? photos : controls
        let range = Self.range(panel, in: layout)
        return min(max(chosen ?? Self.standard(panel, in: layout), range.lowerBound), range.upperBound)
    }

    /// Pass nil to go back to the default size.
    public mutating func set(_ panel: Panel, to size: Double?, in layout: PanelLayout) {
        let range = Self.range(panel, in: layout)
        let limited = size.map { min(max($0, range.lowerBound), range.upperBound) }
        if panel == .photos { photos = limited } else { controls = limited }
    }
}

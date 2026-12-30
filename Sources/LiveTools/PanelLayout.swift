import Foundation
import Words

/// Where the photo strip and the camera controls sit around the live view. The names are in people's settings.
public enum PanelLayout: String, Codable, CaseIterable, Sendable {
    case photosLeft, photosRight, controlsLeft, controlsRight
    /// With a panel at each side and nothing above or below the live view, which leaves the most room for an upright picture.
    case sidesControlsRight, sidesControlsLeft

    public enum Side: Sendable { case left, right, bottom }

    public var photos: Side {
        switch self {
        case .photosLeft, .sidesControlsRight: .left
        case .photosRight, .sidesControlsLeft: .right
        case .controlsLeft, .controlsRight: .bottom
        }
    }

    public var controls: Side {
        switch self {
        case .controlsLeft, .sidesControlsLeft: .left
        case .controlsRight, .sidesControlsRight: .right
        case .photosLeft, .photosRight: .bottom
        }
    }

    public var title: String {
        switch self {
        case .photosLeft: loc("Photos Left, Controls Below")
        case .photosRight: loc("Photos Right, Controls Below")
        case .controlsLeft: loc("Controls Left, Photos Below")
        case .controlsRight: loc("Controls Right, Photos Below")
        case .sidesControlsRight: loc("Photos Left, Controls Right")
        case .sidesControlsLeft: loc("Controls Left, Photos Right")
        }
    }

    /// For an upright picture: nothing below it, and what is at a side already stays there.
    public var upright: PanelLayout {
        switch self {
        case .photosLeft, .controlsRight, .sidesControlsRight: .sidesControlsRight
        case .photosRight, .controlsLeft, .sidesControlsLeft: .sidesControlsLeft
        }
    }
}

/// The size of the two panels around the live view and around a large photo, in points across. A strip's height makes no sense as a column's width, so
/// each panel has one for below and one for the side.
public struct PanelSizes: Codable, Equatable, Sendable {
    public enum Panel: Sendable, CaseIterable { case photos, controls }

    /// Nil means the standard.
    private var photosAside: Double?
    private var photosBelow: Double?
    private var controlsAside: Double?
    private var controlsBelow: Double?
    /// From when there was one size for each panel, which belonged to the layout of that time.
    private var photos: Double?
    private var controls: Double?

    public init() {}

    public static func range(_ panel: Panel, in layout: PanelLayout) -> ClosedRange<Double> {
        switch panel {
        case .photos: layout.photos == .bottom ? 92...260 : 104...420
        case .controls: layout.controls == .bottom ? 152...280 : 264...440
        }
    }

    public static func standard(_ panel: Panel, in layout: PanelLayout) -> Double {
        switch panel {
        case .photos: layout.photos == .bottom ? 128 : 148
        case .controls: layout.controls == .bottom ? 160 : 296
        }
    }

    private static func place(_ panel: Panel, in layout: PanelLayout) -> WritableKeyPath<PanelSizes, Double?> {
        switch panel {
        case .photos: layout.photos == .bottom ? \.photosBelow : \.photosAside
        case .controls: layout.controls == .bottom ? \.controlsBelow : \.controlsAside
        }
    }

    public func size(_ panel: Panel, in layout: PanelLayout) -> Double {
        let range = Self.range(panel, in: layout)
        return min(max(self[keyPath: Self.place(panel, in: layout)] ?? Self.standard(panel, in: layout), range.lowerBound), range.upperBound)
    }

    /// Pass nil to go back to the default size.
    public mutating func set(_ panel: Panel, to size: Double?, in layout: PanelLayout) {
        let range = Self.range(panel, in: layout)
        self[keyPath: Self.place(panel, in: layout)] = size.map { min(max($0, range.lowerBound), range.upperBound) }
    }

    /// Takes over what an older version of the app saved.
    public mutating func update(for layout: PanelLayout) {
        if let photos { set(.photos, to: photos, in: layout) }
        if let controls { set(.controls, to: controls, in: layout) }
        (photos, controls) = (nil, nil)
    }
}

/// Where everything is in the window. The controls reach from edge to edge, and the photos along what is left of the picture.
public struct PanelFrames: Equatable, Sendable {
    public private(set) var picture: CGRect
    public private(set) var photos = CGRect.zero
    public private(set) var controls = CGRect.zero
    /// The bars between a panel and the live view.
    public private(set) var photosEdge = CGRect.zero
    public private(set) var controlsEdge = CGRect.zero

    /// However large the panels are, the picture keeps this much.
    static let least = 240.0

    /// - Parameter hasControls: off while the column beside a photo is closed.
    public init(_ layout: PanelLayout, _ sizes: PanelSizes, hasControls: Bool = true, in area: CGRect, gap: Double) {
        picture = area
        // In a narrow window the photos give way first.
        if hasControls { (controls, controlsEdge) = cut(layout.controls, sizes.size(.controls, in: layout), gap) }
        (photos, photosEdge) = cut(layout.photos, sizes.size(.photos, in: layout), gap)
    }

    private mutating func cut(_ side: PanelLayout.Side, _ wanted: Double, _ gap: Double) -> (panel: CGRect, edge: CGRect) {
        let size = min(wanted, max((side == .bottom ? picture.height : picture.width) - gap - Self.least, 0))
        let (edge, amount): (CGRectEdge, Double) = switch side { case .left: (.minXEdge, size); case .right: (.maxXEdge, size); case .bottom: (.maxYEdge, size) }
        let (panel, rest) = picture.divided(atDistance: amount, from: edge)
        let (bar, left) = rest.divided(atDistance: gap, from: edge)
        picture = left
        return (panel, bar)
    }
}

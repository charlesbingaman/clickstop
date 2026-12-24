import Foundation

/// What lies over the edges of a photo's view. A whole photo keeps clear of it, and one that is enlarged goes below it.
public struct ClearRoom: Equatable, Sendable {
    public var top: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0

    public init(top: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        (self.top, self.bottom, self.right) = (top, bottom, right)
    }

    /// Where a photo of this shape lies, as large as it can be. It moves aside only as far as it has to, and where there is
    /// room on both sides it stays in the middle.
    public func place(_ shape: CGSize, in view: CGSize) -> CGRect {
        guard shape.width > 0, shape.height > 0 else { return CGRect(origin: .zero, size: view) }
        let scale = min(max(view.width - right, 1) / shape.width, max(view.height - top - bottom, 1) / shape.height)
        let width = shape.width * scale, height = shape.height * scale
        return CGRect(x: min((view.width - width) / 2, max(view.width - right - width, 0)), y: top + (view.height - top - bottom - height) / 2, width: width, height: height)
    }
}

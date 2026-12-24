import SwiftUI

/// The mark: a notched ring with the ball resting in its top notch.
/// Below 24 points use the app icon instead.
struct ClickstopMark: View {
    var ring = Theme.accent
    var ball = Theme.ink

    var body: some View {
        ZStack {
            RingShape().fill(ring, style: FillStyle(eoFill: true))
            BallShape().fill(ball)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Clickstop")
    }
}

/// Drawn on a 100 by 100 square.
private struct RingShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 23, y: 30.7))
        path.addCurve(to: CGPoint(x: 32.37, y: 31.74), control1: CGPoint(x: 25.39, y: 33.42), control2: CGPoint(x: 29.45, y: 33.87))
        path.addCurve(to: CGPoint(x: 34.28, y: 22.51), control1: CGPoint(x: 35.3, y: 29.62), control2: CGPoint(x: 36.12, y: 25.62))
        path.addCurve(to: CGPoint(x: 43.03, y: 19.66), control1: CGPoint(x: 37.07, y: 21.2), control2: CGPoint(x: 40.01, y: 20.24))
        path.addCurve(to: CGPoint(x: 50, y: 26.01), control1: CGPoint(x: 43.36, y: 23.26), control2: CGPoint(x: 46.38, y: 26.01))
        path.addCurve(to: CGPoint(x: 56.97, y: 19.66), control1: CGPoint(x: 53.62, y: 26.01), control2: CGPoint(x: 56.64, y: 23.26))
        path.addCurve(to: CGPoint(x: 65.72, y: 22.51), control1: CGPoint(x: 59.99, y: 20.24), control2: CGPoint(x: 62.93, y: 21.2))
        path.addCurve(to: CGPoint(x: 67.63, y: 31.74), control1: CGPoint(x: 63.88, y: 25.62), control2: CGPoint(x: 64.7, y: 29.62))
        path.addCurve(to: CGPoint(x: 77, y: 30.7), control1: CGPoint(x: 70.55, y: 33.87), control2: CGPoint(x: 74.61, y: 33.42))
        path.addCurve(to: CGPoint(x: 75.88, y: 82.44), control1: CGPoint(x: 90.76, y: 45.38), control2: CGPoint(x: 90.26, y: 68.37))
        path.addCurve(to: CGPoint(x: 24.12, y: 82.44), control1: CGPoint(x: 61.5, y: 96.52), control2: CGPoint(x: 38.5, y: 96.52))
        path.addCurve(to: CGPoint(x: 23, y: 30.7), control1: CGPoint(x: 9.74, y: 68.37), control2: CGPoint(x: 9.24, y: 45.38))
        path.closeSubpath()
        path.move(to: CGPoint(x: 30, y: 56))
        path.addCurve(to: CGPoint(x: 50, y: 76), control1: CGPoint(x: 30, y: 67.05), control2: CGPoint(x: 38.95, y: 76))
        path.addCurve(to: CGPoint(x: 70, y: 56), control1: CGPoint(x: 61.05, y: 76), control2: CGPoint(x: 70, y: 67.05))
        path.addCurve(to: CGPoint(x: 50, y: 36), control1: CGPoint(x: 70, y: 44.95), control2: CGPoint(x: 61.05, y: 36))
        path.addCurve(to: CGPoint(x: 30, y: 56), control1: CGPoint(x: 38.95, y: 36), control2: CGPoint(x: 30, y: 44.95))
        path.closeSubpath()
        return path.fitted(from: CGSize(width: 100, height: 100), to: rect)
    }
}

private struct BallShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: CGRect(x: 44.4, y: 12.8, width: 11.2, height: 11.2))
            .fitted(from: CGSize(width: 100, height: 100), to: rect)
    }
}

private extension Path {
    func fitted(from size: CGSize, to rect: CGRect) -> Path {
        applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / size.width, y: rect.height / size.height))
    }
}

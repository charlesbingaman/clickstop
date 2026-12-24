import Foundation
import Testing
@testable import LiveTools

struct GuideLineTests {
    private let size = CGSize(width: 900, height: 600)

    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

    @Test func anglesAndEdges() {
        #expect(near(GuideLine.vertical(at: 0.3).angle(in: size), 90))
        #expect(near(GuideLine(from: CGPoint(x: 0.3, y: 0.8), to: CGPoint(x: 0.3, y: 0.2)).angle(in: size), 90))
        #expect(near(GuideLine.horizontal(at: 0.3).angle(in: size), 0))
        let rising = GuideLine(from: CGPoint(x: 0.2, y: 0.8), to: CGPoint(x: 0.4, y: 0.5))
        #expect(near(rising.angle(in: size), 45))
        let (a, b) = rising.edges(in: size)
        #expect(near(a.y, 600) && near(a.x, 60) && near(b.y, 0) && near(b.x, 660))
        let (top, bottom) = GuideLine.vertical(at: 0.5).edges(in: size)
        #expect(near(top.y, 0) && near(bottom.y, 600) && near(top.x, 450) && near(bottom.x, 450))
    }

    @Test func turning() {
        var line = GuideLine.vertical(at: 0.5)
        for _ in 0..<10 { line = line.turned(by: 0.1, in: size) }
        #expect(near(line.angle(in: size), -89))
        #expect(near(GuideLine.horizontal(at: 0.5).turned(by: 30, in: size).angle(in: size), 30))
        // Close to an edge the handles come closer, and stay in the picture.
        let edge = GuideLine.vertical(at: 0.05).turned(by: 90, in: size)
        #expect(edge.start.x >= 0 && edge.end.x >= 0 && near(edge.angle(in: size), 0))
    }

    @Test func dragging() {
        let line = GuideLine.vertical(at: 0.5)
        let moved = line.dragged(.whole, x: 2, y: 0.1, in: size)
        #expect(near(moved.start.x, 1) && near(moved.start.y, 0.3) && near(moved.angle(in: size), 90))
        let leaning = line.dragged(.end, x: 0.1, y: 0, in: size)
        #expect(leaning.start == line.start && near(leaning.end.x, 0.6) && leaning.id == line.id)
        // Almost upright becomes upright, and the handles cannot meet.
        #expect(near(leaning.dragged(.end, x: -0.099, y: 0, in: size).angle(in: size), 90))
        #expect(line.dragged(.start, x: 0, y: 0.6, in: size) == line)
    }

    @Test func takingHold() {
        let line = GuideLine.vertical(at: 0.5)
        #expect(line.part(near: CGPoint(x: 455, y: 125), in: size)?.part == .start)
        #expect(line.part(near: CGPoint(x: 455, y: 478), in: size)?.part == .end)
        #expect(line.part(near: CGPoint(x: 465, y: 10), in: size)?.part == .whole)
        #expect(line.part(near: CGPoint(x: 500, y: 300), in: size) == nil)
        #expect(line.copy().id != line.id && near(GuideLine.vertical(at: 0.98).copy().start.x, 0.93))
    }
}

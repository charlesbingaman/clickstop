import Foundation
import Testing
@testable import Merging

/// Pictures with fine detail everywhere, made from numbers, so it is known what has to come out.
private enum Scene {
    static let width = 720, height = 480

    /// From 0 to 1, with shapes of many sizes. The same place always gives the same.
    static func level(_ x: Double, _ y: Double, seed: Double = 0) -> Double {
        var sum = 0.0, weight = 0.0
        for (size, part) in [(90.0, 1.0), (37, 0.8), (15, 0.7), (6, 0.6), (2.6, 0.6)] {
            sum += part * noise(x / size + seed * 17, y / size + seed * 31)
            weight += part
        }
        return min(max((sum / weight - 0.5) * 2 + 0.5, 0), 1)
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        func value(_ x: Double, _ y: Double) -> Double {
            let number = sin(x * 127.1 + y * 311.7) * 43758.5453
            return number - number.rounded(.down)
        }
        let (left, top) = (x.rounded(.down), y.rounded(.down)), (a, b) = (x - left, y - top)
        let (u, v) = (a * a * (3 - 2 * a), b * b * (3 - 2 * b))
        return (value(left, top) * (1 - u) + value(left + 1, top) * u) * (1 - v) + (value(left, top + 1) * (1 - u) + value(left + 1, top + 1) * u) * v
    }

    static func sheet(_ level: (Int, Int) -> Double) -> Sheet {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let value = UInt8((min(max(level(x, y), 0), 1) * 255).rounded()), i = (y * width + x) * 4
                (bytes[i], bytes[i + 1], bytes[i + 2]) = (value, value, value)
            }
        }
        return bytes.withUnsafeBytes { Sheet($0.baseAddress!, width: width, height: height, rowBytes: width * 4, isBlueFirst: false) }
    }

    /// As seen by a camera that moved.
    static func seen(_ move: Move, seed: Double = 0) -> [Double] {
        var levels = [Double](repeating: 0, count: width * height)
        let long = Double(width), middle = (Double(width - 1) / 2, Double(height - 1) / 2), size = move.scale * move.scale
        for y in 0..<height {
            for x in 0..<width {
                // Back from the moved photo to the first one.
                let px = (Double(x) - middle.0) / long - move.x, py = (Double(y) - middle.1) / long - move.y
                let fx = (move.across * px + move.down * py) / size, fy = (move.across * py - move.down * px) / size
                levels[y * width + x] = level(fx * long + middle.0, fy * long + middle.1, seed: seed)
            }
        }
        return levels
    }

    /// Soft by so many pixels: the mean of a few around, three times over, is close to what a lens does.
    static func soft(_ levels: [Double], _ blur: Double) -> [Double] {
        guard blur > 0.05 else { return levels }
        // A mean over 2r + 1 pixels, where r may lie between two whole numbers.
        let reach = ((4 * blur * blur + 1).squareRoot() - 1) / 2, whole = Int(reach), part = reach - Double(whole), all = 2 * reach + 1
        var result = levels
        func pass(_ count: Int, _ step: Int, _ start: Int) {
            let line = (0..<count).map { result[start + $0 * step] }
            func at(_ i: Int) -> Double { line[min(max(i, 0), count - 1)] }
            var sum = (-whole...whole).reduce(0) { $0 + at($1) }
            for i in 0..<count {
                result[start + i * step] = (sum + part * (at(i - whole - 1) + at(i + whole + 1))) / all
                sum += at(i + whole + 1) - at(i - whole)
            }
        }
        for _ in 0..<3 {
            for y in 0..<height { pass(width, 1, y * width) }
            for x in 0..<width { pass(height, width, x) }
        }
        return result
    }

    private static let still = softened(Move())
    private static func softened(_ move: Move) -> [[Double]] {
        let sharp = seen(move)
        return (0...16).map { soft(sharp, Double($0) * 0.5) }
    }

    static func brightness(_ sheet: Sheet, _ x: Int, _ y: Int) -> Double { Double(sheet.pixels[y * width + x].x) }

    static func mean(_ sheet: Sheet, column: Int, rows: Range<Int>) -> Double {
        var sum = 0.0
        for y in rows { sum += brightness(sheet, column, y) }
        return sum / Double(rows.count)
    }

    /// Focused at one column: the subject is a wall seen at an angle, sharp there and softer to both sides.
    static func focused(at column: Double, falloff: Double, move: Move = Move()) -> Sheet {
        let steps = move == Move() ? still : softened(move)
        return sheet { x, y in
            let blur = min(abs(Double(x) - column) / Double(width) * falloff, 7.9) * 2, low = Int(blur), part = blur - Double(low), i = y * width + x
            return steps[low][i] * (1 - part) + steps[low + 1][i] * part
        }
    }

    /// The usual step from one pixel to the next.
    static func detail(_ sheet: Sheet, _ columns: Range<Int>) -> Double {
        var sum = 0.0
        for y in 40..<height - 40 { for x in columns { sum += abs(brightness(sheet, x + 1, y) - brightness(sheet, x, y)) } }
        return sum / Double(columns.count * (height - 80))
    }
}

@Suite struct FocusStackTests {
    @Test func isSharpThroughout() throws {
        let stack = FocusStack(), sharp = Scene.sheet { Scene.level(Double($0), Double($1)) }
        let photos = (0..<5).map { Scene.focused(at: Double($0) / 4 * Double(Scene.width), falloff: 3) }
        for photo in photos { #expect(stack.add(photo) != nil) }
        let whole = try #require(stack.picture())
        /// The least detail in any part of the picture, beside what the subject has there.
        func least(_ sheet: Sheet) -> Double { stride(from: 40, to: 680, by: 80).map { Scene.detail(sheet, $0..<$0 + 40) / Scene.detail(sharp, $0..<$0 + 40) }.min()! }
        #expect(least(whole) > 0.75, "Down to \(least(whole))")
        #expect(photos.allSatisfy { least($0) < 0.5 })
        let map = try #require(stack.map()), middle = map.height / 2 * map.width
        #expect(map.photo[middle + 1] == 0)
        #expect(map.photo[middle + map.width / 2] == 2)
        #expect(map.photo[middle + map.width - 2] == 4)
    }

    @Test func findsHowTheLensChangedTheSize() throws {
        let stack = FocusStack(), moved = Move(scale: 1.02, degrees: 0.3, x: 0.006, y: -0.004)
        stack.add(Scene.focused(at: 240, falloff: 4))
        let found = try #require(stack.add(Scene.focused(at: 480, falloff: 4, move: moved)))
        #expect(abs(found.scale - 1.02) < 0.0006)
        #expect(abs(found.degrees - 0.3) < 0.03)
        #expect(abs(found.x - 0.006) < 0.0005 && abs(found.y + 0.004) < 0.0005)
    }

    @Test func tellsAGapFromEnoughPhotos() throws {
        func check(_ count: Int) -> FocusStack.Check {
            let stack = FocusStack()
            for i in 0..<count { stack.add(Scene.focused(at: Double(i) / Double(count - 1) * Double(Scene.width), falloff: 14)) }
            return stack.check()
        }
        let few = check(4), many = check(13)
        #expect(few.hasDetail && many.hasDetail)
        #expect(try #require(few.between) < #require(many.between))
        let wanted = try #require(few.wanted, "Four photos leave a gap")
        #expect((6...16).contains(wanted))
        #expect(many.wanted == nil)
    }

    @Test func leavesOutAPhotoOfSomethingElse() {
        let stack = FocusStack()
        stack.add(Scene.focused(at: 200, falloff: 4))
        #expect(stack.add(Scene.sheet { Scene.level(Double($0), Double($1), seed: 5) }) == nil)
        #expect(stack.add(Scene.focused(at: 500, falloff: 4)) != nil)
        #expect(stack.strays == [1])
        #expect(stack.map()?.photo.contains(1) == false)
    }

    @Test func aPlainWallSaysNothing() {
        let stack = FocusStack()
        for _ in 0..<3 { stack.add(Scene.sheet { _, _ in 0.5 }) }
        #expect(!stack.check().hasDetail)
        #expect(stack.check().wanted == nil)
    }
}

@Suite struct BracketTests {
    /// Light from very dark to very bright across the picture, and what a camera makes of it.
    private func photo(stops: Double, move: Move = Move(), passer: Int? = nil, sun: Bool = false) -> Sheet {
        let levels = Scene.seen(move)
        return Scene.sheet { x, y in
            var light = pow(2, Double(x) / Double(Scene.width) * 6 - 5) * (0.4 + levels[y * Scene.width + x])
            if let passer, abs(x - passer) < 30, (120..<360).contains(y) { light = 0.04 }
            if sun, x > 640, y < 100 { light = 4000 }
            return pow(min(light * pow(2, stops), 1), 1 / 2.2)
        }
    }

    @Test func showsLightAndDark() throws {
        let bracket = Bracket()
        for stops in [0.0, -2, 2] { #expect(bracket.add(photo(stops: stops)) != nil) }
        let picture = try #require(bracket.picture()), middle = photo(stops: 0)
        /// How much there is to see in one part.
        func contrast(_ sheet: Sheet, _ columns: Range<Int>) -> Double {
            var values: [Double] = []
            for x in columns { for y in stride(from: 40, to: 440, by: 4) { values.append(Scene.brightness(sheet, x, y)) } }
            let mean = values.reduce(0, +) / Double(values.count)
            var sum = 0.0
            for value in values { sum += (value - mean) * (value - mean) }
            return (sum / Double(values.count)).squareRoot()
        }
        #expect(contrast(picture, 650..<700) > contrast(middle, 650..<700) * 1.5)
        #expect(contrast(picture, 20..<70) > contrast(middle, 20..<70) * 1.2)
        #expect(bracket.check().burnt < 0.01)
        #expect(bracket.check().moved < 0.01)
    }

    /// Hard edges between light and dark, as with branches before the sky, are neither movement nor white.
    @Test(arguments: [Move(), Move(degrees: 0.2, x: 0.004, y: 0.003)]) func edgesAreNotFaults(_ move: Move) {
        func squares(_ stops: Double, _ move: Move) -> Sheet {
            let middle = (Double(Scene.width - 1) / 2, Double(Scene.height - 1) / 2), long = Double(Scene.width)
            return Scene.sheet { x, y in
                let place = move.place(SIMD2(Float((Double(x) - middle.0) / long), Float((Double(y) - middle.1) / long)))
                let across = Int(Double(place.x) * long + middle.0 + 120) / 12, down = Int(Double(place.y) * long + middle.1 + 120) / 12
                let shade = 0.05 + Double((across * 7919 + down * 104_729) % 256) / 256 * 0.35
                return pow(min(shade * (across > 50 ? 9 : 1) * pow(2, stops), 1), 1 / 2.2)
            }
        }
        let bracket = Bracket()
        bracket.add(squares(0, Move()))
        for stops in [-2.0, 2] { #expect(bracket.add(squares(stops, move)) != nil) }
        let check = bracket.check()
        #expect(check.burnt < 0.001 && check.moved < 0.005, "\(check)")
    }

    @Test func holdsHandheldPhotosTogether() throws {
        let bracket = Bracket(), moved = Move(scale: 1, degrees: 0.4, x: 0.012, y: 0.007)
        bracket.add(photo(stops: 0))
        let found = try #require(bracket.add(photo(stops: 2, move: moved)))
        #expect(abs(found.x - 0.012) < 0.001 && abs(found.y - 0.007) < 0.001 && abs(found.degrees - 0.4) < 0.06)
        #expect(bracket.check().moved < 0.02)
    }

    @Test func saysWhereTheLightIsLost() throws {
        let bracket = Bracket()
        for stops in [0.0, -2, 2] { bracket.add(photo(stops: stops, sun: true)) }
        let sun = Double(79 * 100) / Double(Scene.width * Scene.height), burnt = bracket.check().burnt
        #expect(abs(burnt - sun) < sun * 0.15)
        let map = try #require(bracket.map())
        #expect(map.kind[map.width * 5 + map.width - 5] == 1)
    }

    @Test func aPasserByIsThereOnlyOnce() throws {
        let bracket = Bracket()
        bracket.add(photo(stops: 0, passer: 300))
        bracket.add(photo(stops: -1, passer: 420))
        bracket.add(photo(stops: 1, passer: 540))
        #expect(bracket.check().moved > 0.03)
        let picture = try #require(bracket.picture()), alone = photo(stops: 0)
        /// Around the place where the second photo has the passer-by.
        let level = Scene.mean(picture, column: 420, rows: 200..<280), wall = Scene.mean(alone, column: 420, rows: 200..<280)
        #expect(abs(level - wall) < 0.12, "\(level) beside \(wall)")
    }

    @Test func aPhotoTooDarkToTellStaysWhereItsNeighborIs() {
        let bracket = Bracket()
        bracket.add(photo(stops: 0))
        #expect(bracket.add(photo(stops: -22)) != nil)
        #expect(bracket.strays.isEmpty)
    }

    @Test func leavesOutAPhotoOfSomethingElse() {
        let bracket = Bracket()
        bracket.add(photo(stops: 0))
        #expect(bracket.add(Scene.sheet { Scene.level(Double($0), Double($1), seed: 5) }) == nil)
        #expect(bracket.strays == [1])
    }
}

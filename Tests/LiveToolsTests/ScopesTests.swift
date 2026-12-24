import Foundation
import Testing
@testable import LiveTools

@Suite struct ScopesTests {
    typealias Color = (UInt8, UInt8, UInt8)

    /// Measures a picture whose colors come from a rule. Red comes first, as in the live view.
    private func read(_ width: Int, _ height: Int, _ wish: ScopeWish, _ color: (Int, Int) -> Color) -> ScopeReading {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b) = color(x, y), place = (y * width + x) * 4
                (bytes[place], bytes[place + 1], bytes[place + 2]) = (r, g, b)
            }
        }
        return bytes.withUnsafeBufferPointer { ScopeReading(of: PhotoPixels(rgba: $0.baseAddress!, row: width * 4, width: width, height: height), wish) }
    }

    private func wish(_ kind: ScopeKind, _ change: (inout ScopeWish) -> Void = { _ in }) -> ScopeWish {
        var choices = ScopeChoices()
        (choices.kind, choices.zoom) = (kind, 1)
        var wish = ScopeWish(choices)
        change(&wish)
        return wish
    }

    /// The levels that are lit in one column of a drawing.
    private func lit(_ image: ScopeImage, column: Int) -> [Int] {
        (0..<image.height).filter { image.bytes[($0 * image.width + column) * 4 + 3] > 0 }.map { image.height - 1 - $0 }
    }

    // MARK: Letters of the points

    /// Up to four points of nearly the same color, with a different cluster each time.
    @Test func lettersOfClosePointsStayApart() {
        let room = CGRect(x: 0, y: 0, width: 190, height: 190)
        var seed: UInt64 = 7
        func next(_ most: Double) -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return (Double(seed >> 33) / Double(1 << 31) * 2 - 1) * most
        }
        for spread in [0.0, 2, 5, 8, 12, 24] {
            for round in 0..<300 {
                let middle = CGPoint(x: 95 + next(60), y: 95 + next(60))
                let rings = (0..<(2 + round % 3)).map { _ in CGPoint(x: middle.x + next(spread), y: middle.y + next(spread)) }
                let letters = PointLetters.places(of: rings, in: room).map { PointLetters.box($0, PointLetters.letter) }
                for (index, letter) in letters.enumerated() {
                    #expect(room.contains(letter))
                    #expect(letters[..<index].allSatisfy { PointLetters.shared($0, letter) == 0 })
                    #expect(rings.allSatisfy { PointLetters.shared(PointLetters.box($0, PointLetters.ring), letter) == 0 })
                }
            }
        }
    }

    @Test func letterStaysInsideTheChart() {
        let room = CGRect(x: 0, y: 0, width: 190, height: 190)
        #expect(PointLetters.places(of: [CGPoint(x: 50, y: 50)], in: room) == [CGPoint(x: 60.5, y: 44)])
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 190, y: 0), CGPoint(x: 0, y: 190), CGPoint(x: 190, y: 190)] {
            #expect(room.contains(PointLetters.box(PointLetters.places(of: [corner], in: room)[0], PointLetters.letter)))
        }
    }

    // MARK: Waveform and parade

    @Test func waveformShowsLevelsFromLeftToRight() throws {
        let image = try #require(read(512, 64, wish(.waveform) { $0.waveHasColors = false }) { x, _ in x < 256 ? (40, 40, 40) : (200, 200, 200) }.image)
        #expect(image.width == 256 && image.height == 256)
        #expect(lit(image, column: 10) == [40] && lit(image, column: 200) == [200])
    }

    @Test(arguments: [(LiveTurn.none, 40, 200), (.half, 200, 40), (.right, 200, 40), (.left, 40, 200)])
    func waveformFollowsTheTurnedPicture(_ turn: LiveTurn, _ left: Int, _ right: Int) throws {
        // Dark in the first half of the side that runs from left to right once it is turned.
        let image = try #require(read(300, 300, wish(.waveform) { $0.turn = turn; $0.waveHasColors = false }) { x, y in
            (turn.isSideways ? y : x) < 150 ? (40, 40, 40) : (200, 200, 200)
        }.image)
        #expect(lit(image, column: 20) == [left] && lit(image, column: 230) == [right])
    }

    @Test func paradeKeepsTheColorsApart() throws {
        let image = try #require(read(300, 60, wish(.parade)) { _, _ in (180, 120, 60) }.image)
        let step = ScopeReading.paradeColumns + ScopeReading.paradeGap
        #expect(image.width == 3 * ScopeReading.paradeColumns + 2 * ScopeReading.paradeGap)
        #expect(lit(image, column: 5) == [180] && lit(image, column: step + 5) == [120] && lit(image, column: 2 * step + 5) == [60])
        #expect(lit(image, column: ScopeReading.paradeColumns + 2).isEmpty)
    }

    @Test func colorsOfTheWaveformAddUpToWhite() throws {
        let image = try #require(read(300, 60, wish(.waveform)) { _, _ in (128, 128, 128) }.image)
        let place = ((255 - 128) * image.width + 100) * 4
        #expect(image.bytes[place..<place + 4].allSatisfy { $0 > 250 })
    }

    @Test func aFewPixelsAreStillSeen() throws {
        let image = try #require(read(256, 2000, wish(.waveform) { $0.waveHasColors = false }) { x, y in x == 100 && y == 7 ? (255, 255, 255) : (30, 30, 30) }.image)
        #expect(lit(image, column: 100) == [30, 255].reversed().sorted(by: >))
        #expect(image.bytes[100 * 4 + 3] > 20)
    }

    // MARK: Vectorscope

    private func middleOfLight(_ image: ScopeImage) -> CGPoint {
        var (x, y, all) = (0.0, 0.0, 0.0)
        for row in 0..<image.height {
            for column in 0..<image.width {
                let light = Double(image.bytes[(row * image.width + column) * 4 + 3])
                (x, y, all) = (x + light * (Double(column) + 0.5), y + light * (Double(row) + 0.5), all + light)
            }
        }
        return CGPoint(x: x / all * 2 / Double(image.width) - 1, y: 1 - y / all * 2 / Double(image.height))
    }

    @Test func graysAreInTheMiddleOfTheVectorscope() throws {
        let middle = middleOfLight(try #require(read(200, 200, wish(.vectorscope)) { x, _ in (UInt8(x), UInt8(x), UInt8(x)) }.image))
        #expect(abs(middle.x) < 0.01 && abs(middle.y) < 0.01)
    }

    @Test(arguments: [1, 2, 4]) func colorsAreWhereTheirMarksAre(_ zoom: Int) throws {
        for target in VectorMarks.targets(zoom: zoom) where hypot(target.place.x, target.place.y) < 0.95 {
            func level(_ part: Double) -> UInt8 { UInt8(part * 191) }
            let image = try #require(read(100, 100, wish(.vectorscope) { $0.zoom = zoom }) { _, _ in (level(target.color.red), level(target.color.green), level(target.color.blue)) }.image)
            let place = middleOfLight(image)
            #expect(abs(place.x - target.place.x) < 0.02 && abs(place.y - target.place.y) < 0.02, "\(target.name)")
        }
    }

    @Test func allSixMarksFitIn() {
        for (r, g, b) in [(255.0, 0.0, 0.0), (0, 255, 0), (0, 0, 255), (255, 255, 0), (0, 255, 255), (255, 0, 255)] {
            let place = VectorMarks.place(Patch(r, g, b), zoom: 1)
            #expect(hypot(place.x, place.y) < 1)
        }
    }

    /// Colors of skin measured in photos of people of different descent.
    @Test(arguments: [Patch(225, 180, 160), Patch(200, 150, 130), Patch(141, 96, 78), Patch(92, 60, 48)])
    func skinLiesOnTheSkinLine(_ skin: Patch) {
        let place = VectorMarks.place(skin, zoom: 1)
        let angle = atan2(place.y, place.x) * 180 / .pi
        #expect(abs(angle - VectorMarks.skinAngle) < VectorMarks.skinWidth, "\(angle)")
    }

    @Test func whatIsBeyondTheZoomedPartStaysAtItsEdge() throws {
        let image = try #require(read(100, 100, wish(.vectorscope) { $0.zoom = 4 }) { _, _ in (0, 0, 255) }.image)
        // On the edge of the circle, in the direction of blue.
        let place = middleOfLight(image), blue = VectorMarks.place(Patch(0, 0, 255), zoom: 4)
        #expect(abs(hypot(place.x, place.y) - 1) < 0.05 && abs(atan2(place.y, place.x) - atan2(blue.y, blue.x)) < 0.05)
    }

    @Test func softeningKeepsAllThatWasCounted() {
        var counts = [UInt32](repeating: 0, count: 64 * 64)
        counts[20 * 64 + 30] = 3
        let soft = ScopeReading.softened(counts, 64)
        #expect(soft.reduce(0, +) == 3 * 256 && soft.max() == soft[20 * 64 + 30] && soft[20 * 64 + 33] == 0 && soft[20 * 64 + 28] == soft[18 * 64 + 30])
    }

    /// A JPEG keeps colors in whole steps, which do not reach every cell. The drawing must not show that as a pattern.
    @Test func evenColorsOfAJPEGHaveNoCracks() throws {
        func level(_ value: Double) -> UInt8 { UInt8(min(max(value.rounded(), 0), 255)) }
        let image = try #require(read(256, 256, wish(.vectorscope) { $0.zoom = 2 }) { x, y in
            let blue = Double(x % 64 - 32), red = Double(y % 64 - 32)
            return (level(130 + 1.402 * red), level(130 - 0.344 * blue - 0.714 * red), level(130 + 1.772 * blue))
        }.image)
        var lights: [UInt8] = []
        for y in -12...12 { for x in -12...12 { lights.append(image.bytes[((image.height / 2 + y) * image.width + image.width / 2 + x) * 4 + 3]) } }
        #expect(Double(lights.min()!) > 0.4 * Double(lights.max()!), "\(lights.min()!) to \(lights.max()!)")
    }

    // MARK: Areas and points

    @Test func onlyTheAreaIsMeasured() {
        let reading = read(200, 100, wish(.histogram) { $0.area = CGRect(x: 0.5, y: 0, width: 0.5, height: 1) }) { x, _ in x < 100 ? (10, 10, 10) : (240, 240, 240) }
        #expect(reading.tones.brightness[10] == 0 && reading.tones.brightness[240] == 100 * 100)
    }

    @Test func theAreaIsMeantOnTheTurnedPicture() {
        // Turned right, what was at the bottom is on the left.
        let reading = read(100, 200, wish(.histogram) { $0.area = CGRect(x: 0, y: 0, width: 0.5, height: 1); $0.turn = .right }) { _, y in y < 100 ? (10, 10, 10) : (240, 240, 240) }
        #expect(reading.tones.brightness[10] == 0 && reading.tones.brightness[240] == 100 * 100)
    }

    @Test(arguments: [CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: 0.999, y: 0.999, width: 0.001, height: 0.001), CGRect(x: -1, y: -1, width: 5, height: 5),
                      CGRect(x: 0.33, y: 0.21, width: 0.4, height: 0.4)])
    func areasStayInsideThePicture(_ area: CGRect) {
        for (width, height) in [(5, 3), (101, 77), (2, 2)] {
            let reading = read(width, height, wish(.vectorscope) { $0.area = area }) { _, _ in (100, 100, 100) }
            let count = reading.tones.brightness.reduce(0, +)
            #expect(count > 0 && count <= width * height && reading.tones.brightness[100] == count)
        }
    }

    @Test func areaOfAPhotoReadsItsOwnColors() {
        // Brightness and color apart, as the video hardware opens a JPEG. The right half is red.
        let (width, height) = (64, 32)
        let luma = [UInt8](repeating: 100, count: width * height)
        let color = (0..<height / 2).flatMap { _ in (0..<width / 2).flatMap { x -> [UInt8] in x < width / 4 ? [128, 128] : [128, 200] } }
        let tones = luma.withUnsafeBufferPointer { luma in
            color.withUnsafeBufferPointer { color in
                ScopeReading(of: PhotoPixels(luma: luma.baseAddress!, lumaRow: width, color: color.baseAddress!, colorRow: width, width: width, height: height),
                             wish(.parade) { $0.area = CGRect(x: 0.5, y: 0, width: 0.5, height: 1) }).tones
            }
        }
        #expect(tones.red[100] == 0 && tones.red[201] > 0)
    }

    @Test func pointsReadTheirPlace() {
        let reading = read(400, 200, wish(.histogram) { $0.points = [CGPoint(x: 0.25, y: 0.5), CGPoint(x: 0.75, y: 0.5)] }) { x, _ in x < 200 ? (60, 61, 62) : (120, 130, 140) }
        #expect(reading.patches == [Patch(60, 61, 62), Patch(120, 130, 140)])
    }

    @Test func pointsTakeFreeLetters() {
        var choices = ScopeChoices()
        for _ in 0..<6 { choices.addPoint(at: CGPoint(x: 0.5, y: 2)) }
        #expect(choices.points.map(\.letter) == ["A", "B", "C", "D"] && choices.points.allSatisfy { $0.y == 1 } && !choices.canAddPoint)
        choices.removePoint(1)
        choices.addPoint(at: .zero)
        #expect(choices.points.map(\.letter) == ["A", "B", "C", "D"] && choices.points[1].x == 0)
    }

    // MARK: Numbers

    @Test func stopsCountFromMiddleGray() {
        #expect(abs(Light.stops(118)) < 0.03)
        #expect(abs(Light.stops(255) - 2.47) < 0.01)
        // Twice the light is one stop.
        let level = { (light: Double) in 255 * (1.055 * pow(light, 1 / 2.4) - 0.055) }
        #expect(abs(Light.stops(level(0.4)) - Light.stops(level(0.2)) - 1) < 0.001)
        #expect(Light.text(1.26) == "+1.3" && Light.text(-0.04) == "0" && Light.text(-2) == "−2.0")
    }

    @Test func graysTellWhereTheyLean() {
        let warm = read(100, 100, wish(.histogram)) { x, _ in x < 50 ? (134, 128, 122) : (255, 0, 0) }.grays
        #expect(abs(warm.share - 0.5) < 0.01 && warm.warmth == 6 && warm.green == 0 && warm.text == "6 warm")
        #expect(read(100, 100, wish(.histogram)) { _, _ in (128, 128, 128) }.grays.text == "Neutral")
        #expect(read(100, 100, wish(.histogram)) { _, _ in (120, 131, 126) }.grays.text == "3 cool, 8 green")
        #expect(read(100, 100, wish(.histogram)) { _, _ in (200, 30, 30) }.grays.text == "No grays")
        // White that is blown tells nothing.
        #expect(!read(100, 100, wish(.histogram)) { _, _ in (255, 255, 252) }.grays.isKnown)
    }

    @Test func zonesCoverEveryLevelOnce() {
        let levels = (0..<PhotoTones.zones).flatMap { Array(PhotoTones.levels(of: $0)) }
        #expect(levels == Array(0...255))
        let shares = read(110, 10, wish(.zones)) { x, _ in let level = UInt8(x < 55 ? 118 : 255); return (level, level, level) }.tones.zoneShares
        #expect(shares[5] == 0.5 && shares[10] == 0.5 && shares.reduce(0, +) == 1)
    }

    @Test func middleAndContrast() {
        let tones = read(256, 100, wish(.histogram)) { x, _ in (UInt8(x), UInt8(x), UInt8(x)) }.tones
        #expect(tones.level(at: 0.5) == 127 && abs(tones.middle - Light.stops(127)) < 0.001)
        #expect(abs(tones.contrast - (Light.stops(253) - Light.stops(2))) < 0.001)
        #expect(read(10, 10, wish(.histogram)) { _, _ in (90, 90, 90) }.tones.contrast == 0)
    }

    @Test func eachColorSaysHowMuchIsBlown() {
        let tones = read(100, 100, wish(.histogram)) { x, _ in x < 30 ? (255, 100, 0) : (100, 100, 100) }.tones
        let blown = tones.blownColors(at: ToneLimits()), blocked = tones.blockedColors(at: ToneLimits())
        #expect(blown == (0.3, 0, 0) && blocked == (0, 0, 0.3))
    }

    @Test func aMarkedZoneIsPaintedInStripes() {
        let (width, height) = (64, 64)
        let bytes = [UInt8](repeating: 128, count: width * height * 4)
        var target = [UInt32](repeating: 1, count: 32 * 32)
        bytes.withUnsafeBufferPointer { bytes in
            target.withUnsafeMutableBufferPointer {
                TonePaint.paint(PhotoPixels(bgra: bytes.baseAddress!, row: width * 4, width: width, height: height), ToneLimits(), highlights: true, shadows: true,
                                zone: PhotoTones.levels(of: 5), into: $0.baseAddress!, row: 32)
            }
        }
        #expect(target.filter { $0 == 0xFFFF_D60A }.count == 32 * 32 / 2 && target.filter { $0 == 0 }.count == 32 * 32 / 2)
    }

    // MARK: Choices

    @Test func choicesAreKeptAndBadOnesAreLeftOut() throws {
        var choices = ScopeChoices()
        (choices.kind, choices.zoom, choices.area, choices.zone) = (.vectorscope, 4, .center, 3)
        choices.addPoint(at: CGPoint(x: 0.2, y: 0.3))
        var back = try JSONDecoder().decode(ScopeChoices.self, from: JSONEncoder().encode(choices))
        #expect(back.zone == nil)
        back.zone = 3
        #expect(back == choices)
        let odd = Data(#"{"kind":"Sonar","zoom":3,"points":[{"id":9,"x":0,"y":0},{"id":2,"x":0,"y":0},{"id":2,"x":1,"y":0}],"channels":"Brightness"}"#.utf8)
        let read = try JSONDecoder().decode(ScopeChoices.self, from: odd)
        #expect(read.kind == .histogram && read.zoom == 2 && read.points.map(\.id) == [2] && read.channels == .brightness)
    }

    @Test func kindsGoRound() {
        #expect(ScopeKind.zones.next() == .histogram && ScopeKind.histogram.next(-1) == .zones && ScopeKind.waveform.next() == .parade)
    }
}

@Suite struct MeterAreaTests {
    @Test func goesFromStopsToLevelsAndBack() {
        for stops in [-4.0, -2, 0, 1, 2] { #expect(abs(Light.stops(Light.level(at: stops)) - stops) < 0.0001) }
        #expect(abs(Light.level(at: 9) - 255) < 0.0001)
        // Pure blue at full strength is above and to the right of nothing else.
        let blue = VectorMarks.color(at: VectorMarks.place(Patch(0, 0, 255), zoom: 2), zoom: 2)
        #expect((340...359).contains(blue.degrees) && abs(blue.strength - 1) < 0.02, "\(blue)")
    }

    @Test func findsThePartToMeasure() {
        let size = CGSize(width: 900, height: 600), face = CGRect(x: 0.4, y: 0.3, width: 0.1, height: 0.1)
        #expect(MeterArea.whole.part(of: size, crop: FrameRatio(1, 1), focus: [face]) == nil)
        #expect(MeterArea.center.part(of: size, crop: nil, focus: []) == MeterArea.middle)
        let square = MeterArea.crop.part(of: size, crop: FrameRatio(1, 1), focus: [])
        #expect(square.map { abs($0.minX - 1.0 / 6) < 0.0001 && abs($0.width - 2.0 / 3) < 0.0001 && $0.minY == 0 && $0.height == 1 } == true)
        // Without a crop or a focus point, all of it.
        #expect(MeterArea.crop.part(of: size, crop: nil, focus: []) == nil && MeterArea.focus.part(of: size, crop: nil, focus: []) == nil)
        let both = MeterArea.focus.part(of: size, crop: nil, focus: [face, CGRect(x: 0.55, y: 0.35, width: 0.1, height: 0.1)])
        #expect(both.map { $0.minX < 0.4 && $0.maxX > 0.65 && $0.minY < 0.3 && $0.maxY > 0.45 } == true, "\(String(describing: both))")
    }

    @Test func marksAZoneOnlyWhileZonesShow() {
        var choices = ScopeChoices()
        choices.zone = 5
        #expect(choices.markedLevels == nil)
        choices.kind = .zones
        #expect(choices.markedLevels == PhotoTones.levels(of: 5))
    }
}

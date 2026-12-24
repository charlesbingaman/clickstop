import Foundation
import Library
import Testing
@testable import Assist

@Suite struct SpotFinderTests {
    /// A bottle with soft shading and hard edges before a plain wall, and what the test puts on it.
    private func picture(_ extra: (Double, Double) -> Double? = { _, _ in nil }) -> GrayPicture {
        var random: UInt64 = 88_172_645_463_325_252
        let (width, height) = (900, 600)
        var levels = [UInt8]()
        for y in 0..<height {
            for x in 0..<width {
                random ^= random << 13; random ^= random >> 7; random ^= random << 17
                var tone = 190.0 - Double(y) / 20
                if (300..<600).contains(x), y > 60 { tone = 90 + 60 * sin(Double(x - 300) / 300 * .pi) }
                if (360..<540).contains(x), (250..<420).contains(y) { tone = 210 }
                tone += extra(Double(x), Double(y)) ?? 0
                levels.append(UInt8(min(max(tone + Double(random % 5) - 2, 0), 255)))
            }
        }
        return GrayPicture(width: width, height: height, levels: levels)
    }

    @Test func leavesACleanProductAlone() {
        #expect(SpotFinder.find(in: picture()).places().isEmpty, "\(SpotFinder.find(in: picture()).places())")
    }

    @Test func findsDustAndAHair() throws {
        let found = SpotFinder.find(in: picture { x, y in
            if hypot(x - 450, y - 150) < 3 { return 70 }
            if hypot(x - 420, y - 520) < 5 { return -45 }
            // A curved hair on the label.
            if (380..<500).contains(x), abs(y - 330 - 18 * sin((x - 380) / 40)) < 1.3 { return -110 }
            return nil
        }).places()
        #expect(found.count == 3, "\(found)")
        let hair = try #require(found.first { $0.shape == .thread }, "\(found)")
        #expect(abs(hair.area.centerX - 440.0 / 900) < 0.03 && hair.area.width > 0.08)
        #expect(found.count { $0.shape == .spot } == 2)
    }

    @Test func leavesTextureAlone() {
        // Seeds on bread.
        let found = SpotFinder.find(in: picture { x, y in
            (310..<590).contains(x) && y > 430 && hypot((x / 14).truncatingRemainder(dividingBy: 1) - 0.5, (y / 14).truncatingRemainder(dividingBy: 1) - 0.5) < 0.2 ? 60 : nil
        })
        #expect(found.places().isEmpty, "\(found.places())")
    }

    @Test func leavesPrintAndReflectionsAlone() {
        // The minutes of a watch, letters, and a light on glass.
        let found = SpotFinder.find(in: picture { x, y in
            if (90...250).contains(x), abs(y - 200) < 5, Int(x - 90) % 20 < 4 { return -150 }
            if (60..<250).contains(x), abs(hypot((x - 60).truncatingRemainder(dividingBy: 38) - 19, (y - 330) / 2.2) - 13) < 1.2 { return -120 }
            if hypot(x - 450, y - 150) < 4 { return 120 }
            return nil
        })
        #expect(found.places().isEmpty, "\(found.places())")
    }

    @Test func looksOnlyWhereAsked() {
        let dusty = picture { x, y in hypot(x - 450, y - 150) < 3 || hypot(x - 100, y - 150) < 3 ? -70 : nil }
        #expect(SpotFinder.find(in: dusty).places().count == 2)
        #expect(SpotFinder.find(in: dusty) { x, _ in x > 0.3 }.places().count == 1)
    }

    @Test func knowsWhatIsNewSinceTheApprovedPhoto() {
        // Speckled stone, and then one more speck that looks like all the others.
        func stone(_ x: Double, _ y: Double) -> Double? {
            let (row, column) = ((y / 60).rounded(.down), (x / 60).rounded(.down))
            return x < 290 && y < 590 && hypot(x - column * 60 - 25 - row * 1.5, y - row * 60 - 30 - column) < 2.5 ? -60 : nil
        }
        let approved = SpotFinder.find(in: picture(stone)), next = SpotFinder.find(in: picture { x, y in stone(x, y) ?? (hypot(x - 58, y - 300) < 2.5 ? -60 : nil) })
        #expect(next.isSpeckled && next.places().isEmpty, "\(next.places())")
        let new = next.places(besides: approved)
        #expect(new.count == 1 && abs((new.first?.area.centerX ?? 0) - 58.0 / 900) < 0.004, "\(new)")
        #expect(approved.places(besides: approved).isEmpty)
    }

    @Test func measuresACrookedLabel() {
        func tilt(_ angles: [Double]) -> Double? { LabelTilt.find(in: angles.map { .init(angle: $0, length: 0.2) }) }
        #expect(tilt([1.2, 1.4, 1.3]) == 1.3 && tilt([0.1, -0.2, 0.2]) == nil && tilt([]) == nil)
        #expect(tilt([30, 31]) == nil && tilt([-4, 0, 4]) == nil)
        #expect(LabelTilt.words(-1.32) == "The label is tilted 1.3° counterclockwise")
    }
}

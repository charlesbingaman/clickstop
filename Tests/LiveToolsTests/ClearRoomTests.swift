import Foundation
import LiveTools
import Testing

/// Where a photo stands beside the bar, and below its name.
@Suite struct ClearRoomTests {
    private let wide = CGSize(width: 6000, height: 4000), upright = CGSize(width: 4000, height: 6000)

    @Test func withNothingInTheWayItIsInTheMiddle() {
        #expect(ClearRoom().place(wide, in: CGSize(width: 1200, height: 600)) == CGRect(x: 150, y: 0, width: 900, height: 600))
        #expect(ClearRoom().place(wide, in: CGSize(width: 900, height: 700)) == CGRect(x: 0, y: 50, width: 900, height: 600))
    }

    @Test func itMovesAsideOnlyAsFarAsItHasTo() {
        let room = ClearRoom(right: 76)
        // There is room for the bar already.
        #expect(room.place(wide, in: CGSize(width: 1200, height: 600)) == CGRect(x: 150, y: 0, width: 900, height: 600))
        #expect(room.place(upright, in: CGSize(width: 1000, height: 600)) == CGRect(x: 300, y: 0, width: 400, height: 600))
        // As large as before, but not in the middle.
        #expect(room.place(wide, in: CGSize(width: 1000, height: 600)) == CGRect(x: 24, y: 0, width: 900, height: 600))
        // A little smaller, because there is no room at all.
        #expect(room.place(wide, in: CGSize(width: 976, height: 700)) == CGRect(x: 0, y: 50, width: 900, height: 600))
    }

    @Test func itNeverLiesOnTheBar() {
        let room = ClearRoom(top: 56, bottom: 80, right: 76)
        for width in stride(from: 200.0, through: 2000, by: 37) {
            for height in stride(from: 200.0, through: 1300, by: 41) {
                for shape in [wide, upright, CGSize(width: 1, height: 1), CGSize(width: 65, height: 24)] {
                    let photo = room.place(shape, in: CGSize(width: width, height: height))
                    #expect(photo.minX >= -0.001 && photo.maxX <= width - 76 + 0.001 && photo.minY >= 56 - 0.001 && photo.maxY <= height - 80 + 0.001)
                    #expect(abs(photo.width / photo.height - shape.width / shape.height) < 0.001)
                }
            }
        }
    }

    @Test func aViewWithoutSizeOrShapeIsNoReasonToFail() {
        #expect(ClearRoom(right: 76).place(.zero, in: CGSize(width: 100, height: 50)) == CGRect(x: 0, y: 0, width: 100, height: 50))
        #expect(ClearRoom(top: 9, bottom: 9, right: 76).place(wide, in: .zero).width > 0)
    }
}

import Foundation
import Testing
@testable import LiveTools

@Suite struct PhotoAdjustmentTests {
    @Test func givesARAWAndAJPEGWhatTheyCanTake() {
        let look = PhotoAdjustment(exposure: 1, balance: WhiteBalance(kelvin: 5600, tint: 4), warmth: 10, tint: 5)
        #expect(look.suited(toRaw: true) == PhotoAdjustment(exposure: 1, balance: look.balance))
        #expect(look.suited(toRaw: false) == PhotoAdjustment(exposure: 1, warmth: 10, tint: 5))
    }

    @Test func leavesAPhotoAloneWithoutAChange() {
        let tables = PhotoAdjustment().tables()
        #expect(tables.red == (0...255).map(UInt8.init) && tables.green == tables.red && tables.blue == tables.red)
        #expect(PhotoAdjustment().isEmpty && PhotoAdjustment().words.isEmpty)
    }

    /// Black stays black and blown stays white, and no two levels change places.
    @Test(arguments: [-3, -1, 0.5, 3]) func keepsTheOrderOfLevels(_ stops: Double) {
        let table = PhotoAdjustment(exposure: stops).tables().green
        #expect(table[0] == 0 && table[255] == 255)
        #expect(zip(table, table.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(stops > 0 ? table[118] > 118 : table[118] < 118)
    }

    /// In the dark, where the camera presses little together, a stop is twice the light.
    @Test func doublesTheLightForOneStop() {
        func light(_ level: UInt8) -> Double { pow((Double(level) / 255 + 0.055) / 1.055, 2.4) }
        let table = PhotoAdjustment(exposure: 1).tables().red
        #expect(abs(light(table[50]) / light(50) - 2) < 0.12)
    }

    @Test func warmsAndTintsWithoutGettingBrighter() {
        let warm = PhotoAdjustment(warmth: 50).tables(), pink = PhotoAdjustment(tint: 50).tables()
        #expect(warm.red[128] > 128 && warm.blue[128] < 128)
        #expect(pink.green[128] < 128 && pink.red[128] > 128 && pink.red[128] == pink.blue[128])
        #expect(abs(Int(warm.green[128]) - 128) < 12)
    }

    @Test(arguments: [Patch(red: 190, green: 150, blue: 110), Patch(red: 90, green: 110, blue: 140), Patch(red: 230, green: 225, blue: 205)])
    func makesGrayGray(_ patch: Patch) {
        for curve in [PhotoAdjustment.Curve.srgb, .power(2.2)] {
            var adjustment = PhotoAdjustment(exposure: 0.5)
            let isDone = adjustment.neutralize(patch, curve)
            #expect(isDone && adjustment.exposure == 0.5)
            let tables = adjustment.tables(curve), all = [tables.red[Int(patch.red)], tables.green[Int(patch.green)], tables.blue[Int(patch.blue)]].map(Int.init)
            #expect(all.max()! - all.min()! <= 2, "\(all)")
        }
    }

    @Test func refusesWhatIsNotGray() {
        var adjustment = PhotoAdjustment(warmth: 7)
        for patch in [Patch(red: 255, green: 250, blue: 240), Patch(red: 3, green: 3, blue: 3), Patch(red: 220, green: 30, blue: 30)] {
            let isDone = adjustment.neutralize(patch)
            #expect(!isDone)
        }
        #expect(adjustment == PhotoAdjustment(warmth: 7))
    }

    @Test func saysWhatItDoes() {
        #expect(PhotoAdjustment(exposure: 0.7, warmth: 10, crop: PhotoCrop(CGRect(x: 0, y: 0, width: 0.5, height: 1))).words == "+0.70 EV, warmer, cropped")
        #expect(PhotoAdjustment(balance: WhiteBalance(kelvin: 5600, tint: 4)).words == "5,600 K")
        #expect(PhotoAdjustment.stops(-1.004) == "\u{2212}1.00" && PhotoAdjustment.stops(0.333) == "+0.33" && PhotoAdjustment.stops(0.004) == "0.00" && PhotoAdjustment.points(-4.6) == "\u{2212}5")
    }

    @Test func readsWhatSomeoneTypes() {
        for (text, number) in [("5600", 5600.0), ("5,600 K", 5600), ("-1.5", -1.5), ("\u{2212}2", -2), ("+1 1/2", 1.5), ("1/4", 0.25), ("1,5", 1.5), ("-1 1/2 EV", -1.5)] {
            #expect(PhotoAdjustment.number(text) == number, "\(text)")
        }
        for text in ["", "warm", "1 2 3", "1/0", "-"] { #expect(PhotoAdjustment.number(text) == nil, "\(text)") }
    }

    @Test func staysInBoundsAndSurvivesAFile() throws {
        var adjustment = PhotoAdjustment(exposure: 9, warmth: -400)
        #expect(adjustment.exposure == 5 && adjustment.warmth == -100)
        adjustment.tint = 1000
        #expect(adjustment.tint == 100)
        adjustment.balance = WhiteBalance(kelvin: 4350, tint: -12)
        adjustment.crop = PhotoCrop(CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4))
        #expect(try JSONDecoder().decode(PhotoAdjustment.self, from: JSONEncoder().encode(adjustment)) == adjustment)
        let odd = try JSONDecoder().decode(PhotoAdjustment.self, from: Data(#"{"exposure":50,"later":1,"crop":{"x":2,"y":-1,"width":0,"height":7}}"#.utf8))
        #expect(odd.exposure == 5 && odd.crop?.area == CGRect(x: 1 - CropBox.least, y: 0, width: CropBox.least, height: 1))
    }

    @Test func findsPlacesInACrop() throws {
        #expect(PhotoCrop(CGRect(x: 0, y: 0, width: 1, height: 1)) == nil)
        let crop = try #require(PhotoCrop(CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25)))
        #expect(crop.inner(CGPoint(x: 0.5, y: 0.5)) == CGPoint(x: 0.5, y: 0) && crop.outer(CGPoint(x: 0.5, y: 0)) == CGPoint(x: 0.5, y: 0.5))
        #expect(crop.inner(CGRect(x: 0, y: 0, width: 0.5, height: 1)) == CGRect(x: 0, y: 0, width: 0.5, height: 1))
        #expect(crop.inner(CGRect(x: 0.8, y: 0, width: 0.1, height: 1)) == nil)
        #expect(crop.size(of: CGSize(width: 6000, height: 4000)) == CGSize(width: 3000, height: 1000))
    }
}

@Suite struct CropBoxTests {
    private func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) < 1e-9 }
    private let half = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

    @Test func movesInsideThePhotoOnly() {
        #expect(near(CropBox(half).dragged(.inside, by: CGSize(width: 0.1, height: 9)).area, CGRect(x: 0.35, y: 0.5, width: 0.5, height: 0.5)))
    }

    @Test func movesOnlyTheEdgeThatIsHeld() {
        #expect(near(CropBox(half).dragged(.left, by: CGSize(width: -0.1, height: 0.3)).area, CGRect(x: 0.15, y: 0.25, width: 0.6, height: 0.5)))
        #expect(near(CropBox(half).dragged(.bottomRight, by: CGSize(width: 9, height: -9)).area, CGRect(x: 0.25, y: 0.25, width: 0.75, height: CropBox.least)))
    }

    /// However it is dragged, it stays in the photo and keeps its shape.
    @Test func keepsItsShapeEverywhere() {
        for aspect in [0.4, 1, 2.5] {
            let box = CropBox(half).shaped(aspect)
            for grip in CropBox.Grip.allCases {
                for travel in [CGSize(width: 0.3, height: 0.1), CGSize(width: -2, height: 2), CGSize(width: 2, height: -2), CGSize(width: -0.2, height: -0.4)] {
                    let area = box.dragged(grip, by: travel).area
                    #expect(abs(area.width / area.height - aspect) < 1e-6, "\(aspect) \(grip) \(area)")
                    #expect(area.minX > -1e-9 && area.minY > -1e-9 && area.maxX < 1 + 1e-9 && area.maxY < 1 + 1e-9, "\(aspect) \(grip) \(area)")
                    #expect(area.width >= CropBox.least - 1e-9 && area.height >= CropBox.least - 1e-9)
                }
            }
        }
    }

    @Test func fillsThePhotoWithANewShape() {
        // A square on a photo of 3 by 2.
        let square = CropBox().shaped(1 / 1.5)
        #expect(near(square.area, CGRect(x: 1.0 / 6, y: 0, width: 2.0 / 3, height: 1)))
        #expect(square.shaped(nil).aspect == nil && square.shaped(nil).area == square.area)
        #expect(CropBox(half).scaled(by: 100).isWhole)
        #expect(near(CropBox(half).scaled(by: 0.5).area, CGRect(x: 0.375, y: 0.375, width: 0.25, height: 0.25)))
    }

    @Test func isEasyToHold() {
        let frame = CGRect(x: 100, y: 0, width: 600, height: 400), box = CropBox(half)
        #expect(box.grip(at: CGPoint(x: 245, y: 95), in: frame) == .topLeft && box.grip(at: CGPoint(x: 400, y: 200), in: frame) == .inside)
        #expect(box.grip(at: CGPoint(x: 555, y: 200), in: frame) == .right && box.grip(at: CGPoint(x: 400, y: 310), in: frame) == .bottom)
        #expect(box.grip(at: CGPoint(x: 110, y: 10), in: frame) == nil)
        // Even a tiny one can be moved.
        let tiny = CropBox(CGRect(x: 0.5, y: 0.5, width: 0.05, height: 0.05))
        #expect(tiny.grip(at: CGPoint(x: 415, y: 210), in: frame) == .inside)
    }
}

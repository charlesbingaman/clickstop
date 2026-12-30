import Foundation
import Testing
@testable import Library

@Suite struct PhotoFileTests {
    private func check(_ facts: PhotoFacts) {
        #expect(facts.camera == "Canon EOS R5" && facts.lens == "RF85mm F1.2 L USM")
        #expect(facts.exposure == ["1/250 s", "f/2.8", "ISO 400", "85 mm"])
        #expect(facts.taken?.timeIntervalSince1970 == 1_798_107_330.25)
        #expect(facts.focusAreas.count == 2)
    }

    /// The R5 has it behind the pictures, among the notes of the moment.
    @Test func readsTheWhiteBalanceOfACR3() throws {
        let data = SampleFiles.cr3(levels: [1659, 1024, 1024, 2315])
        #expect(PhotoFile(data).neutral == nil && PhotoFile(data).pictures.count == PhotoFile(SampleFiles.cr3()).pictures.count)
        let neutral = try #require(PhotoFile(lightOf: data).neutral)
        #expect(abs(neutral.x - 1024 / 1659) < 1e-9 && neutral.y == 1 && abs(neutral.z - 1024 / 2315) < 1e-9)
        #expect(PhotoFile(lightOf: SampleFiles.cr3()).neutral == nil)
        // A file that ends too early is not read past its end.
        for count in stride(from: 100, to: data.count, by: 701) { _ = PhotoFile(lightOf: data.prefix(count)) }
    }

    @Test func readsACR3() throws {
        let data = SampleFiles.cr3()
        let photo = PhotoFile(data)
        check(photo.facts)
        #expect(photo.isUnderstood && photo.facts.width == 8192 && photo.facts.height == 5464)
        #expect(photo.pictures.map(\.longSide) == [160, 1620, 8192])
        #expect(photo.pictures.map { data[$0.offset + 2] } == [1, 2, 3])
        #expect(photo.pictures.map(\.count) == [200, 2000, 9000])
        #expect(photo.picture(filling: 100)?.longSide == 160)
        #expect(photo.picture(filling: 1600)?.longSide == 1620)
        #expect(photo.picture(filling: 20_000)?.longSide == 8192)
    }

    @Test func readsTheDetailsWhenAsked() throws {
        #expect(PhotoFile(SampleFiles.cr3()).details == nil)
        for data in [SampleFiles.cr3(), SampleFiles.cr2(), SampleFiles.exifJPEG()] {
            let details = try #require(PhotoFile(data, isDetailed: true).details)
            // Exif has no number for Fv. Canon's own notes do.
            #expect(details.program == "Flexible priority (Fv)" && details.metering == "Evaluative" && details.flash == "Did not fire")
            #expect(details.whiteBalance == "5600 K" && details.pictureStyle == "Fine Detail" && details.colorSpace == "Adobe RGB")
            // A lens without a number, and an empty copyright, are left out.
            #expect(details.serialNumber == "012345678901" && details.lensSerialNumber == nil && details.firmware == "2.1.0")
            #expect(details.artist == "A Photographer" && details.copyright == nil)
        }
    }

    @Test func namesTheWhiteBalanceOfAnR5() throws {
        // The R5 writes -1 where other cameras write the white balance, and the number only in its shot notes.
        for (number, name) in [(0, "Auto"), (1, "Daylight"), (9, "4700 K")] {
            var shot = [Int](repeating: 0, count: 34), developing = [Int](repeating: 0, count: 14)
            (shot[7], developing[8], developing[9]) = (number, 0xFFFF, 4700)
            let block = try #require(TIFFBlock(SampleFiles.tiff([0x0004: .short(shot), 0x00A0: .short(developing)])))
            var details = PhotoDetails()
            details.readCanon(block, block.table(at: block.firstTable).tags)
            #expect(details.whiteBalance == name)
        }
    }

    @Test func readsACR2() {
        let data = SampleFiles.cr2()
        let photo = PhotoFile(data)
        check(photo.facts)
        #expect(photo.pictures.map(\.longSide) == [160, 8688])
        #expect(photo.pictures.map { data[$0.offset + 2] } == [1, 3])
    }

    @Test func readsAnARW() {
        let data = SampleFiles.arw()
        let photo = PhotoFile(data, isDetailed: true)
        #expect(photo.isUnderstood && photo.facts.camera == "ILCE-5100" && photo.facts.lens == "E PZ 16-50mm F3.5-5.6 OSS")
        #expect(photo.facts.exposure == ["1/250 s", "f/2.8", "ISO 400", "85 mm"])
        #expect(photo.facts.taken?.timeIntervalSince1970 == 1_798_107_330.25)
        #expect(photo.pictures.map(\.longSide) == [160, 1616])
        #expect(photo.pictures.map { data[$0.offset + 6] } == [1, 2])
        #expect(photo.details?.colorSpace == "Adobe RGB" && photo.details?.program == "Manual (M)")
        // Large enough to look at, and too small to check the focus.
        #expect(photo.picture(showing: 1620)?.longSide == 1616 && photo.picture(showing: nil) == nil)
        let new = PhotoFile(SampleFiles.arw(orientation: 8, full: SampleFiles.sized(6000, 4000, count: 9000, fill: 3), camera: "ILX-LR1"))
        #expect(new.pictures.map(\.longSide) == [160, 1616, 6000] && new.picture(showing: nil)?.longSide == 6000)
        #expect(new.facts.width == 4000 && new.facts.height == 6000)
        // Other makers use this layout in their own way.
        #expect(!PhotoFile(SampleFiles.arw(camera: "NIKON D850")).isUnderstood)
    }

    @Test func readsAJPEG() {
        let data = SampleFiles.exifJPEG()
        let photo = PhotoFile(data)
        check(photo.facts)
        #expect(photo.pictures.map(\.longSide) == [160, 8192] && photo.pictures.last?.count == data.count)
        #expect(data[photo.pictures[0].offset] == 0xFF && data[photo.pictures[0].offset + 2] == 1)
    }

    @Test func turnsAPortraitUpright() throws {
        let facts = PhotoFile(SampleFiles.cr3(orientation: 6)).facts
        #expect(facts.width == 5464 && facts.height == 8192)
        // The second point is right of and above the middle. Turned clockwise, it is right of and below it.
        let point = facts.focusAreas[1]
        #expect(abs(point.centerX - 0.7) < 0.001 && abs(point.centerY - 0.7) < 0.001)
        #expect(abs(point.width - 0.1) < 0.001 && abs(point.height - 0.1) < 0.001)
        for orientation in 1...8 {
            let area = PhotoFacts.Area(x: 0.1, y: 0.2, width: 0.2, height: 0.1).turned(orientation)
            #expect(area.x >= 0 && area.y >= 0 && area.x + area.width <= 1 && area.y + area.height <= 1)
        }
    }

    @Test func survivesDamagedFiles() {
        for data in [SampleFiles.cr3(), SampleFiles.cr2(), SampleFiles.arw(full: SampleFiles.sized(6000, 4000, count: 9000, fill: 3)), SampleFiles.exifJPEG()] {
            for length in stride(from: 0, to: data.count, by: 37) { _ = PhotoFile(data.prefix(length), isDetailed: true) }
            var random = SystemRandomNumberGenerator()
            for _ in 0..<400 {
                var broken = data
                for _ in 0..<6 { broken[Int.random(in: 0..<min(broken.count, 2500), using: &random)] = UInt8.random(in: 0...255, using: &random) }
                for picture in PhotoFile(broken, isDetailed: true).pictures { #expect(picture.offset >= 0 && picture.offset + picture.count <= broken.count) }
            }
        }
        #expect(!PhotoFile(Data("not a photo at all".utf8)).isUnderstood)
    }

    /// Such a photo ended the app each time the library was opened.
    @Test func survivesPartsThatClaimToBeEndless() {
        let endless = SampleFiles.big(1, 4) + Data("free".utf8) + SampleFiles.big(.max - 8, 8)
        let whole = SampleFiles.cr3()
        let start = SampleFiles.box("ftyp", Data("crx ".utf8) + Data(count: 8))
        _ = PhotoFile(start + endless + whole)
        _ = PhotoFile(start + SampleFiles.box("moov", endless + Data(count: 40)))
        for place in stride(from: 24, to: min(whole.count - 16, 3000), by: 4) {
            var broken = whole
            broken.replaceSubrange(place..<place + 16, with: endless)
            _ = PhotoFile(broken, isDetailed: true)
            _ = PhotoFile(lightOf: broken)
        }
    }

    @Test func givesTheBytesOfAPicture() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).CR3")
        defer { try? FileManager.default.removeItem(at: file) }
        try SampleFiles.cr3().write(to: file)
        let photo = try #require(PhotoFile(file))
        let picture = try #require(photo.picture(filling: 1600))
        #expect(PhotoFile.data(of: picture, in: file) == SampleFiles.jpeg(2000, fill: 2))
    }
}

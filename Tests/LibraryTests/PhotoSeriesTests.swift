import Foundation
import Testing
@testable import Library

@Suite struct PhotoSeriesTests {
    private func photo(_ number: Int, at second: Double, shutter: Double = 0.01, folder: String = "/shoot") -> PhotoRecord {
        var facts = PhotoFacts()
        (facts.taken, facts.shutter, facts.aperture, facts.iso, facts.camera) = (Date(timeIntervalSince1970: 1_797_984_000 + second), shutter, 8, 100, "R5")
        return PhotoRecord(id: URL(fileURLWithPath: "\(folder)/P\(number)"), files: [], size: 1, modified: Date(), facts: facts)
    }

    private func series(_ place: Int, _ photos: [PhotoRecord]) -> PhotoSeries? {
        PhotoSeries.around(place, in: photos) { $0.hasPrefix("Stack") ? .stack : nil }
    }

    @Test func findsBracketsOneAfterTheOther() {
        // Two of three photos within seconds, and then one alone.
        let photos = [0.01, 0.0025, 0.04, 0.01, 0.0025, 0.04].enumerated().map { photo($0, at: Double($0), shutter: $1) } + [photo(6, at: 60)]
        #expect(series(1, photos) == PhotoSeries(kind: .bracket, photos: 0..<3, isSure: true))
        #expect(series(3, photos) == PhotoSeries(kind: .bracket, photos: 3..<6, isSure: true))
        #expect(series(6, photos) == nil)
        // The newest first, as while shooting.
        #expect(series(1, photos.reversed()) == PhotoSeries(kind: .bracket, photos: 1..<4, isSure: true))
        #expect(series(6, photos.reversed()) == PhotoSeries(kind: .bracket, photos: 4..<7, isSure: true))
    }

    @Test func waitsForALongExposure() {
        let photos = [photo(0, at: 0, shutter: 2), photo(1, at: 3, shutter: 8), photo(2, at: 12, shutter: 30)]
        #expect(series(0, photos)?.photos == 0..<3)
    }

    @Test func aBurstIsNotSureToBeAStack() {
        let burst = (0..<8).map { photo($0, at: Double($0) * 0.1) }
        #expect(series(4, burst) == PhotoSeries(kind: .stack, photos: 0..<8, isSure: false))
        // The light meter wanders in thirds.
        let wandering = [0.01, 0.008, 0.0125].enumerated().map { photo($0, at: Double($0) * 0.1, shutter: $1) }
        #expect(series(1, wandering)?.kind != .bracket)
    }

    @Test func aFolderOfItsOwnSaysWhatItIs() {
        let photos = (0..<3).map { photo($0, at: Double($0) * 40, folder: "/shoot/Stack 01") } + (3..<5).map { photo($0, at: Double($0) * 40, folder: "/shoot/Stack 02") }
        #expect(series(1, photos) == PhotoSeries(kind: .stack, photos: 0..<3, isSure: true))
        #expect(series(4, photos) == PhotoSeries(kind: .stack, photos: 3..<5, isSure: true))
    }
}

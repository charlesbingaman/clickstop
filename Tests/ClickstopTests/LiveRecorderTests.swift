import AVFoundation
import AppKit
import Testing
@testable import Clickstop

@MainActor struct LiveRecorderTests {
    /// The first picture comes some time after the button is pressed. The movie must not start with an empty moment.
    @Test func aMovieStartsWithItsFirstPicture() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Live \(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .jpeg, properties: [:]))
        let recorder = LiveRecorder()
        recorder.start(in: folder, as: "Live.mov", turnedBy: 90)
        for _ in 1...4 {
            try await Task.sleep(for: .milliseconds(150))
            recorder.add(picture)
        }
        let file = try #require(try await recorder.stop()).file, movie = AVURLAsset(url: file)
        let track = try #require(try await movie.loadTracks(withMediaType: .video).first)
        let first = try #require(try await track.load(.segments).first)
        #expect(!first.isEmpty)
        let maker = AVAssetImageGenerator(asset: movie)
        maker.appliesPreferredTrackTransform = true
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        let image = try await maker.image(at: .zero).image
        #expect((image.width, image.height) == (64, 96))
    }
}

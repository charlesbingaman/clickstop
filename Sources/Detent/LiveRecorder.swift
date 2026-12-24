@preconcurrency import AVFoundation
import Foundation
import ImageIO

/// Writes the live view to a movie file, as the camera sends it, without overlays and assistants.
@MainActor
final class LiveRecorder: ObservableObject {
    @Published private(set) var since: Date?
    private var writer: LiveWriter?
    /// The pictures go to the writer one after the other.
    private var last: Task<Void, Never>?
    private var waiting = 0

    func start(in folder: URL, as fileName: String, turnedBy degrees: Int) {
        guard since == nil else { return }
        since = Date()
        writer = LiveWriter(folder: folder, fileName: fileName, degrees: degrees)
    }

    func add(_ jpeg: Data) {
        // A Mac that cannot keep up leaves pictures out, and the movie still runs at the right speed.
        guard let since, let writer, waiting < 5 else { return }
        let time = Date().timeIntervalSince(since), previous = last
        waiting += 1
        last = Task {
            await previous?.value
            await writer.add(jpeg, at: time)
            waiting -= 1
        }
    }

    /// - Returns: the finished file, or nil when nothing was recorded.
    func stop() async throws -> URL? {
        guard since != nil, let writer else { return nil }
        (since, self.writer) = (nil, nil)
        await last?.value
        return try await writer.finish()
    }
}

private actor LiveWriter {
    private let folder: URL
    private let fileName: String
    private let degrees: Int
    private let partial: URL
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var lastTime = CMTime.negativeInfinity
    private var fault: (any Error)?

    init(folder: URL, fileName: String, degrees: Int) {
        (self.folder, self.fileName, self.degrees) = (folder, fileName, degrees)
        partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
    }

    func add(_ jpeg: Data, at seconds: TimeInterval) {
        guard fault == nil, let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        if writer == nil {
            do { try begin(width: image.width & ~1, height: image.height & ~1, at: time) } catch { fault = error }
        }
        guard let input, let adaptor, input.isReadyForMoreMediaData, time > lastTime, let pool = adaptor.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        let (width, height) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
        CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?
            .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        if adaptor.append(buffer, withPresentationTime: time) { lastTime = time } else { fault = writer?.error }
    }

    /// The movie starts with its first picture: from zero, it would start with an empty moment.
    private func begin(width: Int, height: Int, at time: CMTime) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = try AVAssetWriter(outputURL: partial, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = true
        input.transform = CGAffineTransform(rotationAngle: CGFloat(degrees) * .pi / 180)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: time)
        (self.writer, self.input, self.adaptor) = (writer, input, adaptor)
    }

    func finish() async throws -> URL? {
        guard let writer else {
            if let fault { throw fault }
            return nil
        }
        input?.markAsFinished()
        await writer.finishWriting()
        // What was recorded before a fault is kept if it can be played.
        guard writer.status == .completed else { throw fault ?? writer.error ?? CocoaError(.fileWriteUnknown) }
        let name = fileName as NSString, files = FileManager.default
        for copy in 1...999 {
            let place = folder.appendingPathComponent(name.deletingPathExtension + (copy == 1 ? "" : "-\(copy)") + "." + name.pathExtension)
            if files.fileExists(atPath: place.path) { continue }
            try files.moveItem(at: partial, to: place)
            return place
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

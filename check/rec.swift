// rec <display> <x> <y> <w> <h> <out.mp4> : records that part of the display at 2x until its stdin closes or it gets SIGINT.
import AVFoundation
import ScreenCaptureKit
setbuf(stdout, nil)
let a = CommandLine.arguments
final class Out: NSObject, SCStreamOutput, SCStreamDelegate {
    let writer: AVAssetWriter, input: AVAssetWriterInput; var began = false, frames = 0, dropped = 0
    init(_ url: URL, _ w: Int, _ h: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 60_000_000, AVVideoMaxKeyFrameIntervalKey: 30, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        input.expectsMediaDataInRealTime = true; writer.add(input); writer.startWriting()
    }
    func stream(_ s: SCStream, didStopWithError e: Error) { print("stopped \(e)") }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, raw == SCFrameStatus.complete.rawValue else { return }
        if !began { began = true; writer.startSession(atSourceTime: b.presentationTimeStamp); print("began \(Int(Date().timeIntervalSince1970 * 1000))") }
        if input.isReadyForMoreMediaData { input.append(b); frames += 1 } else { dropped += 1 }
    }
}
let sem = DispatchSemaphore(value: 0)
signal(SIGINT, SIG_IGN)
let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global()); source.setEventHandler { sem.signal() }; source.resume()
Task {
    do {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let d = c.displays.first { $0.displayID == UInt32(a[1])! } ?? c.displays[0]
        let f = SCContentFilter(display: d, excludingWindows: []), k = Int(f.pointPixelScale), n = SCStreamConfiguration()
        let r = CGRect(x: Double(a[2])!, y: Double(a[3])!, width: Double(a[4])!, height: Double(a[5])!)
        print("scale \(k)")
        n.sourceRect = r; n.width = Int(r.width) * k; n.height = Int(r.height) * k; n.minimumFrameInterval = CMTime(value: 1, timescale: 60); n.showsCursor = true; n.queueDepth = 8
        n.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange; n.colorSpaceName = CGColorSpace.sRGB; n.captureResolution = .best
        let o = try Out(URL(fileURLWithPath: a[6]), n.width, n.height), s = SCStream(filter: f, configuration: n, delegate: o)
        try s.addStreamOutput(o, type: .screen, sampleHandlerQueue: DispatchQueue(label: "f")); try await s.startCapture()
        DispatchQueue.global().async { sem.wait(); Task { try? await s.stopCapture(); o.input.markAsFinished(); await o.writer.finishWriting(); print("frames \(o.frames) dropped \(o.dropped) \(o.writer.status.rawValue) \(String(describing: o.writer.error))"); exit(0) } }
    } catch { print("error \(error)"); exit(1) }
}
dispatchMain()

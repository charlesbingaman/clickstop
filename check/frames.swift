// frames <movie> <out.jpg> <x> <y> <width> <height> in points: each picture in which the place changes, one below the other.
import AppKit
import AVFoundation

let args = CommandLine.arguments
let screen = NSScreen.main!.frame.width
let place = CGRect(x: Double(args[3])!, y: Double(args[4])!, width: Double(args[5])!, height: Double(args[6])!).insetBy(dx: -14, dy: -14)
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let track = try await asset.loadTracks(withMediaType: .video)[0]
let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output)
reader.startReading()
let context = CIContext()
var last: [UInt8] = [], shots: [(time: Double, change: Double, image: CGImage)] = [], all = 0
while let sample = output.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    all += 1
    let wide = Double(CVPixelBufferGetWidth(buffer)), high = Double(CVPixelBufferGetHeight(buffer)), scale = wide / screen
    let cut = CGRect(x: place.minX * scale, y: high - place.maxY * scale, width: place.width * scale, height: place.height * scale).integral
    guard let image = context.createCGImage(CIImage(cvImageBuffer: buffer), from: cut) else { continue }
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let change = last.isEmpty ? 0 : zip(pixels, last).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(pixels.count)
    last = pixels
    shots.append((CMSampleBufferGetPresentationTimeStamp(sample).seconds, change, image))
}
print("\(args[2]): \(all) pictures in \(String(format: "%.1f", (shots.last?.time ?? 0) - (shots.first?.time ?? 0))) s")
var keep: [Int] = []
for (index, shot) in shots.enumerated() where shot.change > 0.15 { keep += [index - 1, index].filter { $0 >= 0 && !keep.contains($0) } }
keep = Array(keep.prefix(96))
print(keep.map { String(format: "%.3f(%.1f)", shots[$0].time, shots[$0].change) }.joined(separator: " "))
guard let first = shots.first?.image, !keep.isEmpty else { exit(0) }
let columns = 6, rows = (keep.count + columns - 1) / columns, zoom = 1.0
let cell = CGSize(width: Double(first.width) * zoom + 6, height: Double(first.height) * zoom + 18)
let sheet = NSImage(size: CGSize(width: cell.width * Double(columns), height: cell.height * Double(rows)), flipped: true) { area in
    NSColor.darkGray.setFill(); area.fill()
    for (number, index) in keep.enumerated() {
        let at = CGPoint(x: Double(number % columns) * cell.width, y: Double(number / columns) * cell.height)
        NSImage(cgImage: shots[index].image, size: .zero).draw(in: CGRect(x: at.x, y: at.y, width: cell.width - 6, height: cell.height - 18), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        (String(format: "%.3f", shots[index].time) as NSString).draw(at: CGPoint(x: at.x + 2, y: at.y + cell.height - 17), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 11)])
    }
    return true
}
let bitmap = NSBitmapImageRep(cgImage: sheet.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
try bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!.write(to: URL(fileURLWithPath: args[2]))

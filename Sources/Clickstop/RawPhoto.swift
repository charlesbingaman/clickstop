import CoreImage
import CoreVideo
import Foundation
import Library
import LiveTools
import Metal

/// A RAW with the light its sensor saw, ready to be finished in any exposure and white balance. The first picture of it takes some tenths
/// of a second, each one after that a few thousandths, so it follows a finger. The file is only read.
final class RawPhoto: @unchecked Sendable {
    let file: URL
    let light: RawLight
    private let look: CameraLook
    private let colors: CGColorSpace
    /// As large as the picture for the screen that it was opened with.
    private let screen: Sheet
    private let lock = NSLock()
    /// Every pixel. It takes 360 MB for 45 megapixels, so only the photo on show has it.
    private var full: Sheet?

    /// Light in half floats, in the wide colors of BT.2020.
    private struct Sheet {
        let buffer: CVPixelBuffer
        let texture: any MTLTexture
        var width: Int { texture.width }
        var height: Int { texture.height }
    }

    /// Reads the white balance alone, which takes a thousandth of a second. Nil if the camera's notes do not have it.
    static func light(of file: URL) -> RawLight? {
        guard PhotoKinds.isRaw(file), let notes = PhotoFile(lightOf: file), let neutral = notes.neutral else { return nil }
        return RawLight(camera: notes.facts.camera, neutral: neutral)
    }

    /// - Parameter shown: the camera's own picture of it, as large as the screen needs. Its look is learned from that.
    /// - Parameter places: how many it compares along the longer side.
    init?(_ file: URL, shown: Picture, places: Int = 240) {
        guard PhotoKinds.isRaw(file), let engine = RawEngine.shared, let raw = Self.filter(file),
              let screen = Self.sheet(raw, shown.width, shown.height, engine) else { return nil }
        let place = raw.neutralChromaticity
        let light = Self.light(of: file) ?? RawLight(camera: PhotoFile(file)?.facts.camera, chromaticity: Chromaticity(x: place.x, y: place.y))
        guard let look = Self.look(screen, shown, places, engine) else { return nil }
        (self.file, self.light, self.look, self.screen) = (file, light, look, screen)
        colors = shown.colors ?? CGColorSpace(name: CGColorSpace.sRGB)!
    }

    private static func filter(_ file: URL) -> CIRAWFilter? {
        guard let raw = CIRAWFilter(imageURL: file), raw.nativeSize.width > 0 else { return nil }
        // Light as it is: the camera's own curve comes later, and nothing is cut off before.
        (raw.boostAmount, raw.isGamutMappingEnabled) = (0, false)
        return raw
    }

    /// Nil if the RAW has another shape than the camera's picture of it.
    private static func sheet(_ raw: CIRAWFilter, _ width: Int, _ height: Int, _ engine: RawEngine) -> Sheet? {
        let long = max(raw.nativeSize.width, raw.nativeSize.height)
        raw.scaleFactor = Float(min(1, Double(max(width, height)) / long))
        guard let image = raw.outputImage, image.extent.width > 1, image.extent.height > 1 else { return nil }
        let across = Double(width) / image.extent.width, down = Double(height) / image.extent.height
        guard abs(across / down - 1) < 0.01, let buffer = Picture.buffer(width, height, kCVPixelFormatType_64RGBAHalf, nil) else { return nil }
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        let placed = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY).concatenating(CGAffineTransform(scaleX: across, y: down)))
        engine.context.render(placed.clampedToExtent(), to: buffer, bounds: area, colorSpace: RawEngine.wide)
        return engine.texture(buffer, .rgba16Float).map { Sheet(buffer: buffer, texture: $0) }
    }

    /// Learns it from the same places of both pictures.
    private static func look(_ sheet: Sheet, _ shown: Picture, _ places: Int, _ engine: RawEngine) -> CameraLook? {
        let step = max(1, max(sheet.width, sheet.height) / places)
        let (width, height) = (sheet.width / step, sheet.height / step)
        // A third of the way between, so that fine detail does not count for more than it is.
        let (wide, high) = (min(width * 3, sheet.width), min(height * 3, sheet.height))
        guard let shown = shown.unpacked, let light = engine.floats(CIImage(cvPixelBuffer: sheet.buffer, options: [.colorSpace: RawEngine.wide]), wide, high, RawEngine.wide),
              let levels = engine.floats(CIImage(cvPixelBuffer: shown.buffer, options: [.colorSpace: RawEngine.wide]), wide, high, RawEngine.wide) else { return nil }
        func picked(_ all: [Float]) -> [SIMD3<Float>] {
            (0..<width * height).map { index in
                let at = ((index / width * high / height + high / height / 2) * wide + index % width * wide / width + wide / width / 2) * 4
                return SIMD3(all[at], all[at + 1], all[at + 2])
            }
        }
        return CameraLook(light: picked(light), shown: picked(levels), width: width, height: height)
    }

    // MARK: Finishing

    /// The photo as it is adjusted.
    /// - Parameters:
    ///   - size: of the camera's picture that it stands for: the one for the screen or the full one. Nil comes back for any other.
    ///   - staysReady: keeps every pixel in memory for the next change.
    func finished(_ adjustment: PhotoAdjustment, size: CGSize, staysReady: Bool = false) -> Picture? {
        guard let engine = RawEngine.shared, let sheet = sheet(size, engine, staysReady) else { return nil }
        let wanted = adjustment.crop?.size(of: size) ?? size, start = adjustment.crop?.area.origin ?? .zero
        let (wide, high) = (min(Int(wanted.width), sheet.width), min(Int(wanted.height), sheet.height))
        let x = min(Int((start.x * size.width).rounded()), sheet.width - wide) / 2 * 2, y = min(Int((start.y * size.height).rounded()), sheet.height - high) / 2 * 2
        guard let result = Picture.buffer(wide, high, kCVPixelFormatType_32BGRA, colors) else { return nil }
        let change = adjustment.balance.map { light.change(to: $0) }
        guard engine.finish(sheet.texture, look, change, exposure: adjustment.exposure, x, y, into: result) else { return nil }
        return Picture(result)
    }

    private func sheet(_ size: CGSize, _ engine: RawEngine, _ staysReady: Bool) -> Sheet? {
        let (width, height) = (Int(size.width), Int(size.height))
        if screen.width == width, screen.height == height { return screen }
        lock.lock()
        defer { lock.unlock() }
        if let full, full.width == width, full.height == height { return full }
        guard width > screen.width, let raw = Self.filter(file), let sheet = Self.sheet(raw, width, height, engine) else { return nil }
        if staysReady { full = sheet }
        return sheet
    }

    func dropFull() {
        lock.lock()
        full = nil
        lock.unlock()
    }

    /// The light around a place as it was shot, for finding a white balance. In the wide colors of BT.2020.
    func color(at place: CGPoint) -> SIMD3<Double>? {
        CVPixelBufferLockBaseAddress(screen.buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(screen.buffer, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(screen.buffer) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(screen.buffer), reach = 4
        let (x, y) = (Int(place.x * Double(screen.width)), Int(place.y * Double(screen.height)))
        var (sum, count) = (SIMD3<Double>.zero, 0.0)
        for y in max(0, y - reach)...max(0, min(screen.height - 1, y + reach)) {
            for x in max(0, x - reach)...max(0, min(screen.width - 1, x + reach)) {
                func level(_ index: Int) -> Double { Self.number(start.load(fromByteOffset: y * row + x * 8 + index * 2, as: UInt16.self)) }
                sum += SIMD3(level(0), level(1), level(2))
                count += 1
            }
        }
        return count > 0 ? sum / count : nil
    }

    /// A half float. Swift has none of its own on Macs with Intel.
    private static func number(_ half: UInt16) -> Double {
        let power = Int(half >> 10 & 0x1F), part = Double(half & 0x3FF) / 1024, sign = half >> 15 == 1 ? -1.0 : 1
        return power == 0 ? sign * part * exp2(-14) : power == 31 ? 0 : sign * (1 + part) * exp2(Double(power - 15))
    }
}

/// The part of the graphics card that finishes RAWs. Nil on a Mac that cannot.
private final class RawEngine: @unchecked Sendable {
    static let shared = RawEngine()
    static let wide = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)!

    let context: CIContext
    private let device: any MTLDevice, queue: any MTLCommandQueue, pipeline: any MTLComputePipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let function = try? device.makeLibrary(source: Self.source, options: nil).makeFunction(name: "finish"),
              let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
        context = CIContext(mtlCommandQueue: queue, options: [.workingColorSpace: Self.wide, .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false])
    }

    func texture(_ buffer: CVPixelBuffer, _ format: MTLPixelFormat) -> (any MTLTexture)? {
        guard let surface = Picture(buffer).surface else { return nil }
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer), mipmapped: false)
        shape.usage = [.shaderRead, .shaderWrite]
        return device.makeTexture(descriptor: shape, iosurface: surface, plane: 0)
    }

    /// The picture at another size, with four numbers for each pixel from the top left.
    func floats(_ image: CIImage, _ width: Int, _ height: Int, _ colors: CGColorSpace) -> [Float]? {
        let scale = CGAffineTransform(scaleX: Double(width) / image.extent.width, y: Double(height) / image.extent.height)
        var numbers = [Float](repeating: 0, count: width * height * 4)
        numbers.withUnsafeMutableBytes { memory in
            context.render(image.clampedToExtent().transformed(by: scale, highQualityDownsample: true), toBitmap: memory.baseAddress!, rowBytes: width * 16,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAf, colorSpace: colors)
        }
        return numbers
    }

    /// In the same order as in the program below.
    private struct Settings {
        var red: SIMD4<Float>, green: SIMD4<Float>, blue: SIMD4<Float>
        var origin: SIMD2<UInt32>, map: SIMD2<UInt32>
        var side: UInt32, steps: UInt32
    }

    func finish(_ light: any MTLTexture, _ look: CameraLook, _ change: ColorMatrix?, exposure: Double, _ x: Int, _ y: Int, into buffer: CVPixelBuffer) -> Bool {
        let gain = exp2(exposure), rows = change?.rows ?? [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)]
        func row(_ index: Int) -> SIMD4<Float> { SIMD4(Float(rows[index].x * gain), Float(rows[index].y * gain), Float(rows[index].z * gain), 0) }
        var settings = Settings(red: row(0), green: row(1), blue: row(2), origin: SIMD2(UInt32(x), UInt32(y)),
                                map: SIMD2(UInt32(look.mapWidth), UInt32(look.mapHeight)), side: UInt32(CameraLook.side), steps: UInt32(CameraLook.steps))
        guard let target = texture(buffer, .bgra8Unorm), let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return false }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(light, index: 0)
        encoder.setTexture(target, index: 1)
        encoder.setBytes(&settings, length: MemoryLayout<Settings>.stride, index: 0)
        for (index, numbers) in [look.curve, look.cube, look.map].enumerated() {
            guard let memory = device.makeBuffer(bytes: numbers, length: numbers.count * 4) else {
                encoder.endEncoding()
                return false
            }
            encoder.setBuffer(memory, offset: 0, index: index + 1)
        }
        let wide = pipeline.threadExecutionWidth, high = pipeline.maxTotalThreadsPerThreadgroup / wide
        encoder.dispatchThreadgroups(MTLSize(width: (target.width + wide - 1) / wide, height: (target.height + high - 1) / high, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: wide, height: high, depth: 1))
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed
    }

    /// The same as CameraLook.shown, for every pixel. It is compiled when it is first needed, so that the app builds without Metal's own tools.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Settings { float4 red, green, blue; uint2 origin, map; uint side, steps; };

    kernel void finish(texture2d<float, access::read> light [[texture(0)]], texture2d<float, access::write> target [[texture(1)]],
                       constant Settings &s [[buffer(0)]], constant float *curve [[buffer(1)]], constant float4 *cube [[buffer(2)]],
                       constant float *map [[buffer(3)]], uint2 at [[thread_position_in_grid]]) {
        if (at.x >= target.get_width() || at.y >= target.get_height()) return;
        uint2 from = at + s.origin;
        float2 cell = clamp((float2(from) + 0.5) / float2(light.get_width(), light.get_height()) * float2(s.map) - 0.5, 0.0, float2(s.map) - 1.0);
        uint2 low = min(uint2(cell), s.map - 2);
        float2 part = cell - float2(low);
        uint row = low.y * s.map.x + low.x;
        float stops = mix(mix(map[row], map[row + 1], part.x), mix(map[row + s.map.x], map[row + s.map.x + 1], part.x), part.y);

        float3 seen = light.read(from).rgb * exp2(stops);
        float3 lit = clamp(float3(dot(s.red.rgb, seen), dot(s.green.rgb, seen), dot(s.blue.rgb, seen)), 0.0, 8.0);
        float3 place = log2(1.0 + lit * 64.0) / log2(513.0);

        float3 step = place * float(s.steps), color;
        for (uint i = 0; i < 3; i++) {
            uint first = min(uint(step[i]), s.steps - 1);
            color[i] = mix(curve[first], curve[first + 1], step[i] - float(first));
        }
        float3 node = place * float(s.side - 1);
        uint3 base = min(uint3(node), s.side - 2);
        float3 f = node - float3(base);
        uint n = s.side, b = base.x + n * (base.y + n * base.z);
        float3 near = mix(mix(cube[b].rgb, cube[b + 1].rgb, f.x), mix(cube[b + n].rgb, cube[b + n + 1].rgb, f.x), f.y);
        uint c = b + n * n;
        float3 far = mix(mix(cube[c].rgb, cube[c + 1].rgb, f.x), mix(cube[c + n].rgb, cube[c + n + 1].rgb, f.x), f.y);
        target.write(float4(saturate(color + mix(near, far, f.z)), 1.0), at);
    }
    """
}

/// Opens RAWs one after the other, away from the main thread, and keeps the last few.
actor RawRoom {
    static let shared = RawRoom()
    private var kept: [RawPhoto] = []
    /// Each takes about 65 MB.
    private let most = 5
    private var refused: Set<URL> = []

    /// Nil if macOS cannot open it, or if nobody waits for it any more.
    func open(_ file: URL, shown: Picture) -> RawPhoto? {
        if let index = kept.firstIndex(where: { $0.file == file }) {
            let photo = kept.remove(at: index)
            kept.append(photo)
            return photo
        }
        guard !Task.isCancelled, !refused.contains(file) else { return nil }
        guard let photo = autoreleasepool(invoking: { RawPhoto(file, shown: shown) }) else {
            refused.insert(file)
            return nil
        }
        kept.append(photo)
        if kept.count > most { kept.removeFirst() }
        return photo
    }

    func has(_ file: URL) -> Bool { kept.contains { $0.file == file } }
    func forget() { kept = [] }
}

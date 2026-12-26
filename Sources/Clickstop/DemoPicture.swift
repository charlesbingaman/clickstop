import CameraSimulator
import Cameras
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Ingest
import LiveTools

/// A moving test picture for running without a camera.
enum DemoPicture {
    /// Two days of photos: an evening, then a morning and an afternoon with a long break between them.
    static func card() -> [SimulatedCamera.StoredFile] {
        let day = 86_400.0, today = (CameraClock.now.timeIntervalSince1970 / day).rounded(.down) * day - day
        let flurries: [(start: Double, minutes: Double, count: Int)] = [(-6 * 3600, 70, 14), (8 * 3600, 120, 32), (14.5 * 3600, 120, 26)]
        let scene = practice.flatMap { CIImage(contentsOf: $0) }
        var number = 0
        var files: [SimulatedCamera.StoredFile] = []
        for flurry in flurries {
            for index in 0..<flurry.count {
                number += 1
                // Uneven steps, as in real life.
                let part = (Double(index) + 0.4 * sin(Double(index) * 2.4)) / Double(flurry.count - 1)
                let phase = Double(number) * 0.35
                func picture(_ width: Int) -> Data { scene.map { view(of: $0, width: width, look: .closer(phase)) } ?? jpeg(width: width, phase: phase) }
                files.append(.init(name: String(format: "IMG_%04d.JPG", number),
                                   taken: Date(timeIntervalSince1970: (today + flurry.start + max(0, part) * flurry.minutes * 60).rounded()),
                                   data: picture(900), thumbnail: picture(240)))
            }
        }
        files.append(.init(name: "MVI_0099.MP4", taken: Date(timeIntervalSince1970: today + 9 * 3600), data: Data([0, 0, 3, 0xE8] + "ftyp".utf8) + Data(count: 992)))
        return files
    }

    /// How the settings change the picture, so that dials, focusing and zoom can be tried without a camera.
    struct Look: Equatable {
        var exposure = 0.0
        /// Above zero is warm.
        var warmth = 0.0
        /// As a part of the picture's height.
        var blur = 0.0
        var zoom = 1.0
        var corner = CGPoint.zero

        init() {}

        /// Another part of the scene, as if someone had gone around it.
        static func closer(_ phase: Double) -> Look {
            var look = Look()
            look.zoom = 1.6 - 0.6 * cos(phase * 0.7)
            let room = 1 - 1 / look.zoom
            look.corner = CGPoint(x: room * (0.5 + 0.5 * sin(phase)), y: room * (0.5 + 0.5 * cos(phase * 1.3)))
            return look
        }

        init(showing status: CameraStatus) {
            let start: [CameraSetting: SettingValue] = [
                .shutterSpeed: SettingValue("1/125", amount: 1 / 125), .aperture: SettingValue("f/5.6", amount: 5.6), .iso: SettingValue("100", amount: 100),
            ]
            for (setting, value) in start {
                if let now = status.inUse(setting)?.stops(in: setting), let then = value.stops(in: setting) { exposure += now - then }
            }
            // The light of the demo is 5200 kelvin.
            if status.values[.whiteBalance]?.name == "Kelvin", let kelvin = status.values[.kelvin]?.amount { warmth = log2(kelvin / 5200) }
        }

        init(of camera: SimulatedCamera, showing status: CameraStatus) async {
            self.init(showing: status)
            blur = min(Double(abs(await camera.lens - 100)) * 0.004, 0.12)
            zoom = Double(await camera.zoomFactor)
            corner = await camera.zoomCorner
            corner = CGPoint(x: corner.x / 8192, y: corner.y / 5464)
        }
    }

    /// `--demo-photos <folder>` puts the JPEGs in a folder, in the order of their names, in front of the simulated
    /// camera in place of the drawing: the next one after each shot.
    static let scenes: [URL] = {
        let arguments = Sandbox.arguments
        guard let index = arguments.firstIndex(of: "--demo-photos"), arguments.indices.contains(index + 1) else { return [] }
        let folder = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["jpg", "jpeg"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }()
    /// What the simulated camera sees without that: a photo that comes with the app. The drawing is for tests, which have none.
    static let practice = Bundle.main.url(forResource: "scene", withExtension: "jpg", subdirectory: "Practice")
    private static let painter = CIContext()

    /// The first thing it shows.
    static func start(width: Int) -> Data {
        guard scenes.isEmpty, let practice, let scene = CIImage(contentsOf: practice) else { return jpeg(width: width, phase: 0) }
        return view(of: scene, width: width, look: Look())
    }

    /// How the simulated camera is held, as the turn that makes its picture upright: `--demo-vertical` with the grip on top, and
    /// `--demo-turning` another way every eight seconds.
    static func held(after time: Duration) -> LiveTurn {
        let arguments = Sandbox.arguments
        if arguments.contains("--demo-vertical") { return .right }
        return arguments.contains("--demo-turning") ? [LiveTurn.none, .right, .none, .left][Int(time / .seconds(8)) % 4] : .none
    }

    /// What a camera that is held vertically sees of a scene: an upright part of it, lying on its side.
    static func lying(_ scene: CIImage, _ turn: LiveTurn) -> CIImage {
        guard turn.isSideways else { return scene }
        let all = scene.extent, width = min(all.width, all.height * 2 / 3), height = min(all.height, all.width * 1.5)
        return scene.cropped(to: all.insetBy(dx: (all.width - width) / 2, dy: (all.height - height) / 2)).oriented(turn == .right ? .left : .right)
    }

    /// A photo as the live view shows it: filling the camera's 3:2 picture, in the light and zoom that are set.
    static func view(of scene: CIImage, width: Int, look: Look) -> Data {
        let size = CGSize(width: width, height: width * 2 / 3)
        let zoom = look.zoom
        let scale = max(size.width / scene.extent.width, size.height / scene.extent.height) * zoom
        var picture = scene.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let left = zoom > 1 ? look.corner.x * picture.extent.width : (picture.extent.width - size.width) / 2
        let bottom = zoom > 1 ? (1 - look.corner.y) * picture.extent.height - size.height : (picture.extent.height - size.height) / 2
        picture = picture.transformed(by: CGAffineTransform(translationX: -left - picture.extent.minX, y: -bottom - picture.extent.minY))
        if look.blur > 0 { picture = picture.clampedToExtent().applyingGaussianBlur(sigma: look.blur * size.height / 3) }
        // The photo is right at the demo's first settings, so only what is changed from there shows.
        picture = picture.applyingFilter("CIExposureAdjust", parameters: ["inputEV": look.exposure])
        if look.warmth != 0 {
            let red = pow(2, look.warmth / 2.2)
            picture = picture.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: red, y: 0, z: 0, w: 0),
                                                                          "inputBVector": CIVector(x: 0, y: 0, z: 1 / red, w: 0)])
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        return painter.jpegRepresentation(of: picture.cropped(to: CGRect(origin: .zero, size: size)), colorSpace: space) ?? Data()
    }

    /// - Parameter turn: what makes the picture upright.
    static func jpeg(width: Int, phase: Double, look: Look = Look(), turn: LiveTurn = .none) -> Data {
        let height = width * 2 / 3
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return Data() }
        var w = Double(width), h = Double(height)
        func color(_ red: Double, _ green: Double, _ blue: Double) -> CGColor {
            let light = pow(2, look.exposure / 2.2), warm = pow(2, look.warmth / 2.2)
            return CGColor(red: min(red * light * warm, 1), green: min(green * light, 1), blue: min(blue * light / warm, 1), alpha: 1)
        }
        let ground = color(0.18, 0.18, 0.18)
        context.setFillColor(ground)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        // The camera counts from the top, this canvas from the bottom.
        context.scaleBy(x: look.zoom, y: look.zoom)
        if look.zoom > 1 { context.translateBy(x: -look.corner.x * w, y: -(1 - look.corner.y - 1 / look.zoom) * h) }
        if turn.isSideways {
            context.concatenate(turn == .right ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: w, ty: 0) : CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: h))
            swap(&w, &h)
        }
        func disc(_ middle: CGPoint, _ size: Double, _ fill: CGColor) {
            let soft = max(look.blur * h, 0.5), radius = size / 2
            let clear = fill.copy(alpha: 0)!
            guard let fade = CGGradient(colorsSpace: context.colorSpace, colors: [fill, fill, clear] as CFArray,
                                        locations: [0, max(0, (radius - soft) / (radius + soft)), 1]) else { return }
            context.drawRadialGradient(fade, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: radius + soft, options: [])
        }
        disc(CGPoint(x: w / 2 + cos(phase) * w * 0.25, y: h / 2), h * 0.4, color(0.95, 0.62, 0.3))
        // A gray card, for the white balance.
        disc(CGPoint(x: w * 0.12, y: h * 0.82), h * 0.16, color(0.5, 0.5, 0.5))
        guard let image = context.makeImage() else { return Data() }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }
}

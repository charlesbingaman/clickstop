/// A Canon camera by its name, with what differs between models. Everything else the camera says itself when it connects.
public struct CameraModel: Sendable, Equatable {
    /// How far a model can be controlled, and what is known about it.
    public enum Support: Sendable, CaseIterable {
        /// Used with this app and a real camera.
        case tried
        /// Takes the same commands as the tried ones, by what others have written down. Nobody has tried it with this app.
        case untried
        /// The mirrorless EOS M. They are led in another way, and that has only been tried with a simulated camera.
        case compact
        /// From before 2009. The computer can take single photos with them, always with autofocus.
        case old
        /// It has no command for taking a photo.
        case notControllable
    }

    /// As Canon writes it, without "Canon".
    public let name: String
    /// What else it is called: by the camera itself, or in other parts of the world.
    public let otherNames: [String]
    /// The largest photo in pixels, which is also what the camera counts focus places in.
    public let width: Int, height: Int
    public let support: Support

    private init(_ name: String, _ width: Int, _ height: Int, _ support: Support = .untried, also otherNames: [String] = []) {
        (self.name, self.width, self.height, self.support, self.otherNames) = (name, width, height, support, otherNames)
    }

    /// - Parameter reported: as the camera or a photo names it, such as "Canon EOS R6m2" or "Canon EOS REBEL T7i".
    public static func canon(_ reported: String) -> CameraModel? { byName[key(reported)] }

    /// Whether it is an EOS M, also one that is not in the list.
    public static func isCompact(_ reported: String) -> Bool {
        canon(reported).map { $0.support == .compact } ?? key(reported).hasPrefix("eos m")
    }

    /// Cameras write "Rebel" and "REBEL", and some add "DIGITAL".
    private static func key(_ name: String) -> String {
        var key = name.lowercased()
        if key.hasPrefix("canon ") { key.removeFirst(6) }
        if key.hasSuffix(" digital") { key.removeLast(8) }
        return key
    }

    private static let byName: [String: CameraModel] = Dictionary(
        canon.flatMap { model in ([model.name] + model.otherNames).map { (key($0), model) } }, uniquingKeysWith: { first, _ in first })

    /// Sizes are from Canon's specifications. docs/cameras/canon.md says what is known about each, and how.
    public static let canon: [CameraModel] = [
        .init("EOS R5", 8192, 5464, .tried),
        .init("EOS R1", 6000, 4000),
        .init("EOS R3", 6000, 4000),
        .init("EOS R5 Mark II", 8192, 5464, also: ["EOS R5m2"]),
        .init("EOS R5 C", 8192, 5464, .tried, also: ["EOS R5C"]),
        .init("EOS R6 Mark III", 6960, 4640, also: ["EOS R6m3"]),
        .init("EOS R6 Mark II", 6000, 4000, also: ["EOS R6m2"]),
        .init("EOS R6", 5472, 3648),
        .init("EOS R7", 6960, 4640),
        .init("EOS R8 Mark II", 6000, 4000, also: ["EOS R8m2"]),
        .init("EOS R8", 6000, 4000),
        .init("EOS R10", 6000, 4000),
        .init("EOS R50 V", 6000, 4000),
        .init("EOS R50", 6000, 4000),
        .init("EOS R100", 6000, 4000),
        .init("EOS R", 6720, 4480, also: ["EOS Ra"]),
        .init("EOS RP", 6240, 4160),
        .init("EOS-1D X Mark III", 5472, 3648),
        .init("EOS-1D X Mark II", 5472, 3648),
        .init("EOS-1D X", 5184, 3456, also: ["EOS-1D C"]),
        .init("EOS-1D Mark IV", 4896, 3264),
        .init("EOS 5DS R", 8688, 5792, .tried),
        .init("EOS 5DS", 8688, 5792),
        .init("EOS 5D Mark IV", 6720, 4480),
        .init("EOS 5D Mark III", 5760, 3840),
        .init("EOS 5D Mark II", 5616, 3744),
        .init("EOS 6D Mark II", 6240, 4160),
        .init("EOS 6D", 5472, 3648),
        .init("EOS 7D Mark II", 5472, 3648),
        .init("EOS 7D", 5184, 3456),
        .init("EOS 90D", 6960, 4640),
        .init("EOS 80D", 6000, 4000),
        .init("EOS 70D", 5472, 3648),
        .init("EOS 60D", 5184, 3456, also: ["EOS 60Da"]),
        .init("EOS 50D", 4752, 3168),
        .init("EOS 77D", 6000, 4000, also: ["EOS 9000D"]),
        .init("EOS 850D", 6000, 4000, also: ["EOS Rebel T8i", "EOS Kiss X10i"]),
        .init("EOS 800D", 6000, 4000, also: ["EOS Rebel T7i", "EOS Kiss X9i"]),
        .init("EOS 760D", 6000, 4000, also: ["EOS Rebel T6s", "EOS 8000D"]),
        .init("EOS 750D", 6000, 4000, also: ["EOS Rebel T6i", "EOS Kiss X8i"]),
        .init("EOS 700D", 5184, 3456, also: ["EOS Rebel T5i", "EOS Kiss X7i"]),
        .init("EOS 650D", 5184, 3456, also: ["EOS Rebel T4i", "EOS Kiss X6i"]),
        .init("EOS 600D", 5184, 3456, also: ["EOS Rebel T3i", "EOS Kiss X5"]),
        .init("EOS 550D", 5184, 3456, also: ["EOS Rebel T2i", "EOS Kiss X4"]),
        .init("EOS 500D", 4752, 3168, also: ["EOS Rebel T1i", "EOS Kiss X3"]),
        .init("EOS 250D", 6000, 4000, also: ["EOS Rebel SL3", "EOS 200D II", "EOS Kiss X10"]),
        .init("EOS 200D", 6000, 4000, also: ["EOS Rebel SL2", "EOS Kiss X9"]),
        .init("EOS 100D", 5184, 3456, also: ["EOS Rebel SL1", "EOS Kiss X7"]),
        .init("EOS 2000D", 6000, 4000, also: ["EOS Rebel T7", "EOS 1500D", "EOS Kiss X90"]),
        .init("EOS 1300D", 5184, 3456, also: ["EOS Rebel T6", "EOS Kiss X80"]),
        .init("EOS 1200D", 5184, 3456, also: ["EOS Rebel T5", "EOS Kiss X70", "EOS Hi"]),
        .init("EOS 1100D", 4272, 2848, also: ["EOS Rebel T3", "EOS Kiss X50"]),
        .init("EOS 4000D", 5184, 3456, also: ["EOS Rebel T100", "EOS 3000D"]),
        .init("EOS M6 Mark II", 6960, 4640, .compact, also: ["EOS M6m2"]),
        .init("EOS M50 Mark II", 6000, 4000, .compact, also: ["EOS M50m2", "EOS Kiss M2"]),
        .init("EOS M50", 6000, 4000, .compact, also: ["EOS Kiss M"]),
        .init("EOS M200", 6000, 4000, .compact),
        .init("EOS M100", 6000, 4000, .compact),
        .init("EOS M10", 5184, 3456, .compact),
        .init("EOS M6", 6000, 4000, .compact),
        .init("EOS M5", 6000, 4000, .compact),
        .init("EOS M3", 6000, 4000, .compact),
        .init("EOS M2", 5184, 3456, .compact),
        .init("EOS 40D", 3888, 2592, .old),
        .init("EOS 450D", 4272, 2848, .old, also: ["EOS Rebel XSi", "EOS Digital Rebel XSi", "EOS Kiss X2", "EOS Kiss Digital X2"]),
        .init("EOS 1000D", 3888, 2592, .old, also: ["EOS Rebel XS", "EOS Digital Rebel XS", "EOS Kiss F", "EOS Kiss Digital F"]),
        .init("EOS M", 5184, 3456, .notControllable),
    ]
}

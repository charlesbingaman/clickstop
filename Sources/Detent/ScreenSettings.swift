import Cameras
import Foundation
import LiveTools
import Shoots

/// Lines drawn over the picture to help with composition.
enum GuideLines: String, Codable {
    case thirds = "Thirds", golden = "Golden", center = "Center", diagonal = "Diagonal"
    /// The lines the user has placed.
    case custom = "Custom"

    static let presets: [GuideLines] = [.thirds, .golden, .center, .diagonal]

    var lines: [GuideLine] {
        func cross(at places: [Double]) -> [GuideLine] { places.map(GuideLine.vertical) + places.map(GuideLine.horizontal) }
        switch self {
        case .thirds: return cross(at: [1 / 3, 2 / 3])
        case .golden: return cross(at: [0.382, 0.618])
        case .center: return cross(at: [0.5])
        case .diagonal:
            return [GuideLine(from: CGPoint(x: 0.2, y: 0.2), to: CGPoint(x: 0.8, y: 0.8)),
                    GuideLine(from: CGPoint(x: 0.2, y: 0.8), to: CGPoint(x: 0.8, y: 0.2))]
        case .custom: return []
        }
    }
}

/// Shows how the picture will look in another shape. The photo itself is not cut.
enum CropPreview: String, Codable, CaseIterable {
    case full = "Full", square = "1:1", portrait = "4:5", wide = "16:9"

    var ratio: Double? {
        switch self {
        case .full: return nil
        case .square: return 1
        case .portrait: return 0.8
        case .wide: return 16.0 / 9
        }
    }
}

struct ScreenChoices: Codable, Equatable {
    var layout = PanelLayout.photosLeft
    var sizes = PanelSizes()
    var tools = ImageTools()
    var showsHistogram = true
    var showsGuides = true
    var guides = GuideLines.thirds
    var crop = CropPreview.full
    var showsLastPhoto = false
    var isMirrored = false
    var usesAutofocus = true
    var showsFocus = true
    var lines: [GuideLine] = []
    var markSets = MarkSet.standard
    var cull = CullChoices()
    var dials = CameraSetting.standardDials

    init() {}

    /// Choices saved by an older version lack the newer ones, which then keep their defaults.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        layout = read(.layout, layout)
        sizes = read(.sizes, sizes)
        tools = read(.tools, tools)
        showsHistogram = read(.showsHistogram, showsHistogram)
        showsGuides = read(.showsGuides, showsGuides)
        guides = read(.guides, guides)
        crop = read(.crop, crop)
        showsLastPhoto = read(.showsLastPhoto, showsLastPhoto)
        isMirrored = read(.isMirrored, isMirrored)
        usesAutofocus = read(.usesAutofocus, usesAutofocus)
        showsFocus = read(.showsFocus, showsFocus)
        lines = read(.lines, lines)
        dials = read(.dials, dials)
        let sets = read(.markSets, markSets)
        if !sets.isEmpty { markSets = Array(sets.prefix(MarkSet.most)) }
        cull = read(.cull, cull)
    }
}

/// How the shooting screen is arranged, kept between launches.
@MainActor
final class ScreenSettings: ObservableObject {
    private static let key = "screen"
    private let defaults = UserDefaults.standard

    @Published var choices: ScreenChoices {
        didSet {
            guard choices != oldValue, let data = try? JSONEncoder().encode(choices) else { return }
            defaults.set(data, forKey: Self.key)
        }
    }

    @Published var isEditingLines = false
    /// The marking button that is being set up on a photo.
    @Published var editedMarkSet: Int?
    @Published var selectedLine: UUID?
    /// How large the live view is drawn, for angles.
    var pictureSize = CGSize(width: 900, height: 600)

    init() {
        choices = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(ScreenChoices.self, from: $0) } ?? ScreenChoices()
    }
}

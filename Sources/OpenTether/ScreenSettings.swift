import Foundation
import LiveTools

/// Lines drawn over the picture to help with composition.
enum GuideLines: String, Codable, CaseIterable {
    case thirds = "Thirds", golden = "Golden", center = "Center", diagonal = "Diagonal"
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

    init() {
        choices = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(ScreenChoices.self, from: $0) } ?? ScreenChoices()
    }
}

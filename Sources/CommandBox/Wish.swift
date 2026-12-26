import Assist
import Cameras
import Foundation
import Shoots
import Shortcuts

/// Something that can be done from the command box.
public enum Wish: Equatable, Sendable {
    /// What voice control understands, too: "f8, ISO 100 and take a photo".
    case orders([SpokenCommand])
    case command(KeyCommand)
    /// To a state, and not back and forth: "hide the grid".
    case turn(KeyCommand, Bool)
    case series(SeriesPlan)
    /// Opens the panel for it, filled in, and takes no photo yet.
    case setUp(SeriesPlan)
    case newShoot(String)
    /// As it is typed into the library's search.
    case find(String)
    case value(CameraSetting, SettingValue)
    /// Goes on in the box, with the values of this setting.
    case choose(CameraSetting)
    /// Writes an example into the box.
    case type(String)
    /// Something that only the app knows, by its name there.
    case entry(String)
    /// A page of the manual.
    case page(String)

    /// The command that does the same, whose key is worth learning.
    public var command: KeyCommand? {
        switch self {
        case .command(let command), .turn(let command, _): command
        case .orders(let orders) where orders.count == 1:
            switch orders[0] {
            case .shoot: .takePhoto
            case .latest: .newestPhoto
            case .showLiveView: .liveView
            case .showPhotos: .library
            case .makeReference: .useReference
            case .findFlaws: .findFlaws
            case .stopListening: .voice
            case .nextSet(nil): .newSet
            case .act(let action): Self.command(for: action)
            default: nil
            }
        default: nil
        }
    }

    private static func command(for action: MarkAction) -> KeyCommand? {
        switch action {
        case .flag(.pick): .pick
        case .flag(.reject): .reject
        case .clear: .clearMarks
        case .stars(let count): KeyCommand.stars.indices.contains(count) ? KeyCommand.stars[count] : nil
        case .color(let color): color.flatMap { [.red: .red, .yellow: .yellow, .green: .green, .blue: .blue, .purple: .purple][$0] }
        case .next: .nextPhoto
        case .previous: .previousPhoto
        case .nextGroup: .nextGroup
        case .previousGroup: .previousGroup
        case .zoom: .zoom
        case .compare: .compare
        default: nil
        }
    }

    /// For the list: "Aperture f/2.8", "Turn on Focus Peaking".
    public var words: String {
        switch self {
        case .orders(let orders): Self.words(orders)
        case .command(let command): CommandName.of(command)?.title ?? command.title
        case .turn(let command, let isOn): "Turn \(isOn ? "on" : "off") \(CommandName.of(command)?.title ?? command.title)"
        case .series(let plan): SeriesWords.words(for: plan)
        case .setUp: "Check it in the Series panel first"
        case .newShoot(let name): "New shoot \u{201C}\(name)\u{201D}"
        case .find(let text): "Find photos: \(text)"
        case .value(let setting, let value): "\(CommandName.title(of: setting)) \(value.name)"
        case .choose(let setting): CommandName.title(of: setting)
        case .entry(let name), .page(let name), .type(let name): name
        }
    }

    /// Ten photos are one thing to do, not ten.
    private static func words(_ orders: [SpokenCommand]) -> String {
        var parts: [String] = [], photos = 0
        for (place, order) in orders.enumerated() {
            if order == .shoot {
                photos += 1
                if orders.dropFirst(place + 1).first != .shoot {
                    parts.append(photos == 1 ? "Take photo" : "Take \(photos) photos")
                    photos = 0
                }
            } else { parts.append(order.boxWords) }
        }
        return parts.joined(separator: ", ")
    }
}

extension SpokenCommand {
    /// Before it is done, "Recording ended" would be wrong.
    var boxWords: String {
        switch self {
        case .record(let isOn): isOn ? "Start recording" : "Stop recording"
        case .leave(let action): action == .zoom ? "Show whole photo" : "Stop comparing"
        case .nextSet(let name): name.map { "New set \u{201C}\($0)\u{201D}" } ?? "Next set"
        case .stops(.aperture, let stops) where stops >= 10: "Aperture wide open"
        case .halt: "Stop"
        case .beQuiet: "Silent answers"
        case .speakUp: "Spoken answers"
        case .stopListening: "Turn off Voice Control"
        case .latest: "Open newest photo"
        case .showLiveView: "Back to live view"
        case .showPhotos: "Go to library"
        case .makeReference: "Use photo as reference"
        case .findFlaws: "Look for dust and hair"
        default: words
        }
    }
}

extension CommandName {
    /// Those without a command of their own, and what else they are called.
    static let others: [CameraSetting: (title: String, words: String)] = [
        .mode: ("Shooting Mode", "exposure program manual priority dial m av tv p fv bulb"), .colorSpace: ("Color Space", "colour srgb adobe rgb"), .noiseReduction: ("High ISO Noise Reduction", "nr denoise"),
        .autoLighting: ("Auto Lighting Optimizer", "alo contrast"), .silentShutter: ("Silent Shutter", "quiet noise sound electronic"), .continuousFocus: ("Continuous Focus", "af tracking autofocus"),
        .reviewTime: ("Image Review", "camera screen display time"), .autoPowerOff: ("Auto Power Off", "sleep battery standby camera"),
    ]

    public static func title(of setting: CameraSetting) -> String {
        if let command = commands[setting], let name = all[command] { return name.title }
        return others[setting]?.title ?? setting.rawValue
    }

    static let commands: [CameraSetting: KeyCommand] = [
        .shutterSpeed: .shutterSpeed, .aperture: .aperture, .iso: .iso, .exposureCompensation: .compensation, .kelvin: .kelvin, .quality: .quality, .whiteBalance: .whiteBalance,
        .drive: .drive, .metering: .metering, .focusMode: .focusMode, .focusArea: .focusArea, .pictureStyle: .pictureStyle, .aspectRatio: .aspectRatio, .shutterType: .shutterType,
    ]
    static let settings = Dictionary(uniqueKeysWithValues: commands.map { ($1, $0) })
}

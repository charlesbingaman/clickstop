import Assist
import Words
import Cameras
import Foundation
import Shoots
import Shortcuts

/// Something that only the app knows, and what it is called there.
public struct BoxName: Hashable, Sendable {
    public let id: String
    public let title: String

    public init(_ id: String, _ title: String) { (self.id, self.title) = (id, title) }
}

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
    case entry(BoxName)
    /// To a state, as with a command.
    case turnEntry(BoxName, Bool)
    /// In percent: "overlay opacity 50%".
    case amount(BoxName, Double)
    case saveSetup(String)
    /// On a photo that was taken already.
    case edit(PhotoEdit)
    /// A page of the manual.
    case page(String)

    /// What is known only to the app, if it is about that.
    var entry: BoxName? {
        switch self {
        case .entry(let name), .turnEntry(let name, _), .amount(let name, _): name
        default: nil
        }
    }

    /// Whether the camera takes photos or records for it.
    var takesPhotos: Bool {
        switch self {
        case .series, .command(.takePhoto), .command(.takeWithoutFocus): true
        case .orders(let orders): orders.contains { $0 == .shoot || $0 == .record(true) }
        default: false
        }
    }

    /// What it is about, so that nothing is in the list twice.
    var subject: String {
        switch self {
        case .entry(let name), .turnEntry(let name, _), .amount(let name, _): "entry \(name.id)"
        case .command(let command), .turn(let command, _): command.rawValue
        default: words
        }
    }

    /// The command that does the same, whose key is worth learning.
    public var command: KeyCommand? {
        switch self {
        case .command(let command), .turn(let command, _): command
        case .edit(.exposureBy(let stops)) where abs(abs(stops) - 1.0 / 3) < 0.01: stops < 0 ? .darker : .brighter
        case .edit(.warmerBy(1)): .warmer
        case .edit(.warmerBy(-1)): .cooler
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
        case .turn(let command, let isOn): Self.turned(CommandName.of(command)?.title ?? command.title, isOn)
        case .series(let plan): SeriesWords.words(for: plan)
        case .setUp: loc("Check it in the Series panel first")
        case .newShoot(let name): loc("New shoot \u{201C}\(name)\u{201D}")
        case .find(let text): loc("Find photos: \(text)")
        case .value(let setting, let value): "\(Self.sentence(CommandName.title(of: setting))) \(value.title)"
        case .choose(let setting): CommandName.title(of: setting)
        case .entry(let name): name.title
        case .turnEntry(let name, let isOn): Self.turned(name.title, isOn)
        case .amount(let name, let percent): "\(name.title) \(Int(percent.rounded()))%"
        case .saveSetup(let name): loc("Save setup \u{201C}\(name)\u{201D}")
        case .edit(let edit): edit.words
        case .page(let name), .type(let name): name
        }
    }

    private static func turned(_ name: String, _ isOn: Bool) -> String { isOn ? loc("Turn on \(name)") : loc("Turn off \(name)") }

    /// "White balance", as the words from a sentence are written.
    private static func sentence(_ title: String) -> String {
        !WordTable.shared.isEnglish ? title : title.split(separator: " ").enumerated().map { $0 > 0 && $1 != $1.uppercased() ? $1.lowercased() : String($1) }.joined(separator: " ")
    }

    /// Ten photos are one thing to do, not ten.
    private static func words(_ orders: [SpokenCommand]) -> String {
        var parts: [String] = [], photos = 0
        for (place, order) in orders.enumerated() {
            if order == .shoot {
                photos += 1
                if orders.dropFirst(place + 1).first != .shoot {
                    parts.append(photos == 1 ? loc("Take photo") : loc("Take \(photos) photos"))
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
        case .record(let isOn): isOn ? loc("Start recording") : loc("Stop recording")
        case .leave(let action): action == .zoom ? loc("Show whole photo") : loc("Stop comparing")
        case .nextSet(let name): name.map { loc("New set \u{201C}\($0)\u{201D}") } ?? loc("Next set")
        case .stops(.aperture, let stops) where stops >= 10: loc("Aperture wide open")
        case .halt: loc("Stop")
        case .beQuiet: loc("Silent answers")
        case .speakUp: loc("Spoken answers")
        case .stopListening: loc("Turn off Voice Control")
        case .latest: loc("Open newest photo")
        case .showLiveView: loc("Back to live view")
        case .showPhotos: loc("Go to library")
        case .makeReference: loc("Use photo as reference")
        case .findFlaws: loc("Look for dust and hair")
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
        return others[setting].map { loc(key: $0.title) } ?? setting.rawValue
    }

    /// In the language of the app, and in English.
    static func names(of setting: CameraSetting) -> Set<String> {
        [title(of: setting), commands[setting].flatMap { all[$0]?.english } ?? others[setting]?.title ?? setting.rawValue]
    }

    static let commands: [CameraSetting: KeyCommand] = [
        .shutterSpeed: .shutterSpeed, .aperture: .aperture, .iso: .iso, .exposureCompensation: .compensation, .kelvin: .kelvin, .quality: .quality, .whiteBalance: .whiteBalance,
        .drive: .drive, .metering: .metering, .focusMode: .focusMode, .focusArea: .focusArea, .pictureStyle: .pictureStyle, .aspectRatio: .aspectRatio, .shutterType: .shutterType,
    ]
    static let settings = Dictionary(uniqueKeysWithValues: commands.map { ($1, $0) })
}

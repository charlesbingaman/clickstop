import Foundation

/// One camera setting, as the phone shows it.
public struct RemoteSetting: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    /// What a photo would be taken with, also where the camera chooses.
    public var value: String
    public var choices: [String]
    /// Where the value is among the choices.
    public var place: Int?
    /// The choices that are full stops and get their name on the dial.
    public var stops: [Int]
    public var isAuto: Bool
    public var canBeAuto: Bool

    public init(id: String, title: String, value: String, choices: [String], place: Int?, stops: [Int] = [], isAuto: Bool = false, canBeAuto: Bool = false) {
        (self.id, self.title, self.value, self.choices) = (id, title, value, choices)
        (self.place, self.stops, self.isAuto, self.canBeAuto) = (place, stops, isAuto, canBeAuto)
    }
}

public struct RemotePhoto: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var stars: Int
    /// "pick", "reject", or nil.
    public var flag: String?

    public init(id: String, name: String, stars: Int, flag: String?) {
        (self.id, self.name, self.stars, self.flag) = (id, name, stars, flag)
    }
}

/// Everything the remote shows, asked for a few times a second.
public struct RemoteState: Codable, Equatable, Sendable {
    /// Nil without a camera.
    public var camera: String?
    public var shoot = ""
    public var battery: Int?
    public var photosLeft: Int?
    /// The settings with a dial.
    public var dials: [RemoteSetting] = []
    /// The settings with a list.
    public var lists: [RemoteSetting] = []
    /// Newest first.
    public var photos: [RemotePhoto] = []
    public var hasLiveView = false
    public var canFocus = false
    public var canRecord = false
    public var isShooting = false
    public var isRecording = false
    /// What the shutter does instead of one photo, such as "Start Series".
    public var shutter: String?
    /// How the last tap to focus ended, and where, as fractions of the picture.
    public var focus: Focus?
    public var problem: String?

    public init() {}

    public struct Focus: Codable, Equatable, Sendable {
        public var x: Double
        public var y: Double
        /// "working", "focused" or "failed".
        public var result: String

        public init(x: Double, y: Double, result: String) { (self.x, self.y, self.result) = (x, y, result) }
    }
}

/// What the phone may do. Nothing here can delete a photo or change a file.
public enum RemoteAction: Equatable, Sendable {
    case shutter(autofocus: Bool?)
    case movie
    case set(setting: String, value: String)
    /// Hands a setting back to the camera, as the trash button on its body does.
    case reset(setting: String)
    case focus(x: Double, y: Double)
    case stars(photo: String, Int)
    /// "pick", "reject", or nil for none.
    case flag(photo: String, String?)

    /// Nil if anything about it is not as the page would send it.
    init?(_ data: Data) {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        switch raw.kind {
        case "shutter": self = .shutter(autofocus: raw.autofocus)
        case "movie": self = .movie
        case "set":
            guard let setting = raw.setting, let value = raw.value else { return nil }
            self = .set(setting: setting, value: value)
        case "reset":
            guard let setting = raw.setting else { return nil }
            self = .reset(setting: setting)
        case "focus":
            guard let x = raw.x, let y = raw.y, (0...1).contains(x), (0...1).contains(y) else { return nil }
            self = .focus(x: x, y: y)
        case "stars":
            guard let photo = raw.photo, let stars = raw.stars, (0...5).contains(stars) else { return nil }
            self = .stars(photo: photo, stars)
        case "flag":
            guard let photo = raw.photo, [nil, "pick", "reject"].contains(raw.flag) else { return nil }
            self = .flag(photo: photo, raw.flag)
        default: return nil
        }
    }

    private struct Raw: Decodable {
        let kind: String
        var setting, value, photo, flag: String?
        var x, y: Double?
        var stars: Int?
        var autofocus: Bool?
    }

    /// Named by the page, because a browser sends a request again if it got no answer.
    struct Ticket: Decodable { let id: String }
}

public struct RemoteFrame: Equatable, Sendable {
    public let jpeg: Data
    public let number: Int

    public init(jpeg: Data, number: Int) { (self.jpeg, self.number) = (jpeg, number) }
}

public protocol RemotePageSource: Sendable {
    func state() async -> RemoteState
    /// The newest picture, or nil without live view.
    func frame() async -> RemoteFrame?
    func picture(of id: String, size: Int) async -> Data?
    /// - Returns: false if it means nothing now.
    func perform(_ action: RemoteAction) async -> Bool
}

/// The camera's controls for a phone or tablet. Like the client's page it lies behind a code, but behind another one:
/// the client's link never reaches the camera.
public struct RemotePageServer: PageServer {
    public let code: String
    let source: any RemotePageSource
    private let tickets = Tickets()

    public init(code: String, source: any RemotePageSource) {
        self.code = code
        self.source = source
    }

    public func answer(_ request: PageRequest) async -> PageReply {
        guard let first = request.path.first, PageCode.isSame(first, code) else { return .missing }
        let path = Array(request.path.dropFirst())
        switch (request.method, path.first, path.count) {
        case ("GET", nil, _): return .html(RemotePageHTML.text)
        case ("GET", "state", 1): return .json(await source.state())
        case ("GET", "live", 1):
            guard var frame = await source.frame() else { return .missing }
            // The phone has this one already. It gets the next one at once, without asking again and again.
            if let seen = request.query["after"].flatMap({ Int($0) }) {
                for _ in 0..<50 where frame.number == seen {
                    try? await Task.sleep(for: .milliseconds(10))
                    guard let next = await source.frame() else { return .missing }
                    frame = next
                }
                if frame.number == seen { return .done }
            }
            var reply = PageReply.jpeg(frame.jpeg, isKept: false)
            reply.number = frame.number
            return reply
        case ("GET", "photo", 2):
            let size = min(max(Int(request.query["size"] ?? "") ?? 1600, 200), 2400)
            return await source.picture(of: path[1], size: size).map { .jpeg($0, isKept: true) } ?? .missing
        case ("POST", "do", 1):
            // A page from elsewhere cannot send this kind without asking first.
            guard request.headers["content-type"]?.hasPrefix("application/json") == true,
                  let action = RemoteAction(request.body),
                  let ticket = try? JSONDecoder().decode(RemoteAction.Ticket.self, from: request.body).id, (8...64).contains(ticket.count) else { return .bad }
            guard await tickets.isNew(ticket) else { return .done }
            return await source.perform(action) ? .done : .refused
        default: return .missing
        }
    }

    /// The actions that were carried out lately, so that none happens twice.
    private actor Tickets {
        private var seen: [String] = []

        func isNew(_ ticket: String) -> Bool {
            guard !seen.contains(ticket) else { return false }
            seen = seen.suffix(199) + [ticket]
            return true
        }
    }
}

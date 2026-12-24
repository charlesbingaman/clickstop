import Foundation

/// What the client sees of one photo.
public struct ClientPhoto: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public var isLoved: Bool
    public var notes: [ClientNote]

    public init(id: String, name: String, isLoved: Bool, notes: [ClientNote]) {
        self.id = id
        self.name = name
        self.isLoved = isLoved
        self.notes = notes
    }
}

/// A remark at a place in the photo, as fractions from its top left.
public struct ClientNote: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var text: String

    public init(x: Double, y: Double, text: String) {
        self.x = x
        self.y = y
        self.text = text
    }

    var checked: ClientNote? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 500, (0...1).contains(x), (0...1).contains(y) else { return nil }
        return ClientNote(x: x, y: y, text: text)
    }
}

/// Everything the page shows, asked for every second.
public struct ClientState: Codable, Equatable, Sendable {
    public var title: String
    public var photos: [ClientPhoto]
    public var hasLiveView: Bool
    /// The photo the photographer is looking at, for "Follow".
    public var shown: String?

    public init(title: String, photos: [ClientPhoto], hasLiveView: Bool, shown: String?) {
        self.title = title
        self.photos = photos
        self.hasLiveView = hasLiveView
        self.shown = shown
    }
}

/// Gives the page its photos and takes what the client says about them.
public protocol ClientPageSource: Sendable {
    func state() async -> ClientState
    /// A JPEG no longer than this on its long side.
    func picture(of id: String, size: Int) async -> Data?
    func liveView() async -> Data?
    func love(_ id: String, _ isLoved: Bool) async -> Bool
    func note(_ note: ClientNote, on id: String) async -> Bool
}

/// Answers the browser. Everything lies behind a code in the address, and nothing here can
/// change or delete a photo.
public struct ClientPageServer: PageServer {
    public let code: String
    let source: any ClientPageSource

    public init(code: String, source: any ClientPageSource) {
        self.code = code
        self.source = source
    }

    private struct Love: Decodable { let isLoved: Bool }

    public func answer(_ request: PageRequest) async -> PageReply {
        guard let first = request.path.first, PageCode.isSame(first, code) else { return .missing }
        let path = Array(request.path.dropFirst())
        switch (request.method, path.first, path.count) {
        case ("GET", nil, _): return .html(ClientPageHTML.text)
        case ("GET", "state", 1): return .json(await source.state())
        case ("GET", "live", 1): return await source.liveView().map { .jpeg($0, isKept: false) } ?? .missing
        case ("GET", "photo", 2):
            let size = min(max(Int(request.query["size"] ?? "") ?? 1600, 200), 2400)
            return await source.picture(of: path[1], size: size).map { .jpeg($0, isKept: true) } ?? .missing
        case ("POST", "love", 2), ("POST", "note", 2):
            // A page from elsewhere cannot send this kind without asking first.
            guard request.headers["content-type"]?.hasPrefix("application/json") == true else { return .bad }
            if path[0] == "love" {
                guard let love = try? JSONDecoder().decode(Love.self, from: request.body) else { return .bad }
                return await source.love(path[1], love.isLoved) ? .done : .missing
            }
            guard let note = (try? JSONDecoder().decode(ClientNote.self, from: request.body))?.checked else { return .bad }
            return await source.note(note, on: path[1]) ? .done : .missing
        default: return .missing
        }
    }
}

/// Answers a browser.
public protocol PageServer: Sendable {
    var code: String { get }
    func answer(_ request: PageRequest) async -> PageReply
}

/// The part of the address that lets someone in.
public enum PageCode {
    /// Long enough that guessing takes years, without letters that look alike.
    public static func new() -> String {
        var random = SystemRandomNumberGenerator()
        return String((0..<10).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement(using: &random)! })
    }

    /// Takes the same time however much of the code is right.
    static func isSame(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

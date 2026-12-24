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

/// Answers the browser, once a `LockedPage` has let it in. Nothing here can change or delete a photo.
public struct ClientPageServer: PageServer {
    let source: any ClientPageSource

    public init(source: any ClientPageSource) { self.source = source }

    public func html(key: String) -> String { ClientPageHTML.text(key: key) }

    private struct Love: Decodable { let isLoved: Bool }

    public func answer(_ request: PageRequest) async -> PageReply {
        let path = request.path
        switch (request.method, path.first, path.count) {
        case ("GET", "state", 1): return .json(await source.state())
        case ("GET", "live", 1): return await source.liveView().map(PageReply.jpeg) ?? .missing
        case ("GET", "photo", 2):
            let size = min(max(Int(request.query["size"] ?? "") ?? 1600, 200), 2400)
            return await source.picture(of: path[1], size: size).map(PageReply.jpeg) ?? .missing
        case ("POST", "love", 2):
            guard let love = try? JSONDecoder().decode(Love.self, from: request.body) else { return .bad }
            return await source.love(path[1], love.isLoved) ? .done : .missing
        case ("POST", "note", 2):
            guard let note = (try? JSONDecoder().decode(ClientNote.self, from: request.body))?.checked else { return .bad }
            return await source.note(note, on: path[1]) ? .done : .missing
        default: return .missing
        }
    }
}

/// A page, and what it asks for. It never sees a browser that was not let in.
public protocol PageServer: Sendable {
    /// - Parameter key: the Mac's public key, for the page to encrypt with.
    func html(key: String) -> String
    func answer(_ request: PageRequest) async -> PageReply
}

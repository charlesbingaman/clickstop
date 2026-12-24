#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
import Foundation

/// A code that lets a phone in: long in the picture for its camera, short for typing.
public struct PageInvitation: Equatable, Sendable {
    public let ticket: String
    /// Nil after too many wrong tries, until there is a new code.
    public internal(set) var digits: String?

    static func new() -> PageInvitation {
        var random = SystemRandomNumberGenerator()
        // Without letters that look alike. Guessing the long one takes longer than the world has existed.
        let ticket = String((0..<22).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement(using: &random)! })
        let digits = String((0..<6).map { _ in "0123456789".randomElement(using: &random)! })
        return PageInvitation(ticket: ticket, digits: digits)
    }
}

/// A phone or tablet that was let in.
public struct PageGuest: Identifiable, Equatable, Sendable {
    /// Its public key.
    public let id: Data
    public let name: String
    public let since: Date
}

public struct PageGuests: Equatable, Sendable {
    /// Nil once it is used up.
    public var invitation: PageInvitation?
    public var isIn: [PageGuest] = []

    public init() {}
}

/// Decides who comes in.
struct PageList {
    enum Reason: String, Codable { case none, used, wrong, closed }

    /// Ten tries for a million numbers.
    static let tries = 10
    static let limit = 32

    let isOneTime: Bool
    private(set) var guests = PageGuests()
    private var wrong = 0

    /// - Parameter isOneTime: a code lets in one browser and is then used up. Otherwise it is good for everyone who has it.
    init(isOneTime: Bool) {
        self.isOneTime = isOneTime
        invite()
    }

    mutating func invite() {
        guests.invitation = .new()
        wrong = 0
    }

    /// Takes the open code back. Whoever is in stays in.
    mutating func close() { guests.invitation = nil }

    /// Who was removed cannot come back with a code they still have.
    mutating func remove(_ id: Data) {
        guests.isIn.removeAll { $0.id == id }
        if guests.invitation != nil { invite() }
    }

    func isIn(_ id: Data) -> Bool { guests.isIn.contains { $0.id == id } }

    /// - Returns: nil if the browser is in.
    mutating func enter(_ id: Data, name: String, code: String) -> Reason? {
        let reason = check(code)
        if isIn(id) { return nil }
        if let reason { return reason }
        guests.isIn.append(PageGuest(id: id, name: free(name), since: Date()))
        if guests.isIn.count > Self.limit { guests.isIn.removeFirst() }
        return nil
    }

    private mutating func check(_ code: String) -> Reason? {
        let code = code.filter { !$0.isWhitespace && $0 != "-" }
        guard !code.isEmpty else { return Reason.none }
        let isTyped = code.count <= 8
        guard let invitation = guests.invitation else { return isTyped ? .closed : .used }
        if let wanted = isTyped ? invitation.digits : invitation.ticket {
            guard Self.isSame(code, wanted) else {
                guard isTyped else { return .used }
                wrong += 1
                if wrong >= Self.tries { guests.invitation?.digits = nil }
                return .wrong
            }
            if isOneTime { close() }
            return nil
        }
        return .closed
    }

    /// "iPhone", then "iPhone 2".
    private func free(_ name: String) -> String {
        let clean = String(name.filter { $0.isLetter || $0.isNumber || $0 == " " }.prefix(24)).trimmingCharacters(in: .whitespaces)
        let name = clean.isEmpty ? "Browser" : clean
        return (1...).lazy.map { $0 == 1 ? name : "\(name) \($0)" }.first { new in !guests.isIn.contains { $0.name == new } } ?? name
    }

    /// Takes the same time however much of the code is right.
    static func isSame(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// The numbers of the questions that came in, so that nobody can record one and send it again.
struct PageNumbers {
    private var highest: UInt64?
    private var seen: Set<UInt64> = []
    /// Questions overtake each other, but not by this many.
    private static let width: UInt64 = 1024

    mutating func isNew(_ number: UInt64) -> Bool {
        if let highest {
            guard number > highest || highest - number < Self.width, !seen.contains(number) else { return false }
        }
        seen.insert(number)
        let top = max(highest ?? number, number)
        highest = top
        if seen.count > 2 * Int(Self.width) { seen = seen.filter { top - $0 < Self.width } }
        return true
    }
}

#if canImport(CryptoKit) || canImport(Crypto)
/// Stands before a page: lets browsers in by code, and encrypts everything between them and the page.
/// What anyone else on the network can get is the empty page.
public actor LockedPage {
    private let page: any PageServer
    /// Another one each time the page is turned on.
    private let key: NoiseReply.Key
    /// The page itself, with the public half of the key. It holds nothing else, so anyone may have it.
    private let html: String
    private var list: PageList
    private var sessions: [Data: Session] = [:]
    private var onChange: (@Sendable (PageGuests) -> Void)?

    static let prologue = Data("Clickstop 1".utf8)
    private static let sessionsEach = 8

    private struct Session {
        let guest: Data
        let receive: SymmetricKey, send: SymmetricKey
        var numbers = PageNumbers()
        /// Zero until its first question, which proves that it is no recording of an earlier greeting.
        var used = ContinuousClock.Instant?.none
        let made = ContinuousClock.now
    }

    public init(_ page: any PageServer, isOneTime: Bool) {
        self.page = page
        key = NoiseReply.Key()
        html = page.html(key: key.publicKey.rawRepresentation.base64EncodedString())
        list = PageList(isOneTime: isOneTime)
    }

    // MARK: For the Mac

    public var guests: PageGuests { list.guests }

    /// Told at once, and at every change.
    public func watch(_ onChange: @escaping @Sendable (PageGuests) -> Void) {
        self.onChange = onChange
        onChange(list.guests)
    }

    public func invite() { change { $0.invite() } }
    public func close() { change { $0.close() } }

    /// Takes effect at once, also in the middle of the live view.
    public func remove(_ guest: Data) {
        change { $0.remove(guest) }
        sessions = sessions.filter { $0.value.guest != guest }
    }

    private func change<Value>(_ body: (inout PageList) -> Value) -> Value {
        let old = list.guests, value = body(&list)
        if list.guests != old { onChange?(list.guests) }
        return value
    }

    // MARK: For the browsers

    public func answer(_ request: PageRequest) async -> PageReply {
        switch (request.method, request.path) {
        case ("GET", []): return .html(html)
        case ("POST", ["hello"]): return greet(request.body)
        case ("POST", ["ask"]): return await ask(request.body)
        default: return .missing
        }
    }

    private struct Greeting: Decodable { let code: String, name: String }
    private struct Welcome: Encodable { let isIn: Bool, reason: PageList.Reason }

    private func greet(_ body: Data) -> PageReply {
        // For another key: the page is from before it was last turned on.
        guard let hello = NoiseReply(to: body, key: key, prologue: Self.prologue) else { return .gone }
        guard let greeting = try? JSONDecoder().decode(Greeting.self, from: hello.text) else { return .bad }
        let reason = change { $0.enter(hello.sender, name: greeting.name, code: greeting.code) }
        let id = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        guard let text = try? JSONEncoder().encode(Welcome(isIn: reason == nil, reason: reason ?? .none)), let answer = hello.answer(text) else { return .bad }
        if reason == nil {
            sessions[id] = Session(guest: hello.sender, receive: answer.receive, send: answer.send)
            tidy(hello.sender)
        }
        return .bytes(id + answer.message)
    }

    /// Some tabs each. Those that never asked anything go first.
    private func tidy(_ guest: Data) {
        let own = sessions.filter { $0.value.guest == guest }
        guard own.count > Self.sessionsEach else {
            sessions = sessions.filter { list.isIn($0.value.guest) }
            return
        }
        let newest = own.max { $0.value.made < $1.value.made }?.key
        let oldest = own.filter { $0.key != newest }.min { a, b in
            switch (a.value.used, b.value.used) {
            case (nil, nil): a.value.made < b.value.made
            case (nil, _): true
            case (_, nil): false
            case (let a?, let b?): a < b
            }
        }
        if let oldest { sessions[oldest.key] = nil }
    }

    /// Method, address and body, as they would be without encryption.
    private struct Question: Decodable { let method: String, path: String, body: String? }

    private func ask(_ body: Data) async -> PageReply {
        let body = Data(body)
        guard body.count > 40 else { return .bad }
        let id = body.prefix(16), number = body[16..<24].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard var session = sessions[id], list.isIn(session.guest) else { return .unknown }
        guard let text = NoiseReply.open(body[24...], session.receive, number) else { return .bad }
        guard session.numbers.isNew(number) else { return .refused }
        session.used = .now
        sessions[id] = session
        guard let question = try? JSONDecoder().decode(Question.self, from: text),
              let request = PageRequest(method: question.method, address: question.path, body: Data((question.body ?? "").utf8)) else { return .bad }
        let reply = await page.answer(request)
        // Removed while the page was answering.
        guard sessions[id] != nil else { return .unknown }
        let status = withUnsafeBytes(of: UInt16(reply.status).littleEndian) { Data($0) }
        let picture = withUnsafeBytes(of: UInt32(truncatingIfNeeded: reply.number ?? 0).littleEndian) { Data($0) }
        // Its number is the question's, and each question is answered once. So no two answers share one.
        guard let sealed = NoiseReply.seal(status + picture + reply.body, session.send, number) else { return PageReply(status: 500) }
        return .bytes(sealed)
    }
}
#endif

import Foundation

/// One request from a browser, as much of HTTP as the client page needs.
public struct PageRequest: Equatable, Sendable {
    public enum Parsed: Equatable, Sendable {
        /// More has to arrive first.
        case incomplete
        case bad
        case whole(PageRequest)
    }

    /// A page this small never needs more, and more could only be an attack.
    public static let headLimit = 16_384
    public static let bodyLimit = 8_192

    public let method: String
    public let path: [String]
    public let query: [String: String]
    /// Names in lowercase.
    public let headers: [String: String]
    public let body: Data

    public static func read(_ data: Data) -> Parsed {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > headLimit ? .bad : .incomplete }
        guard end.lowerBound - data.startIndex <= headLimit,
              let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .bad }
        let lines = head.components(separatedBy: "\r\n"), first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return .bad }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .bad }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil, let length = Int(headers["content-length"] ?? "0"), (0...bodyLimit).contains(length) else { return .bad }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        return PageRequest(method: String(first[0]), address: String(first[1]), headers: headers, body: Data(body.prefix(length))).map(Parsed.whole) ?? .bad
    }

    /// Nil if it is no address within the page.
    init?(method: String, address: String, headers: [String: String] = [:], body: Data = Data()) {
        guard address.hasPrefix("/"), let parts = URLComponents(string: "http://page" + address) else { return nil }
        self.method = method
        path = parts.path.split(separator: "/").map(String.init)
        query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
        (self.headers, self.body) = (headers, body)
    }
}

public struct PageReply: Equatable, Sendable {
    public var status = 200
    public var type = "text/plain; charset=utf-8"
    public var body = Data()
    /// Counts the pictures of the live view.
    public var number: Int?

    public static func html(_ text: String) -> PageReply { PageReply(type: "text/html; charset=utf-8", body: Data(text.utf8)) }
    public static func jpeg(_ data: Data) -> PageReply { PageReply(type: "image/jpeg", body: data) }
    /// Encrypted, so of no kind that a browser knows.
    static func bytes(_ data: Data) -> PageReply { PageReply(type: "application/octet-stream", body: data) }
    public static func json(_ value: some Encodable) -> PageReply {
        guard let data = try? JSONEncoder().encode(value) else { return PageReply(status: 500) }
        return PageReply(type: "application/json", body: data)
    }
    public static let missing = PageReply(status: 404, body: Data("Not found".utf8))
    public static let bad = PageReply(status: 400, body: Data("Bad request".utf8))
    public static let done = PageReply(status: 204)
    static let unknown = PageReply(status: 403)
    static let gone = PageReply(status: 410)
    /// Understood, but not possible now.
    public static let refused = PageReply(status: 409)

    public var data: Data {
        let words = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 409: "Conflict", 410: "Gone", 500: "Internal Server Error"]
        var head = "HTTP/1.1 \(status) \(words[status] ?? "")\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        if !body.isEmpty { head += "Content-Type: \(type)\r\n" }
        head += "Cache-Control: no-store\r\n"
        // Nothing from elsewhere can run in the page, and no other page can frame it or learn its address.
        head += "X-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n"
        head += "Content-Security-Policy: default-src 'none'; img-src 'self' blob:; connect-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'\r\n\r\n"
        return Data(head.utf8) + body
    }
}

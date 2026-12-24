import Foundation

/// The user's judgement of a photo. It never touches the photo's files.
public struct PhotoMarks: Codable, Equatable, Sendable {
    public enum Flag: String, Codable, Sendable { case pick, reject }
    public enum Color: String, Codable, CaseIterable, Sendable { case red, yellow, green, blue, purple }

    public var flag: Flag?
    public var stars = 0
    public var color: Color?

    public init(flag: Flag? = nil, stars: Int = 0, color: Color? = nil) {
        self.flag = flag
        self.stars = stars
        self.color = color
    }

    public var isEmpty: Bool { self == PhotoMarks() }
}

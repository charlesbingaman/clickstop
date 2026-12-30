import Foundation

/// The files that wait for their second copy, in order. A drive that stays away for days can leave tens of thousands, so nothing
/// here takes longer the more there are.
public struct SecondQueue: Sendable {
    public struct File: Codable, Hashable, Sendable {
        public let url: URL
        /// The folder all shoots are in, which the second drive stands for.
        public let root: URL

        public init(url: URL, root: URL) { (self.url, self.root) = (url, root) }
    }

    private var line: [File] = []
    /// Where the line begins. What is before it is done.
    private var start = 0
    /// Files whose copy failed. They wait for another try, so that they do not hold up the others.
    private var parked: [File] = []
    private var known: Set<File> = []

    public init(_ files: [File] = []) { add(files) }

    public var count: Int { known.count }
    public var isEmpty: Bool { known.isEmpty }
    /// All that wait, for keeping them.
    public var files: [File] { parked + line[start...] }
    /// The next one to copy. Nil if none is left but those that failed.
    public var first: File? { start < line.count ? line[start] : nil }

    /// Adds what does not wait already.
    public mutating func add(_ files: [File]) { for file in files where known.insert(file).inserted { line.append(file) } }

    /// The first one has its copy, or needs none.
    public mutating func finishFirst() { if let file = takeFirst() { known.remove(file) } }

    public mutating func parkFirst() { if let file = takeFirst() { parked.append(file) } }

    /// Those that failed come first again.
    public mutating func retry() {
        guard !parked.isEmpty else { return }
        (line, start, parked) = (files, 0, [])
    }

    private mutating func takeFirst() -> File? {
        guard let file = first else { return nil }
        start += 1
        // The part that is done goes once it is the larger one, which costs next to nothing for each file.
        if start * 2 > line.count { (line, start) = (Array(line[start...]), 0) }
        return file
    }
}

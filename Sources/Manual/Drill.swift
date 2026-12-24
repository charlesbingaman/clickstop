import Shortcuts

/// Practice for the fingers: it names a command, and the key is pressed. What was missed comes back a little later.
public struct Drill: Sendable {
    public enum Answer: Equatable, Sendable {
        case right
        /// The first key of two.
        case half
        /// It belongs to another command here, or to none.
        case wrong(KeyCommand?)
    }

    public let count: Int
    /// The next is first.
    private var queue: [KeyCommand]
    private var first: KeyStroke?
    public private(set) var missed: [KeyCommand] = []
    /// Whether the keys were shown, so that pressing them now is only for the fingers.
    public private(set) var isRevealed = false

    /// - Parameter commands: in the order in which they are asked. Those without a key are left out.
    public init(_ commands: [KeyCommand], _ keys: KeyMap) {
        var seen: Set<KeyCommand> = []
        queue = commands.filter { !keys.shortcuts(for: $0).isEmpty && seen.insert($0).inserted }
        count = queue.count
    }

    /// Nil at the end.
    public var command: KeyCommand? { queue.first }
    /// How many are learned.
    public var done: Int { count - Set(queue).count }
    public var knownAtOnce: Int { count - missed.count }

    /// - Parameter strokes: what was pressed, in all the ways it can be read.
    public mutating func press(_ strokes: [KeyStroke], _ keys: KeyMap) -> Answer {
        guard let command else { return .wrong(nil) }
        let wanted = keys.shortcuts(for: command)
        if let first {
            self.first = nil
            if wanted.contains(where: { shortcut in strokes.contains { shortcut == Shortcut(first, $0) } }) { return right() }
        }
        if wanted.contains(where: { shortcut in shortcut.single.map(strokes.contains) ?? false }) { return right() }
        if let begin = strokes.first(where: { stroke in wanted.contains { $0.strokes.count > 1 && $0.strokes[0] == stroke } }) {
            first = begin
            return .half
        }
        miss()
        // In a fixed order: a key may do one thing in the live view and another with a photo open.
        return .wrong(KeyPlace.allCases.lazy.filter(command.places.contains).compactMap { keys.command(for: strokes, in: $0) }.first)
    }

    /// Shows the keys. It counts as missed.
    public mutating func reveal() {
        miss()
        isRevealed = true
    }

    private mutating func right() -> Answer {
        let command = queue.removeFirst()
        // Once more after a few others, and this time from memory.
        if isRevealed { queue.insert(command, at: min(3, queue.count)) }
        isRevealed = false
        return .right
    }

    private mutating func miss() {
        if let command, !missed.contains(command) { missed.append(command) }
    }

    /// Where the key works, for a command that does not work everywhere: "with a photo open".
    public static func place(of command: KeyCommand) -> String {
        switch command.places {
        case [.live]: "In the live view"
        case [.photo]: "With a photo open beside the live view"
        case [.live, .photo]: "While shooting"
        case [.grid]: "In the library"
        case [.culling, .card]: "While culling"
        case [.importing], [.importing, .card]: "In the import"
        case let places where places.isDisjoint(with: [.live, .grid, .importing]): "With a photo open"
        case let places where places.isDisjoint(with: [.live, .importing]): "In the library, or with a photo open"
        default: "Anywhere"
        }
    }
}

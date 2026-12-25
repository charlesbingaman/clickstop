import Foundation

/// How loud a moment of sound was, from 0 for none to 1 for as loud as it gets.
public struct Loudness: Equatable, Sendable {
    public var middle: Float
    public var peak: Float

    public init(middle: Float, peak: Float) { (self.middle, self.peak) = (middle, peak) }

    public init(_ samples: some Collection<Float>) {
        var sum: Float = 0, peak: Float = 0
        for sample in samples {
            sum += sample * sample
            peak = max(peak, abs(sample))
        }
        self.init(middle: samples.isEmpty ? 0 : (sum / Float(samples.count)).squareRoot(), peak: peak)
    }

    public var decibels: Double { middle > 0 ? max(20 * log10(Double(middle)), -120) : -120 }

    /// For a meter, from 0 to 1. Someone who speaks at the other end of a table fills about half of it.
    public var meter: Double { min(max((decibels + 58) / 44, 0), 1) }

    /// Every microphone hisses a little. Without that, it is muted, turned down, or the Mac holds its sound back.
    public var isSilence: Bool { peak < 0.00002 }
}

/// Finds the channel with the voice. A sound interface may have eighteen, with a microphone in only one of them.
public struct VoiceChannel: Sendable {
    public private(set) var channel = 0
    private var powers: [Float] = []

    public init() {}

    /// - Parameter samples: one sample of every channel after the other.
    public mutating func pick(from samples: [Float], channels: Int) -> [Float] {
        guard channels > 1 else { return samples }
        if powers.count != channels { (powers, channel) = (Array(repeating: 0, count: channels), 0) }
        let frames = samples.count / channels
        guard frames > 0 else { return [] }
        for index in 0..<channels {
            var sum: Float = 0
            for frame in 0..<frames { sum += samples[frame * channels + index] * samples[frame * channels + index] }
            powers[index] = powers[index] * 0.9 + sum / Float(frames) * 0.1
        }
        // Only for one that is clearly louder, so that it does not jump between two microphones that hear the same.
        if let loudest = powers.indices.max(by: { powers[$0] < powers[$1] }), powers[loudest] > powers[channel] * 4 { channel = loudest }
        return (0..<frames).map { samples[$0 * channels + channel] }
    }
}

/// Finds out why nothing happens when someone speaks: from how loud it is, and from when words came of it.
/// All times are in seconds, on any clock that only goes forward.
public struct Hearing: Sendable {
    public enum Trouble: Equatable, Sendable {
        /// The microphone sends nothing at all.
        case nothing
        /// It sends sound, but only zeros.
        case silence
        /// Someone seems to speak, and no words come of it.
        case noWords
    }

    private let start: Double
    private let patience: Double
    private var last: Double?
    private var lastAlive: Double?
    /// The room without anyone speaking, in decibels.
    private var floor: Double?
    /// For how long someone seems to have spoken since the last words.
    private var talk = 0.0
    /// The voice of the last seconds, in decibels.
    private var voice = -120.0
    /// How long it has been quiet since someone spoke. Nil as long as no voice stood out from the room, as with loud music.
    public private(set) var pause: Double?

    /// - Parameter patience: how long the first sound may take. A wireless headset needs a while to turn its microphone on.
    public init(at time: Double, patience: Double = 3) { (start, self.patience) = (time, patience) }

    /// The loudest so far, for the log.
    public private(set) var loudest = -120.0

    public mutating func heard(_ sound: Loudness, for length: Double, at time: Double) {
        last = time
        guard !sound.isSilence else {
            pause = pause.map { $0 + length }
            return
        }
        lastAlive = time
        let now = sound.decibels
        loudest = max(loudest, now)
        // It falls at once and rises slowly, so that a sentence does not lift it but a fan that is turned on does.
        let floor = min(floor.map { $0 + 1.5 * length } ?? now, now)
        self.floor = floor
        voice = max(voice - 3 * length, now)
        // The end of a word is softer than its beginning, and still belongs to it.
        pause = now > max(floor + 12, voice - 25, -52) ? 0 : pause.map { $0 + length }
        talk = now > max(floor + 14, -48) ? talk + length : max(talk - length / 10, 0)
    }

    public mutating func understood() { talk = 0 }

    /// Whether sound came and then stopped. That is worth a new connection, before anyone needs to hear about it.
    public func isBroken(at time: Double) -> Bool { last.map { time - $0 > 1.2 } ?? false }

    public func trouble(at time: Double) -> Trouble? {
        if time - max(last ?? start, start + patience - 3) > 3 { return .nothing }
        // Some microphones send zeros while nobody speaks, but not from the start.
        if let lastAlive { if time - lastAlive > 30 { return .silence } } else if last != nil, time - start > patience { return .silence }
        return talk > 4 ? .noWords : nil
    }
}

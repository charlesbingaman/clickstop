import Foundation

/// Photos that were taken, but that the camera has not announced yet. It does that only after the exposure, and until
/// then nothing else shows that there is still something to copy.
public struct ComingPhotos: Sendable {
    private var count = 0
    private var last = ""
    /// Until when the photos are waited for. One that never comes must not hold anything up.
    private var limit = ContinuousClock.now
    /// A RAW and its JPEG, or the photos of a burst, come one after the other.
    private var quiet = ContinuousClock.now

    public init() {}

    /// Called before the camera fires, because the photo can come sooner than the camera's answer.
    public mutating func pressed(on status: CameraStatus, at now: ContinuousClock.Instant = .now) {
        if now >= limit { count = 0 }
        count += 1
        released(on: status, at: now)
    }

    /// - Parameter exposure: in seconds, when the shutter speed does not say it.
    public mutating func released(on status: CameraStatus, exposure: Double? = nil, at now: ContinuousClock.Instant = .now) {
        // After a long exposure, the camera may take a dark picture of the same length to remove noise.
        let exposure = exposure ?? status.inUse(.shutterSpeed)?.amount ?? 0
        limit = max(limit, now + .seconds(3 + status.timerSeconds + 2 * exposure))
    }

    /// No photo was taken after all.
    public mutating func failed() { count = max(0, count - 1) }

    public mutating func arrived(_ fileName: String, at now: ContinuousClock.Instant = .now) {
        let name = (fileName as NSString).deletingPathExtension
        if name != last { count = max(0, count - 1) }
        last = name
        quiet = now + .milliseconds(500)
    }

    public func areExpected(at now: ContinuousClock.Instant = .now) -> Bool { now < quiet || (count > 0 && now < limit) }
}

extension CameraStatus {
    /// How long the camera waits after a press before it takes the photo.
    var timerSeconds: Double {
        guard let drive = values[.drive]?.name, drive.localizedCaseInsensitiveContains("timer") else { return 0 }
        return drive.contains("2 s") ? 2 : 10
    }
}

import Foundation

public enum CameraError: Error, Equatable, LocalizedError {
    /// The camera answered with a code of its own.
    case refused(operation: UInt16, response: UInt16)
    case malformedReply
    case noReply
    case disconnected
    /// The computer's camera support reported a fault, in its own words.
    case linkFailed(String)
    /// The camera would not fire while it was asked to focus first.
    case notFocused
    case shortTransfer(expected: Int, received: Int)
    case notTaken(CameraSetting, SettingValue)
    /// It did not start or stop recording.
    case recordingNotTaken(Bool)
    /// The camera shows its card only to a card reader or in another of its USB modes.
    case cardHidden
    /// It is connected as a disk or for copying, and not for being controlled.
    case wrongConnection
    /// Some cameras start live view only while they are set to take photos.
    case noLiveViewInMovieMode
    case notSupported
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .refused(let operation, let response):
            // The codes are for whoever looks into it.
            return "\(Self.meaning(of: response)) (\(hex(operation)), \(hex(response)))"
        case .malformedReply: return "The camera sent a reply that could not be read. If this comes back, turn the camera off and on."
        case .noReply: return "The camera stopped answering. Check that it is on, and that both ends of the cable sit firmly."
        case .disconnected: return "The camera is disconnected. Check the cable."
        case .linkFailed(let reason): return reason
        case .notFocused:
            return "The camera would not fire. It probably could not focus, as in dim light or with the lens cap on."
        case .shortTransfer(let expected, let received):
            return "The photo is incomplete: \(received) of \(expected) bytes arrived."
        case .notTaken(_, let value): return "The camera did not change to \(value.name)."
        case .recordingNotTaken(let isOn): return isOn ? "The camera did not start to record." : "The camera did not stop recording. Stop it on the camera."
        case .cardHidden: return "This camera hides its memory card while the computer controls it. Put the card into a reader."
        case .wrongConnection:
            return "The camera is not set to be controlled. On a Sony, choose USB Connection > PC Remote in its Setup menu, and plug the cable in again."
        case .noLiveViewInMovieMode: return "This camera does not start live view while it is set to movies. Choose a photo mode on the camera, such as Auto or M."
        case .tooLarge: return "It is over 4 GB, which this camera cannot send whole."
        case .notSupported: return "This camera cannot do that from the computer."
        }
    }

    /// Whether the link itself failed. After a refusal or an unreadable reply the camera still
    /// answers, so the next command can work. After these faults, only a new connection helps.
    public static func isLinkLost(_ error: any Error) -> Bool {
        switch error as? CameraError {
        case .noReply, .disconnected, .linkFailed: true
        default: false
        }
    }

    /// What a response code means, and what helps.
    private static func meaning(of response: UInt16) -> String {
        switch response {
        case 0: "The camera refused without saying why. If this comes back, turn the camera off and on."
        case 0x2019: "The camera is busy. Close the menu on its screen or wait a moment, and try again."
        case 0x2005, 0x2006, 0x200A: "This camera does not have that function."
        case 0x200C: "The memory card is full. Change it, or make room on it."
        case 0x200D, 0x200E: "The memory card is locked. Slide the switch on its side, or use another one."
        case 0x2013: "The camera has no memory card it can write to. Put one in and close the door."
        case 0x201B, 0x201C, 0x201D: "The camera does not take that value now. It can depend on the shooting mode or the lens."
        case 0xA102: "The camera is not ready yet. Try again in a moment."
        default: "The camera refused. Try again, or turn it off and on."
        }
    }

    private func hex(_ value: UInt16) -> String { "0x" + String(value, radix: 16, uppercase: true) }
}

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
    case notSupported

    public var errorDescription: String? {
        switch self {
        case .refused(let operation, 0x2019): return "The camera is busy (operation \(hex(operation)))."
        case .refused(let operation, let response):
            return "The camera refused operation \(hex(operation)) with response \(hex(response))."
        case .malformedReply: return "The camera sent a reply that could not be read."
        case .noReply: return "The camera stopped answering."
        case .disconnected: return "The camera is disconnected."
        case .linkFailed(let reason): return reason
        case .notFocused:
            return "The camera would not fire. It probably could not focus, as in dim light or with the lens cap on."
        case .shortTransfer(let expected, let received):
            return "The photo is incomplete: \(received) of \(expected) bytes arrived."
        case .notTaken(_, let value): return "The camera did not change to \(value.name)."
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

    private func hex(_ value: UInt16) -> String { "0x" + String(value, radix: 16, uppercase: true) }
}

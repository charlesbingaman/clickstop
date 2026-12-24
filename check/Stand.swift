import Foundation
enum Storage { static let isTryout = false }
enum VoiceFault: Error { case noMicrophone, busy(String) }

@testable import Wireless
import CanonPTP
import Foundation
import Testing

struct PacketTests {
    @Test func aComputerIntroducesItselfAsTheStandardSays() {
        let packet = PTPIP.hello(from: WirelessIdentity(id: Data(1...16), name: "Mac"))
        #expect(packet == Data([36, 0, 0, 0, 1, 0, 0, 0] + Array(1...16) + [77, 0, 97, 0, 99, 0, 0, 0, 0, 0, 1, 0]))
    }

    @Test func aCommandWithoutData() {
        #expect(PTPIP.request(0x1002, [1], transaction: 0, payload: nil)
            == Data([22, 0, 0, 0, 6, 0, 0, 0, 1, 0, 0, 0, 2, 0x10, 0, 0, 0, 0, 1, 0, 0, 0]))
    }

    @Test func aCommandWithData() {
        #expect(PTPIP.request(0x9110, [], transaction: 7, payload: Data([9, 8]))
            == Data([18, 0, 0, 0, 6, 0, 0, 0, 2, 0, 0, 0, 0x10, 0x91, 7, 0, 0, 0]
                    + [20, 0, 0, 0, 9, 0, 0, 0, 7, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0]
                    + [14, 0, 0, 0, 12, 0, 0, 0, 7, 0, 0, 0, 9, 8]))
    }
}

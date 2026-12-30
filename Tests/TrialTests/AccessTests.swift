import Foundation
import Testing
@testable import Trial

@Suite struct AccessTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

    @Test func nothingIsOpenBeforeTheTrial() {
        let stage = Access().stage(at: start, since: start)
        #expect(stage == .notStarted && !stage.isOpen)
        #expect(Access.importLimit(in: stage, shift: 0) == .distantPast)
    }

    @Test func theTrialLastsFourteenDays() {
        let access = Access(trialBegan: start)
        #expect(access.stage(at: start, since: start) == .trial(until: after(days: 14)))
        #expect(access.stage(at: after(days: 13.99), since: start).isOpen)
        #expect(access.stage(at: after(days: 14), since: after(days: 14)) == .ended(on: after(days: 14)))
        #expect(!access.stage(at: after(days: 14), since: after(days: 14)).isOpen)
    }

    @Test func daysAreCountedAsPeopleDo() {
        let end = after(days: 14)
        #expect(Access.daysLeft(until: end, at: start) == 14)
        #expect(Access.daysLeft(until: end, at: after(days: 0.5)) == 14)
        #expect(Access.daysLeft(until: end, at: after(days: 13.5)) == 1)
        // A clock that was set back does not give more days than there are.
        #expect(Access.daysLeft(until: end, at: after(days: -3)) == 14)
    }

    @Test func aShootIsNotCutOff() {
        let access = Access(trialBegan: start), evening = after(days: 13.9)
        #expect(access.stage(at: after(days: 14.2), since: evening).isOpen)
        #expect(access.stage(at: after(days: 14.6), since: evening) == .ended(on: after(days: 14)))
        #expect(access.stage(at: after(days: 14.2), since: after(days: 14.1)) == .ended(on: after(days: 14)))
    }

    @Test func buyingOpensItForGood() {
        let access = Access(trialBegan: start).hearing(.init(isBought: true), at: after(days: 20))
        #expect(access.stage(at: after(days: 4000), since: after(days: 4000)) == .bought)
        #expect(access.trialBegan == start)
    }

    @Test func aBuyerIsBelievedForAWhile() {
        let bought = Access(boughtSeen: start)
        #expect(bought.hearing(.init(), at: after(days: 29)) == bought)
        #expect(bought.hearing(.init(), at: after(days: 31)).boughtSeen == nil)
        #expect(bought.hearing(.init(isRefunded: true), at: after(days: 1)).boughtSeen == nil)
        // Bought again after it was given back.
        #expect(bought.hearing(.init(isBought: true, isRefunded: true), at: after(days: 1)).boughtSeen == after(days: 1))
    }

    @Test func theTrialCannotStartAgain() {
        let access = Access(trialBegan: start)
        #expect(access.hearing(.init(trialBegan: after(days: 30)), at: after(days: 30)).trialBegan == start)
        #expect(access.hearing(.init(), at: after(days: 30)).trialBegan == start)
        #expect(Access().hearing(.init(trialBegan: start), at: after(days: 30)).trialBegan == start)
    }

    @Test func photosFromTheTrialCanAlwaysBeImported() throws {
        let limit = try #require(Access.importLimit(in: .ended(on: after(days: 14)), shift: 3600))
        #expect(limit == after(days: 15).addingTimeInterval(3600))
        #expect(Access.importLimit(in: .trial(until: start), shift: 0) == nil && Access.importLimit(in: .bought, shift: 0) == nil)
    }
}

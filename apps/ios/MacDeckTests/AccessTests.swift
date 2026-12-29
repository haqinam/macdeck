import Foundation
import Testing
@testable import MacDeck

struct AccessTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private func after(days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

    @Test func theUnlockLastsForever() {
        let access = Access(isUnlocked: true, trialStart: start, canBuy: true)
        #expect(access.isOpen(at: after(days: 4000)))
        #expect(access.daysLeft(at: after(days: 1)) == nil)
    }

    @Test func aTestBuildNeverLocks() {
        #expect(Access(isTestBuild: true, trialStart: start, canBuy: true).isOpen(at: after(days: 4000)))
    }

    @Test func locksWhenTheTrialEnds() {
        let access = Access(trialStart: start, canBuy: true)
        #expect(access.isOpen(at: after(days: 2.99)))
        #expect(!access.isOpen(at: after(days: 3)))
    }

    @Test func waitsForTheTrialToBeStarted() {
        #expect(!Access(canBuy: true).isOpen(at: start))
    }

    @Test func daysLeftCountsToday() {
        let access = Access(trialStart: start)
        #expect(access.daysLeft(at: start) == 3)
        #expect(access.daysLeft(at: after(days: 2.5)) == 1)
        #expect(access.daysLeft(at: after(days: 3)) == nil)
    }

    @Test func nobodyIsShutOutWithoutAWayToPay() {
        #expect(Access(trialStart: start).isOpen(at: after(days: 30)))
    }
}

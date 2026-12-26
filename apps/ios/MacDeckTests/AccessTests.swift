import Foundation
import Testing
@testable import MacDeck

struct AccessTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private func after(days: Double) -> Date { start.addingTimeInterval(days * 86_400) }
    private let strict = Access.Limit(trialDays: 7, otherwise: .nothing)
    private let gentle = Access.Limit(trialDays: 7, otherwise: .basics)

    @Test func theUnlockLastsForever() {
        for limit in [strict, gentle] {
            let access = Access(limit: limit, isUnlocked: true, trialStart: start, canBuy: true)
            #expect(access.level(at: after(days: 4000)) == .everything)
            #expect(access.daysLeft(at: after(days: 1)) == nil)
        }
    }

    @Test func aTestBuildNeverLocks() {
        #expect(Access(limit: strict, isTestBuild: true, trialStart: start, canBuy: true).level(at: after(days: 4000)) == .everything)
    }

    @Test func theTrialHasEverythingUntilItEnds() {
        let access = Access(limit: gentle, trialStart: start, canBuy: true)
        #expect(access.level(at: after(days: 6.99)) == .everything)
        #expect(access.level(at: after(days: 7)) == .basics)
        #expect(Access(limit: strict, trialStart: start, canBuy: true).level(at: after(days: 7)) == .nothing)
    }

    @Test func daysLeftCountsToday() {
        let access = Access(limit: gentle, trialStart: start)
        #expect(access.daysLeft(at: start) == 7)
        #expect(access.daysLeft(at: after(days: 6.5)) == 1)
        #expect(access.daysLeft(at: after(days: 7)) == nil)
    }

    @Test func nobodyIsShutOutWithoutAWayToPay() {
        #expect(Access(limit: strict, trialStart: start, canBuy: false).level(at: after(days: 30)) == .everything)
    }

    @MainActor @Test func aLockedButtonOffersTheUnlock() {
        let locked = StageControls(store: Store(isTestBuild: false))
        locked.toggleDeck()
        #expect(!locked.showsDeck && locked.showsUnlock)
        let open = StageControls(store: Store(isTestBuild: true))
        open.toggleDeck()
        #expect(open.showsDeck && !open.showsUnlock)
    }

    /// The trackpad and keyboard are the way into the Mac, so they never ask for money.
    @MainActor @Test func typingIsNeverLocked() {
        let controls = StageControls(store: Store(isTestBuild: false))
        controls.typing = true
        #expect(controls.typing && !controls.showsUnlock)
    }
}

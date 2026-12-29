import StoreKit
import StoreKitTest
import Testing
@testable import MacDeck

/// Runs against `MacDeck.storekit`, so nothing here reaches the App Store.
@MainActor @Suite(.serialized)
struct StoreTests {
    private let session: SKTestSession

    init() throws {
        session = try SKTestSession(configurationFileNamed: "MacDeck")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    @Test func offersBothProducts() async {
        let store = Store(isTestBuild: false)
        await waitUntil { store.unlock != nil }
        #expect(store.unlock?.id == Store.unlockID)
        #expect(store.trial?.price == 0)
        #expect(store.canStartTrial && !store.isOpen)
    }

    @Test func theTrialOpensEverythingOnce() async throws {
        try await session.buyProduct(identifier: Store.trialID)
        let store = Store(isTestBuild: false)
        await waitUntil { store.access.trialStart != nil && store.trial != nil }
        #expect(store.isOpen && store.daysLeft == 3)
        #expect(!store.canStartTrial)
    }

    @Test func anEarlierUnlockIsFoundAndARefundEndsIt() async throws {
        let transaction = try await session.buyProduct(identifier: Store.unlockID)
        let store = Store(isTestBuild: false)
        await waitUntil { store.access.isUnlocked }
        #expect(store.isOpen)
        try session.refundTransaction(identifier: UInt(transaction.id))
        await waitUntil { !store.access.isUnlocked }
        await waitUntil { store.unlock != nil }
        #expect(!store.isOpen)
    }

    /// Long, because a busy Mac can take over ten seconds to pass on a refund.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(100)) }
    }
}

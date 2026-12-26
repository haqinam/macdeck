import StoreKit
import SwiftUI

/// The one-time unlock, and the free trial before it. Apple keeps the record of both, so they follow someone's Apple Account.
@MainActor @Observable
final class Store {
    static let unlockID = "com.roamresilient.macdeck.unlock"
    /// Apple asks apps without a subscription to offer a trial as a free purchase.
    static let trialID = "com.roamresilient.macdeck.trial"

    private(set) var access: Access
    private(set) var unlock: Product?
    private(set) var trial: Product?
    private(set) var isLoading = false
    /// Said after something was tried, such as a purchase that waits for a parent.
    private(set) var message: String?
    private var now = Date.now

    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var trialClock: Task<Void, Never>?

    var level: Access.Level { access.level(at: now) }
    var allowsExtras: Bool { level == .everything }
    var daysLeft: Int? { access.daysLeft(at: now) }
    var canStartTrial: Bool { trial != nil && access.trialStart == nil && !access.isUnlocked }

    init(isTestBuild: Bool = Store.isTestBuild) {
        access = Access(isTestBuild: isTestBuild)
        updates = Task { [weak self] in
            // Purchases made on another device, approved by a parent, or refunded.
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task {
            await refresh()
            await load()
        }
    }

    static var isTestBuild: Bool { Bundle.main.object(forInfoDictionaryKey: "MacDeckIncludesEverything") as? String == "YES" }

    func load() async {
        guard !isLoading, unlock == nil else { return }
        isLoading = true
        defer { isLoading = false }
        let products = (try? await Product.products(for: [Self.unlockID, Self.trialID])) ?? []
        unlock = products.first { $0.id == Self.unlockID }
        trial = products.first { $0.id == Self.trialID }
        access.canBuy = unlock != nil
    }

    func refresh() async {
        var isUnlocked = false
        var trialStart: Date?
        // Leaves out anything refunded. It also works offline.
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement else { continue }
            switch transaction.productID {
            case Self.unlockID: isUnlocked = true
            case Self.trialID: trialStart = transaction.originalPurchaseDate
            default: break
            }
        }
        access.isUnlocked = isUnlocked
        access.trialStart = trialStart
        tick()
    }

    /// Checks the time again, now and when the trial ends.
    func tick() {
        now = .now
        trialClock?.cancel()
        guard let end = access.trialEnd, end > now else { return }
        trialClock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 1))
            if !Task.isCancelled { self?.tick() }
        }
    }

    func buy(_ product: Product, with purchase: PurchaseAction) async {
        message = nil
        do {
            switch try await purchase(product) {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified):
                message = "The App Store couldn't confirm that purchase. Try Restore Purchases."
            case .pending:
                message = "Waiting for approval. MacDeck unlocks by itself when it comes."
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = "The App Store couldn't finish that. You can try again."
        }
    }

    func restore() async {
        message = nil
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = "The App Store isn't answering. Try again in a moment."
            return
        }
        await refresh()
        if !access.isUnlocked { message = "There's no earlier unlock on this Apple Account." }
    }
}

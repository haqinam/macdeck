import Foundation

/// Whether MacDeck is open to use: free for a week, then until it's unlocked.
struct Access: Equatable {
    static let trialDays = 7

    /// Builds for testers come with everything, so a test build never costs anyone their way into their Mac.
    var isTestBuild = false
    var isUnlocked = false
    var trialStart: Date?
    /// False until the App Store has answered, and while it can't offer the unlock.
    var canBuy = false

    private var trialEnd: Date? { trialStart?.addingTimeInterval(Double(Self.trialDays) * 86_400) }

    func isOpen(at now: Date) -> Bool {
        if isTestBuild || isUnlocked { return true }
        if let trialEnd, now < trialEnd { return true }
        // Never shut someone out of their Mac with no way to pay.
        return !canBuy
    }

    /// Counts today, so the last day reads as 1. Nil when no trial is running.
    func daysLeft(at now: Date) -> Int? {
        guard !isTestBuild, !isUnlocked, let trialEnd, now < trialEnd else { return nil }
        return Int((trialEnd.timeIntervalSince(now) / 86_400).rounded(.up))
    }
}

import Foundation

/// What someone can use, worked out from what they've bought. The whole pricing decision is `limit`.
struct Access: Equatable {
    enum Level: Equatable {
        case everything
        /// The Mac's picture, trackpad and keyboard, without the extras.
        case basics
        case nothing
    }

    /// Everything works for `trialDays`. After that, and until someone starts them, they get `otherwise`.
    struct Limit: Equatable {
        var trialDays: Int
        var otherwise: Level
    }

    static let limit = Limit(trialDays: 7, otherwise: .basics)

    var limit = Self.limit
    /// Builds for testers come with everything, so a test build never costs anyone their way into their Mac.
    var isTestBuild = false
    var isUnlocked = false
    var trialStart: Date?
    /// False until the App Store has answered, and while it can't offer the unlock.
    var canBuy = false

    var trialEnd: Date? { trialStart?.addingTimeInterval(Double(limit.trialDays) * 86_400) }

    func level(at now: Date) -> Level {
        if isTestBuild || isUnlocked { return .everything }
        if let trialEnd, now < trialEnd { return .everything }
        // Never shut someone out of their Mac with no way to pay.
        if limit.otherwise == .nothing, !canBuy { return .everything }
        return limit.otherwise
    }

    /// Counts today, so the last day reads as 1. Nil when no trial is running.
    func daysLeft(at now: Date) -> Int? {
        guard !isTestBuild, !isUnlocked, let trialEnd, now < trialEnd else { return nil }
        return Int((trialEnd.timeIntervalSince(now) / 86_400).rounded(.up))
    }
}

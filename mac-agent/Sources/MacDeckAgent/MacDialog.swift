import Foundation

/// A question macOS is asking on the Mac's own screen, such as whether an app may read a folder.
struct MacDialog: Codable, Equatable {
    struct Button: Codable, Equatable {
        let id: Int
        let title: String
    }

    let id: String
    /// What macOS says, with the question first.
    let title: String
    let detail: String
    let buttons: [Button]
    /// False when only a person can answer it, such as one that wants a password.
    let canAnswer: Bool
    /// The buttons that mean yes and no, when it is a plain question with just those two.
    let allow: Int?
    let deny: Int?
    let askedAt: Date

    /// Phones offer Allow and Don't Allow on the lock screen only for these.
    var isYesOrNo: Bool { canAnswer && allow != nil && deny != nil }

    static func == (one: MacDialog, other: MacDialog) -> Bool { one.id == other.id }
}

/// Which of macOS's own programs put questions on the screen, and what can be done about them from afar.
enum DialogSource: String, CaseIterable {
    /// Files, Automation, camera, microphone, local network and firewall questions.
    case permissions = "/System/Library/CoreServices/UserNotificationCenter.app/"
    /// "Would like to control this computer". It only leads to System Settings.
    case accessibility = "/System/Library/PrivateFrameworks/UniversalAccess.framework/"
    /// "Are you sure you want to open it?"
    case opening = "/System/Library/CoreServices/CoreServicesUIAgent.app/"
    /// Passwords and Touch ID.
    case password = "/System/Library/Frameworks/Security.framework/Versions/A/MachServices/SecurityAgent.bundle/"

    /// Goes by where the program is, on the part of the disk nothing can write to. Any app can borrow a name.
    init?(path: String) {
        guard let match = Self.allCases.first(where: { path.hasPrefix($0.rawValue) }) else { return nil }
        self = match
    }

    /// A button in a password dialog is no use without the password.
    var canAnswer: Bool { self != .password }
}

extension MacDialog {
    private static let yes: Set<String> = ["Allow", "OK"]
    private static let no: Set<String> = ["Don't Allow", "Deny"]

    init(id: String, texts: [String], buttons titles: [String], source: DialogSource, askedAt: Date) {
        var texts = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        // Some dialogs have the app's name alone as a heading, and then a sentence that says it again.
        if texts.count > 1, texts[1].hasPrefix(texts[0] + " ") { texts.removeFirst() }
        self.id = id
        title = texts.first ?? "Your Mac is asking something"
        detail = texts.dropFirst().joined(separator: "\n")
        // Buttons without a name, such as the round help button, don't answer anything. They keep their place in the count.
        buttons = titles.enumerated().filter { !$1.isEmpty }.map { Button(id: $0, title: $1) }
        canAnswer = source.canAnswer && !buttons.isEmpty
        self.askedAt = askedAt

        // Never guess. In another language, or with a third choice, the person sees the real buttons in MacDeck instead.
        let plain = buttons.map { Button(id: $0.id, title: $0.title.replacingOccurrences(of: "\u{2019}", with: "'")) }
        let allows = plain.filter { Self.yes.contains($0.title) }, denies = plain.filter { Self.no.contains($0.title) }
        let isPair = canAnswer && plain.count == 2 && allows.count == 1 && denies.count == 1 && !texts.isEmpty
        allow = isPair ? allows[0].id : nil
        deny = isPair ? denies[0].id : nil
    }
}

/// Decides when a dialog is worth a notification, and when one should be taken back.
struct DialogAlerts {
    /// Someone at the Mac will answer it themselves. If they haven't by now, they didn't see it.
    static let patience: TimeInterval = 10
    /// Many dialogs are answered or withdrawn by the app that caused them right away.
    static let settling: TimeInterval = 1.5

    private(set) var sent: Set<String> = []

    /// `idle` is how long nobody has touched the Mac.
    mutating func update(_ dialogs: [MacDialog], idle: TimeInterval, now: Date) -> (send: [MacDialog], withdraw: [String]) {
        let present = Set(dialogs.map(\.id))
        let withdraw = sent.subtracting(present).sorted()
        sent.formIntersection(present)
        let send = dialogs.filter { dialog in
            let age = now.timeIntervalSince(dialog.askedAt)
            return !sent.contains(dialog.id) && age >= (idle > 60 ? Self.settling : Self.patience)
        }
        sent.formUnion(send.map(\.id))
        return (send, withdraw)
    }
}

import Observation
import UIKit
import UserNotifications

/// Notifications for questions on the Mac's screen. iOS passes them on to Apple Watch by itself, buttons included.
@MainActor @Observable
final class Alerts: NSObject {
    static let shared = Alerts()

    enum Status: Equatable {
        /// Not asked yet, or not connected since the app was opened.
        case unknown
        case on, off
        /// Turned off for MacDeck in iOS's own settings.
        case denied
        /// The Mac has no push key, or a MacDeck from before there were alerts.
        case macNotReady, macTooOld
    }

    private(set) var status = Status.unknown
    @ObservationIgnored private var target: (mac: SavedMac, address: URL)?
    @ObservationIgnored private var center: UNUserNotificationCenter { .current() }

    private nonisolated static let allow = "allow", deny = "deny"

    /// Has to happen before the app finishes opening, or iOS drops the button press that opened it.
    func prepare() {
        center.delegate = self
        center.setNotificationCategories(Self.categories)
    }

    static var categories: Set<UNNotificationCategory> {
        // Yes gives an app access, so it takes the owner's face, finger or passcode, or their unlocked Watch. No is always safe.
        let yes = UNNotificationAction(identifier: allow, title: "Allow", options: .authenticationRequired)
        let no = UNNotificationAction(identifier: deny, title: "Don't Allow", options: .destructive)
        return [
            UNNotificationCategory(identifier: "dialog.yesno", actions: [yes, no], intentIdentifiers: []),
            UNNotificationCategory(identifier: "dialog.open", actions: [], intentIdentifiers: [])
        ]
    }

    // MARK: - Turning on and off

    /// Tells the Mac where to send notifications, each time it is connected. Tokens change now and then.
    func update(isWanted: Bool, mac: SavedMac, address: URL) async {
        target = (mac, address)
        guard isWanted else {
            await register(nil)
            status = .off
            return
        }
        // Don't ask for permission to send notifications that would never come.
        guard let answer = await isMacReady(mac, address) else { return }
        guard answer == .on else {
            status = answer
            return
        }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            await register(nil)
            status = .denied
            return
        }
        UIApplication.shared.registerForRemoteNotifications()
    }

    func received(token: Data) {
        let token = token.map { String(format: "%02x", $0) }.joined()
        Task {
            for wait in [0.0, 2, 5, 15] {
                try? await Task.sleep(for: .seconds(wait))
                if await register(token) {
                    status = .on
                    return
                }
            }
        }
    }

    /// `on` means that it can send. Nil when it couldn't be asked.
    private func isMacReady(_ mac: SavedMac, _ address: URL) async -> Status? {
        // It is asked right after connecting, while the first picture fills a slow link.
        for wait in [0.0, 2, 5, 15] {
            try? await Task.sleep(for: .seconds(wait))
            if let answer = await askMac(mac, address) { return answer }
        }
        return nil
    }

    private func askMac(_ mac: SavedMac, _ address: URL) async -> Status? {
        guard let (data, status) = await MacFinder.ask(MacFinder.request("api/push", mac: mac, at: address)) else { return nil }
        if status == 404 { return .macTooOld }
        guard status == 200 else { return nil }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["ready"] as? Bool == true ? .on : .macNotReady
    }

    @discardableResult private func register(_ token: String?) async -> Bool {
        guard let target else { return false }
        var request = MacFinder.request("api/push", mac: target.mac, at: target.address)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: token.map { ["device": $0] } ?? [:])
        return await MacFinder.ask(request)?.status == 200
    }

    // MARK: - Answering

    fileprivate func answer(_ id: String, allow: Bool, asked question: String) async {
        let outcome = await DialogAnswer.send(id, allow: allow, to: MacStore.load())
        guard let problem = outcome.problem else { return }
        // The notification is gone once a button is pressed, so silence would look like success.
        let content = UNMutableNotificationContent()
        content.title = outcome == .gone ? "Already answered" : "Not answered"
        content.body = problem
        content.subtitle = question
        content.sound = outcome == .gone ? nil : .default
        try? await center.add(UNNotificationRequest(identifier: "problem.\(id)", content: content, trigger: nil))
    }

    func withdraw(_ userInfo: [AnyHashable: Any]) {
        guard let ids = userInfo["withdrawn"] as? [String] else { return }
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
}

extension Alerts: UNUserNotificationCenterDelegate {
    // Not the async versions: those tell iOS they're done from a background thread, and UIKit then aborts the app.

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let id = content.userInfo["dialog"] as? String, question = content.body, action = response.actionIdentifier
        Task { @MainActor in
            if let id, action == Self.allow || action == Self.deny {
                await answer(id, allow: action == Self.allow, asked: question)
            }
            completionHandler()
        }
    }

    /// While MacDeck is open, the question is already on the screen in front of them.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.content.userInfo["dialog"] == nil ? [.banner, .sound] : [.list])
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Alerts.shared.prepare()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Alerts.shared.received(token: token)
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Alerts.shared.withdraw(userInfo)
        completionHandler(.newData)
    }
}

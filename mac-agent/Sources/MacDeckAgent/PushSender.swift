import CryptoKit
import Foundation

/// Sends notifications to paired iPhones and iPads through Apple, so they arrive while MacDeck is closed there.
///
/// It needs a push key from the developer account that MacDeck for iPhone is signed with, in `push.json`
/// and the `.p8` file it names, both in MacDeck's Application Support folder. Without them it does nothing.
final class PushSender {
    struct Settings: Codable, Equatable {
        /// The key's file name, next to `push.json`.
        var keyFile: String
        var keyID: String
        var teamID: String
        var topic: String
    }

    enum Result: Equatable { case sent, tokenIsDead, failed(String) }

    private let settings: Settings?
    private let key: P256.Signing.PrivateKey?
    private let session: URLSession
    @Guarded private var signed: (token: String, at: Date)?

    var isReady: Bool { key != nil }

    init(directory: URL? = nil, session: URLSession = URLSession(configuration: .ephemeral)) {
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MacDeck", isDirectory: true)
        self.session = session
        let settings = (try? Data(contentsOf: folder.appendingPathComponent("push.json")))
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        self.settings = settings
        key = settings
            .flatMap { try? String(contentsOf: folder.appendingPathComponent(($0.keyFile as NSString).lastPathComponent), encoding: .utf8) }
            .flatMap { try? P256.Signing.PrivateKey(pemRepresentation: $0) }
    }

    // MARK: - What is sent

    static func alert(for dialog: MacDialog, on mac: String) -> [String: Any] {
        var aps: [String: Any] = [
            "alert": ["title": mac, "body": String(dialog.title.prefix(400))],
            "sound": "default",
            // Work is stuck until someone answers, so it may break through a Focus that allows it.
            "interruption-level": "time-sensitive",
            "thread-id": "dialogs"
        ]
        aps["category"] = dialog.isYesOrNo ? "dialog.yesno" : "dialog.open"
        return ["aps": aps, "dialog": dialog.id]
    }

    static func withdrawal(of ids: [String]) -> [String: Any] {
        ["aps": ["content-available": 1], "withdrawn": ids]
    }

    // MARK: - Sending

    /// TestFlight and App Store copies use Apple's main server, and copies run from Xcode use the sandbox.
    /// A device token doesn't say which, so the second is tried when the first doesn't know it.
    func send(_ payload: [String: Any], to device: String, id: String?, expiresIn lifetime: TimeInterval, completion: @escaping (Result) -> Void) {
        send(payload, to: device, id: id, lifetime: lifetime, hosts: ["api.push.apple.com", "api.sandbox.push.apple.com"], completion: completion)
    }

    private func send(_ payload: [String: Any], to device: String, id: String?, lifetime: TimeInterval, hosts: [String], completion: @escaping (Result) -> Void) {
        guard let host = hosts.first, let settings, let token = authorization(),
              let body = try? JSONSerialization.data(withJSONObject: payload),
              let url = URL(string: "https://\(host)/3/device/\(device)") else {
            completion(.failed("Not set up"))
            return
        }
        let isAlert = (payload["aps"] as? [String: Any])?["alert"] != nil
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("bearer \(token)", forHTTPHeaderField: "authorization")
        request.setValue(settings.topic, forHTTPHeaderField: "apns-topic")
        request.setValue(isAlert ? "alert" : "background", forHTTPHeaderField: "apns-push-type")
        // Apple refuses background messages sent as urgent.
        request.setValue(isAlert ? "10" : "5", forHTTPHeaderField: "apns-priority")
        request.setValue(String(Int(Date().timeIntervalSince1970 + lifetime)), forHTTPHeaderField: "apns-expiration")
        // Names the notification on the phone too, so it can be taken back once it's answered.
        if let id { request.setValue(id, forHTTPHeaderField: "apns-collapse-id") }

        session.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 {
                completion(.sent)
                return
            }
            let reason = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["reason"] as? String
            if reason == "ExpiredProviderToken" || reason == "InvalidProviderToken" { self?.signed = nil }
            if reason == "BadDeviceToken" || reason == "BadEnvironmentKeyInToken", hosts.count > 1, let self {
                self.send(payload, to: device, id: id, lifetime: lifetime, hosts: Array(hosts.dropFirst()), completion: completion)
            } else if reason == "Unregistered" || reason == "BadDeviceToken" {
                completion(.tokenIsDead)
            } else {
                completion(.failed(reason ?? error?.localizedDescription ?? "Status \(status)"))
            }
        }.resume()
    }

    /// Apple wants a fresh signature at least every hour, but not more often than every 20 minutes.
    func authorization(now: Date = Date()) -> String? {
        guard let settings, let key else { return nil }
        if let signed, now.timeIntervalSince(signed.at) < 40 * 60, now >= signed.at { return signed.token }
        func encode(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        guard let header = try? JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": settings.keyID]),
              let claims = try? JSONSerialization.data(withJSONObject: ["iss": settings.teamID, "iat": Int(now.timeIntervalSince1970)]) else { return nil }
        let message = encode(header) + "." + encode(claims)
        guard let signature = try? key.signature(for: Data(message.utf8)) else { return nil }
        let token = message + "." + encode(signature.rawRepresentation)
        signed = (token, now)
        return token
    }
}

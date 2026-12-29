import Foundation

/// Answers a question on the Mac without opening MacDeck, from a button on a notification.
enum DialogAnswer {
    enum Outcome: Equatable {
        case done, gone, refused, paused, notPaired, unreachable

        /// What to tell the person, or nil when there is nothing they need to know.
        var problem: String? {
            switch self {
            case .done: nil
            case .gone: "Your Mac isn't asking this anymore."
            case .refused: "macOS didn't accept the answer. Open MacDeck to click the button yourself."
            case .paused: "MacDeck is paused on your Mac, so your answer wasn't used."
            case .notPaired: "This device isn't paired with your Mac anymore."
            case .unreachable: "Your answer didn't reach your Mac. Check that Tailscale is on, then open MacDeck to answer."
            }
        }

        init(status: Int) {
            switch status {
            case 200: self = .done
            case 410: self = .gone
            case 409: self = .refused
            case 423: self = .paused
            case 401: self = .notPaired
            default: self = .unreachable
            }
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        // Tailscale may still be waking up on a phone that was just picked up.
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForResource = 10
        return URLSession(configuration: configuration)
    }()

    /// iOS gives a notification's button about 30 seconds, so this gives up before then.
    static func send(_ id: String, allow: Bool, to mac: SavedMac?) async -> Outcome {
        guard let mac else { return .notPaired }
        let giveUp = Date(timeIntervalSinceNow: 14)
        repeat {
            // The Mac may have moved to another address since MacDeck was last open.
            if let (address, _) = await MacFinder.firstToAnswer(mac.candidates) {
                var request = MacFinder.request("api/dialogs/answer", mac: mac, at: address)
                request.httpMethod = "POST"
                request.httpBody = try? JSONSerialization.data(withJSONObject: ["id": id, "allow": allow])
                guard let (_, response) = try? await session.data(for: request) else { return .unreachable }
                return Outcome(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            try? await Task.sleep(for: .seconds(1))
        } while Date.now < giveUp
        return .unreachable
    }
}

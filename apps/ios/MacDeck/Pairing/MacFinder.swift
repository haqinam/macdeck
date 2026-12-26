import Foundation

/// Finds which of a Mac's addresses answers, and pairs with it.
enum MacFinder {
    struct Health: Decodable {
        let app: String
        let hostname: String
        let port: Int?
        let tailscaleIP: String?
        let tailscaleDNS: String?
        let tailscaleUrl: String?
        let lanIP: String?
    }

    enum PairingError: LocalizedError {
        case unreachable, wrongCode, tooManyAttempts, notMacDeck

        var errorDescription: String? {
            switch self {
            case .unreachable: "Your Mac didn't answer. Check that MacDeck is running on it, and that Tailscale is on here and on the Mac."
            case .wrongCode: "That code didn't match. Codes work once, so use the one your Mac shows now."
            case .tooManyAttempts: "Too many tries. Wait five minutes, then scan the code again."
            case .notMacDeck: "That code isn't from MacDeck. Click MacDeck in your Mac's menu bar to see the right one."
            }
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// Reads what the Mac's code or the person typed: a link with a PIN, or a bare name or address.
    static func parse(_ text: String) -> (address: URL, pin: String?)? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let hasScheme = text.contains("://")
        if !hasScheme { text = "http://" + text }
        guard var parts = URLComponents(string: text), let host = parts.host, !host.isEmpty,
              parts.scheme == "http" || parts.scheme == "https" else { return nil }
        let pin = parts.queryItems?.first { $0.name == "pin" }?.value
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        if !hasScheme, parts.port == nil { parts.port = 9455 }
        return parts.url.map { ($0, pin) }
    }

    /// Asks every address at once and returns the first that answers.
    static func firstToAnswer(_ addresses: [URL]) async -> (URL, Health)? {
        await withTaskGroup(of: (URL, Health)?.self) { group in
            for address in addresses {
                group.addTask {
                    guard let (data, _) = try? await session.data(from: address.appending(path: "api/health")),
                          let health = try? JSONDecoder().decode(Health.self, from: data),
                          health.app == "MacDeck" else { return nil }
                    return (address, health)
                }
            }
            for await answer in group {
                if let answer {
                    group.cancelAll()
                    return answer
                }
            }
            return nil
        }
    }

    static func pair(address: URL, pin: String, deviceName: String) async throws -> SavedMac {
        guard let (_, health) = await firstToAnswer([address]) else { throw PairingError.unreachable }

        struct Answer: Decodable { let token: String }
        var request = URLRequest(url: address.appending(path: "api/pair"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["pin": pin, "deviceName": deviceName])
        guard let (data, response) = try? await session.data(for: request) else { throw PairingError.unreachable }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 429: throw PairingError.tooManyAttempts
        default: throw PairingError.wrongCode
        }
        let token = try JSONDecoder().decode(Answer.self, from: data).token
        return SavedMac(name: health.hostname, token: token, addresses: addresses(from: health, pairedAt: address), lastWorking: nil)
    }

    /// Tailscale's own address first: it skips name lookup and the extra HTTPS proxy, and
    /// Tailscale already encrypts it. A local address is kept only if the person paired with one,
    /// because outside Tailscale nothing encrypts the connection.
    static func addresses(from health: Health, pairedAt address: URL) -> [URL] {
        let port = health.port ?? 9455
        var found: [String] = []
        if let ip = health.tailscaleIP, !ip.isEmpty { found.append("http://\(ip):\(port)") }
        if let name = health.tailscaleDNS, !name.isEmpty { found.append("http://\(name):\(port)") }
        if let url = health.tailscaleUrl, !url.isEmpty { found.append(url) }
        found.append(address.absoluteString)
        var seen = Set<String>()
        return found.filter { seen.insert($0).inserted }.compactMap(URL.init(string:))
    }

    static func isTokenRejected(_ mac: SavedMac, at address: URL) async -> Bool {
        var request = URLRequest(url: address.appending(path: "api/state"))
        request.setValue("Bearer \(mac.token)", forHTTPHeaderField: "Authorization")
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 401
    }

    static func icon(for app: MacState.App, mac: SavedMac, at address: URL) async -> Data? {
        await icon([URLQueryItem(name: "bundle", value: app.bundleId)], mac: mac, at: address)
    }

    static func icon(for app: MacState.InstalledApp, mac: SavedMac, at address: URL) async -> Data? {
        await icon([URLQueryItem(name: "path", value: app.path)], mac: mac, at: address)
    }

    private static func icon(_ items: [URLQueryItem], mac: SavedMac, at address: URL) async -> Data? {
        var request = URLRequest(url: address.appending(path: "api/icon").appending(queryItems: items))
        request.setValue("Bearer \(mac.token)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

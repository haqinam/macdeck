import Foundation
import Darwin
import SystemConfiguration

final class TailscaleDiscovery {
    private static let candidatePaths = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/local/bin/tailscale",
        "/usr/bin/tailscale"
    ]

    static func tailscaleBinary() -> String? {
        for path in candidatePaths {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    /// Whether this Mac has Tailscale at all, even if it is off right now.
    static var isInstalled: Bool { tailscaleBinary() != nil }

    /// Read from the network interfaces, so looking changes nothing.
    static func addresses() -> NetworkChanges.Addresses {
        let found = localIPv4()
        return NetworkChanges.Addresses(lan: found.lan, tailscale: found.tailscale)
    }

    /// What can be known at once, without asking Tailscale's tool.
    static func glance(port: Int) -> NetworkInfo {
        describe(port: port, tailscaleIP: localIPv4().tailscale, tailscaleDNS: nil, serveActive: false)
    }

    /// Everything about how to reach this Mac. Can take seconds, so call it off the main thread.
    static func discover(port: Int) -> NetworkInfo {
        var tsIP = localIPv4().tailscale
        var tsDNS: String?
        var serveActive = false

        if let bin = tailscaleBinary() {
            if let statusOut = runCLI(bin, args: ["status", "--json"]),
               let data = statusOut.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               json["BackendState"] as? String == "Running",
               let selfNode = json["Self"] as? [String: Any] {
                if let ips = selfNode["TailscaleIPs"] as? [String] {
                    tsIP = ips.first(where: { !$0.contains(":") }) ?? tsIP
                }
                if let dns = selfNode["DNSName"] as? String {
                    tsDNS = dns.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                }
            }

            if let serveOut = runCLI(bin, args: ["serve", "status"]), serveOut.contains(":\(port)") {
                serveActive = true
            }
        }
        return describe(port: port, tailscaleIP: tsIP, tailscaleDNS: tsDNS, serveActive: serveActive)
    }

    private static func describe(port: Int, tailscaleIP tsIP: String?, tailscaleDNS tsDNS: String?, serveActive: Bool) -> NetworkInfo {
        let hostname = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"
        let lanIP = localIPv4().lan
        let lanUrl = lanIP.map { "http://\($0):\(port)" }
        let tsUrl: String?
        if let dns = tsDNS, !dns.isEmpty {
            tsUrl = serveActive ? "https://\(dns)" : "http://\(dns):\(port)"
        } else if let ip = tsIP {
            tsUrl = "http://\(ip):\(port)"
        } else {
            tsUrl = nil
        }

        // Without HTTPS, the number is safer than the name: iOS allows plain http to Tailscale's addresses, not to every name.
        let numbered = serveActive ? nil : tsIP.map { "http://\($0):\(port)" }
        let preferred = numbered ?? tsUrl ?? lanUrl ?? "http://127.0.0.1:\(port)"
        return NetworkInfo(
            hostname: hostname,
            port: port,
            lanIP: lanIP,
            lanUrl: lanUrl,
            tailscaleIP: tsIP,
            tailscaleDNS: tsDNS,
            tailscaleUrl: tsUrl,
            tailscaleServeActive: serveActive,
            preferredUrl: preferred
        )
    }

    struct SignIn { let expiry: Date? }

    /// When this Mac's Tailscale sign-in ends, if it does. Nil if Tailscale isn't running.
    static func signIn() -> SignIn? {
        guard let bin = tailscaleBinary(),
              let out = runCLI(bin, args: ["status", "--self", "--json"]),
              let json = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else { return nil }
        return signIn(from: json)
    }

    static func signIn(from status: [String: Any]) -> SignIn? {
        guard status["BackendState"] as? String == "Running" else { return nil }
        let text = (status["Self"] as? [String: Any])?["KeyExpiry"] as? String
        return SignIn(expiry: text.flatMap { ISO8601DateFormatter().date(from: $0) })
    }

    /// How Tailscale reaches a peer: straight to it, or through a relay, which adds latency.
    static func route(to peerIP: String) -> (direct: Bool, relay: String)? {
        guard let bin = tailscaleBinary(),
              let out = runCLI(bin, args: ["status", "--json"]),
              let json = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
              let peers = json["Peer"] as? [String: [String: Any]],
              let peer = peers.values.first(where: { ($0["TailscaleIPs"] as? [String])?.contains(peerIP) == true })
        else { return nil }
        let direct = (peer["CurAddr"] as? String)?.isEmpty == false
        return (direct, peer["Relay"] as? String ?? "")
    }

    @discardableResult
    static func enableTailscaleServe(port: Int) -> (ok: Bool, output: String) {
        guard let bin = tailscaleBinary() else {
            return (false, "Install Tailscale first.")
        }
        // Waits for as long as it takes the person to allow HTTPS in their Tailscale account.
        let result = CommandLineTool.run(bin, ["serve", "--bg", "--https=443", "http://127.0.0.1:\(port)"], timeout: 15, includesErrors: true)
        return (result?.status == 0, result?.output ?? "")
    }

    private static func runCLI(_ executable: String, args: [String]) -> String? {
        guard let result = CommandLineTool.run(executable, args), result.status == 0 else { return nil }
        return result.output
    }

    /// This Mac's own addresses, read from its network interfaces.
    private static func localIPv4() -> (lan: String?, tailscale: String?) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (nil, nil) }
        defer { freeifaddrs(ifaddr) }

        var wifi: String?, other: String?, tailscale: String?
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            cursor = current.pointee.ifa_next
            let flags = Int32(current.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: current.pointee.ifa_name)
            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: hostBuffer)
            if name.hasPrefix("utun") {
                // Tunnels. Only Tailscale's addresses are any use to a client.
                if NetworkTrust.isPrivate(ipv4: ip.split(separator: ".").compactMap { UInt8($0) }) { tailscale = ip }
            } else if !ip.hasPrefix("169.254.") {
                if name == "en0" || name == "en1" { wifi = wifi ?? ip } else { other = other ?? ip }
            }
        }
        return (wifi ?? other, tailscale)
    }
}

/// Decides which of macOS's network reports are worth asking Tailscale about.
struct NetworkChanges {
    struct Addresses: Equatable {
        var lan: String?
        var tailscale: String?
    }

    enum Action: Equatable {
        case ignore, check
        case lookAgain(after: TimeInterval)
    }

    /// Even an address that keeps changing gets no more than one check in this time.
    static let gap: TimeInterval = 60

    private var last: (addresses: Addresses, at: TimeInterval)?
    private var laterAt: TimeInterval?

    mutating func checked(_ addresses: Addresses, at now: TimeInterval) {
        last = (addresses, now)
    }

    mutating func reported(_ addresses: Addresses, at now: TimeInterval) -> Action {
        guard let last else { return .check }
        guard addresses != last.addresses else { return .ignore }
        let wait = last.at + Self.gap - now
        guard wait > 0 else { return .check }
        // One look is enough, however many reports come before it.
        if let laterAt, laterAt > now { return .ignore }
        laterAt = now + wait
        return .lookAgain(after: wait)
    }
}

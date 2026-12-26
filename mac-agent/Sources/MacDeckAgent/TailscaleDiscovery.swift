import Foundation
import Darwin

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

    static func discover(port: Int) -> NetworkInfo {
        let hostname = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let lanIP = detectLANIPv4()
        let lanUrl = lanIP.map { "http://\($0):\(port)" }

        var tsIP: String?
        var tsDNS: String?
        var serveActive = false

        if let bin = tailscaleBinary() {
            if let statusOut = runCLI(bin, args: ["status", "--json"]),
               let data = statusOut.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let selfNode = json["Self"] as? [String: Any] {
                if let ips = selfNode["TailscaleIPs"] as? [String] {
                    tsIP = ips.first(where: { !$0.contains(":") }) ?? ips.first
                }
                if let dns = selfNode["DNSName"] as? String {
                    tsDNS = dns.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                }
            }

            if let serveOut = runCLI(bin, args: ["serve", "status"]) {
                if serveOut.contains(":\(port)") || serveOut.contains("127.0.0.1:\(port)") || serveOut.contains("localhost:\(port)") {
                    serveActive = true
                }
            }
        }

        let tsUrl: String?
        if let dns = tsDNS, !dns.isEmpty {
            tsUrl = serveActive ? "https://\(dns)" : "http://\(dns):\(port)"
        } else if let ip = tsIP {
            tsUrl = "http://\(ip):\(port)"
        } else {
            tsUrl = nil
        }

        let preferred = tsUrl ?? lanUrl ?? "http://127.0.0.1:\(port)"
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
            return (false, "Tailscale CLI not found. Install Tailscale from tailscale.com or the Mac App Store.")
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = ["serve", "--bg", "--https=443", "http://127.0.0.1:\(port)"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""
            return (proc.terminationStatus == 0, text.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return (false, error.localizedDescription)
        }
    }

    private static func runCLI(_ executable: String, args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private static func detectLANIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostBuffer)
                    if !ip.hasPrefix("169.254.") && !ip.hasPrefix("100.") {
                        if name == "en0" || name == "en1" {
                            return ip
                        }
                        if fallback == nil {
                            fallback = ip
                        }
                    }
                }
            }
            cursor = current.pointee.ifa_next
        }
        return fallback
    }
}

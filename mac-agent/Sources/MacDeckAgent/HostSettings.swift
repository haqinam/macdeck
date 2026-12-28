import Foundation
import Network
import ServiceManagement

/// Choices made in the menu bar, kept between launches.
enum HostSettings {
    private static let store = UserDefaults.standard

    /// Off by default when Tailscale is available, because nothing encrypts a direct Wi-Fi connection.
    static func allowsLocalNetwork(hasTailscale: Bool) -> Bool {
        store.object(forKey: "allowsLocalNetwork") as? Bool ?? !hasTailscale
    }

    static func setAllowsLocalNetwork(_ allowed: Bool) { store.set(allowed, forKey: "allowsLocalNetwork") }

    static var staysReachable: Bool {
        get { store.object(forKey: "staysReachable") as? Bool ?? true }
        set { store.set(newValue, forKey: "staysReachable") }
    }

    static var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                print("[MacDeck] Login item: \(error.localizedDescription)")
            }
            Keeper.follow(opensAtLogin: opensAtLogin)
        }
    }

    /// A phone can only find a Mac that is running MacDeck, so open at login unless the person has said no.
    static func enableLoginItemOnFirstLaunch() {
        guard Bundle.main.bundlePath.hasSuffix(".app"), !store.bool(forKey: "offeredLoginItem") else { return }
        store.set(true, forKey: "offeredLoginItem")
        opensAtLogin = true
    }
}

enum NetworkTrust {
    /// Whether the peer is this Mac itself or is reaching it through Tailscale.
    static func isPrivate(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let address): return isPrivate(ipv4: Array(address.rawValue))
        case .ipv6(let address):
            if let mapped = address.asIPv4 { return isPrivate(ipv4: Array(mapped.rawValue)) }
            return address.isLoopback || address.rawValue.starts(with: [0xFD, 0x7A, 0x11, 0x5C, 0xA1, 0xE0])
        default: return false
        }
    }

    /// Loopback, or Tailscale's 100.64.0.0/10.
    static func isPrivate(ipv4 bytes: [UInt8]) -> Bool {
        bytes.count == 4 && (bytes[0] == 127 || (bytes[0] == 100 && bytes[1] & 0xC0 == 64))
    }
}

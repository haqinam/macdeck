import Foundation
import ServiceManagement

/// What could cut this Mac's devices off while nobody is there, and what to do about it.
/// The Mac words it, so that every device says the same.
struct Reachability: Encodable, Equatable {
    struct Item: Encodable, Equatable {
        enum Level: String, Encodable { case good, note, warning }
        let id: String
        let level: Level
        let title: String
        let detail: String
    }

    let items: [Item]

    struct Facts {
        var opensAtLogin = true
        var reopens = true
        /// Nil when it couldn't be read.
        var hasFileVault: Bool?
        var logsInByItself = false
        var installsUpdates: Bool?
        var hasTailscale = true
        /// Nil if the key doesn't expire.
        var keyExpiry: Date?
        var staysAwake = true
        var isOnPower = true
        var isLaptop = true
    }

    init(_ facts: Facts, now: Date = Date()) {
        var items: [Item] = []
        func add(_ id: String, _ level: Item.Level, _ title: String, _ detail: String) {
            items.append(Item(id: id, level: level, title: title, detail: detail))
        }

        if !facts.opensAtLogin {
            add("login", .warning, "MacDeck doesn't open at login", "Turn on Open at Login in MacDeck's settings on your Mac.")
        } else if !facts.reopens {
            add("login", .warning, "Won't reopen after a crash", "On your Mac, open System Settings, then General, Login Items, and allow MacDeck in the background.")
        } else {
            add("login", .good, "Opens by itself", "At login, and again if it ever crashes or freezes.")
        }

        if facts.hasFileVault == true {
            add("restart", .warning, "A restart needs you at the Mac", "FileVault keeps your Mac locked, and off Tailscale, until someone enters the password on it.")
        } else if facts.logsInByItself {
            add("restart", .good, "Comes back after a restart", "Your Mac logs in by itself.")
        } else {
            add("restart", .warning, "A restart needs you at the Mac", "MacDeck opens once someone logs in on it.")
        }

        if facts.installsUpdates == true {
            add("updates", .warning, "macOS can restart to update", "On your Mac, open System Settings, then General, Software Update, Automatic Updates, and turn off installing macOS updates.")
        } else if facts.installsUpdates == false {
            add("updates", .good, "macOS updates wait for you", "Your Mac won't restart by itself to install one.")
        }

        if !facts.hasTailscale {
            add("tailscale", .warning, "Tailscale is off", "Your Mac can only be reached on its own Wi-Fi.")
        } else if let expiry = facts.keyExpiry {
            let days = Int((expiry.timeIntervalSince(now) / 86_400).rounded(.down))
            let date = expiry.formatted(date: .abbreviated, time: .omitted)
            if days < 30 {
                add("tailscale", .warning, days < 0 ? "Tailscale has signed this Mac out" : "Tailscale signs this Mac out soon",
                    "\(days < 0 ? "It expired" : "It expires") on \(date). Sign in again on the Mac, or turn off key expiry for it in Tailscale's admin console.")
            } else {
                add("tailscale", .good, "Tailscale is on", "Signed in until \(date).")
            }
        } else {
            add("tailscale", .good, "Tailscale is on", "Its sign-in doesn't expire.")
        }

        if !facts.staysAwake {
            add("power", .warning, "Your Mac can go to sleep", "Turn on Stay Awake When Plugged In in MacDeck's settings on your Mac.")
        } else if !facts.isOnPower {
            add("power", .warning, "Running on battery", "Your Mac can fall asleep when no device is connected. Plug it in.")
        } else {
            add("power", .good, "Stays awake", facts.isLaptop ? "While it's plugged in and the lid is open." : "For as long as it's on.")
        }
        self.items = items
    }

    /// Asks a few tools, so call it off the main thread.
    static func check(port: Int) -> Reachability {
        var facts = Facts()
        facts.opensAtLogin = HostSettings.opensAtLogin
        facts.reopens = Keeper.isOn
        if let vault = CommandLineTool.run("/usr/bin/fdesetup", ["status"]) {
            facts.hasFileVault = vault.output.contains("FileVault is On") ? true : vault.output.contains("FileVault is Off") ? false : nil
        }
        facts.logsInByItself = preference("autoLoginUser", in: "com.apple.loginwindow") != nil
        facts.installsUpdates = preference("AutomaticallyInstallMacOSUpdates", in: "com.apple.SoftwareUpdate") as? Bool
        let tailscale = TailscaleDiscovery.signIn()
        facts.hasTailscale = tailscale != nil || TailscaleDiscovery.glance(port: port).tailscaleIP != nil
        facts.keyExpiry = tailscale?.expiry
        facts.staysAwake = HostSettings.staysReachable
        facts.isOnPower = Wakefulness.isOnPower
        facts.isLaptop = Wakefulness.hasBattery
        return Reachability(facts)
    }

    private static func preference(_ key: String, in domain: String) -> Any? {
        NSDictionary(contentsOfFile: "/Library/Preferences/\(domain).plist")?[key]
    }
}

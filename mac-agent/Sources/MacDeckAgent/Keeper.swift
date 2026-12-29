import AppKit
import ServiceManagement

/// Opens MacDeck again after a crash or a freeze, because a person who is away can't.
/// macOS runs this app with `--check` every 15 seconds, apart from the copy that serves the phones.
enum Keeper {
    static let argument = "--check"
    private static let agent = SMAppService.agent(plistName: "com.macdeck.host.keeper.plist")
    private static let store = UserDefaults.standard

    // MARK: - In the app

    /// Follows "Open at login". Leaves it alone if the person switched it off in System Settings.
    static func follow(opensAtLogin: Bool) {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        do {
            if !opensAtLogin {
                if agent.status == .enabled { try agent.unregister() }
            } else if agent.status == .notRegistered || agent.status == .notFound {
                try agent.register()
            }
        } catch {
            print("[MacDeck] Keeper: \(error.localizedDescription)")
        }
    }

    /// macOS can call it enabled while it fails to start it, so go by whether it has run.
    static var isOn: Bool { agent.status == .enabled && isRunning(lastRun: lastRun, now: Date()) }

    private static var lastRun: Date? { store.object(forKey: "keeperRan") as? Date }

    /// It runs every 15 seconds. A busy Mac can be late.
    static func isRunning(lastRun: Date?, now: Date) -> Bool {
        lastRun.map { abs(now.timeIntervalSince($0)) < 75 } ?? false
    }

    /// After the app was replaced by a copy with another signature, macOS can keep the check on its list and never start
    /// it again. Taking it off and putting it back repairs that. Once per launch: if it doesn't help, more won't either.
    /// A person who switched it off in System Settings is left alone, because the status isn't `enabled` then.
    static func repairIfStuck(after delay: TimeInterval = 90) {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard HostSettings.opensAtLogin, agent.status == .enabled, !isRunning(lastRun: lastRun, now: Date()) else { return }
            NSLog("MacDeck's check isn't being started. Registering it again.")
            agent.unregister { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    do { try agent.register() } catch { NSLog("MacDeck's check: \(error.localizedDescription)") }
                }
            }
        }
    }

    /// Someone who chooses Quit means it.
    static func appWasQuit() {
        store.set(true, forKey: "wasQuit")
        store.synchronize()
    }
    static func appOpened() { store.removeObject(forKey: "wasQuit") }

    // MARK: - The check

    enum Sighting { case missing, answering, silent }
    enum Action { case wait, open, replace }

    struct Memory: Codable, Equatable {
        var trouble: Trouble?
        var lastReplaced: Date?

        struct Trouble: Codable, Equatable {
            var isMissing: Bool
            var since: Date
            var lastSeen: Date
        }
    }

    /// An update closes MacDeck for a moment, and a busy Mac can be slow to answer. Neither is a reason to step in.
    static func decide(_ sighting: Sighting, at now: Date, memory: inout Memory) -> Action {
        guard sighting != .answering else {
            memory.trouble = nil
            return .wait
        }
        let isMissing = sighting == .missing
        // After sleep or a restart, what was seen before says nothing about now.
        if var trouble = memory.trouble, trouble.isMissing == isMissing, (0..<60).contains(now.timeIntervalSince(trouble.lastSeen)) {
            trouble.lastSeen = now
            memory.trouble = trouble
        } else {
            memory.trouble = Memory.Trouble(isMissing: isMissing, since: now, lastSeen: now)
        }
        let lasted = now.timeIntervalSince(memory.trouble?.since ?? now)
        if isMissing {
            guard lasted >= 25 else { return .wait }
            memory.trouble = nil
            return .open
        }
        // If a fresh copy freezes too, starting over again and again would help nobody.
        guard lasted >= 180, now.timeIntervalSince(memory.lastReplaced ?? .distantPast) > 900 else { return .wait }
        memory.trouble = nil
        memory.lastReplaced = now
        return .replace
    }

    /// Runs one check and exits.
    static func runCheck() -> Never {
        store.set(Date(), forKey: "keeperRan")
        store.synchronize()
        guard let identifier = Bundle.main.bundleIdentifier, !store.bool(forKey: "wasQuit") else { exit(0) }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
            $0.processIdentifier != getpid() && !$0.isTerminated
        }
        var memory = store.data(forKey: "keeper").flatMap { try? JSONDecoder().decode(Memory.self, from: $0) } ?? Memory()
        let before = memory
        let isFrozen = !apps.isEmpty && doesNotAnswer() && !isOverloaded(load: load(), cores: ProcessInfo.processInfo.activeProcessorCount)
        let action = decide(apps.isEmpty ? .missing : isFrozen ? .silent : .answering, at: Date(), memory: &memory)
        if memory != before {
            store.set(try? JSONEncoder().encode(memory), forKey: "keeper")
            store.synchronize()
        }

        switch action {
        case .wait: break
        case .open: open()
        case .replace:
            NSLog("MacDeck stopped answering. Opening it again.")
            apps.forEach { kill($0.processIdentifier, SIGKILL) }
            sleep(1)
            open()
        }
        exit(0)
    }

    /// Everything is slow then, so a healthy MacDeck can look frozen, and someone may be using it.
    static func isOverloaded(load: Double, cores: Int) -> Bool { load > Double(cores) * 2 }

    private static func load() -> Double {
        var averages = [0.0]
        return getloadavg(&averages, 1) == 1 ? averages[0] : 0
    }

    private static func open() {
        // Through macOS, so that the app has its own permissions and outlives this check.
        _ = CommandLineTool.run("/usr/bin/open", ["-g", "-n", Bundle.main.bundlePath], timeout: 20)
    }

    /// Frozen means it takes the connection and then says nothing. When the connection is refused, the app
    /// is starting or can't get its port, and it keeps trying by itself.
    private static func doesNotAnswer() -> Bool {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:9455/api/health")!)
        request.timeoutInterval = 10
        let done = DispatchSemaphore(value: 0)
        var timedOut = false
        URLSession(configuration: .ephemeral).dataTask(with: request) { _, _, error in
            timedOut = (error as? URLError)?.code == .timedOut
            done.signal()
        }.resume()
        done.wait()
        return timedOut
    }
}

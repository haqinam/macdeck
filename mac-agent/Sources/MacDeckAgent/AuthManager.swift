import Foundation
import Combine
import Security

final class AuthManager: ObservableObject {
    @Published private(set) var pairingPin: String
    /// Mirrors `records` on the main thread, for the panel.
    @Published private(set) var sessions: [ConnectedSession] = []

    private let lock = NSLock()
    /// The PIN to check against. `pairingPin` mirrors it on the main thread for the menu.
    private var activePin = ""
    /// The paired devices, guarded by `lock`. Requests arrive on other threads than the one the panel reads on.
    private var records: [ConnectedSession] = []
    private let storageURL: URL
    /// The list as it was last known to be good, in case the main file is damaged.
    private let backupURL: URL
    private var failedAttempts: [String: (count: Int, resetAt: Date)] = [:]
    private var failuresOnCurrentPin = 0
    private let pinIsFixed: Bool

    private static let maxFailuresPerHost = 8
    private static let maxFailuresPerPin = 20

    init(customPin: String? = nil, storageDirectory: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = storageDirectory ?? appSupport.appendingPathComponent("MacDeck", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("sessions.json")
        self.backupURL = dir.appendingPathComponent("sessions-backup.json")

        if let pin = customPin, pin.count >= 4 {
            self.pairingPin = pin
            self.pinIsFixed = true
        } else {
            self.pairingPin = AuthManager.generatePin()
            self.pinIsFixed = false
        }

        self.activePin = pairingPin
        loadSessions()
    }

    static func generatePin() -> String {
        var bytes = [UInt8](repeating: 0, count: 4)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let num = bytes.reduce(0) { ($0 << 8) | UInt32($1) } % 1_000_000
        return String(format: "%06u", num)
    }

    static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    func rotatePin() {
        lock.lock()
        rotatePinLocked()
        lock.unlock()
    }

    private func rotatePinLocked() {
        failuresOnCurrentPin = 0
        activePin = AuthManager.generatePin()
        let next = activePin
        DispatchQueue.main.async {
            self.pairingPin = next
        }
    }

    /// Strips the ephemeral port, so that reconnecting doesn't reset a caller's attempt count.
    static func hostKey(from remoteAddress: String) -> String {
        guard let colon = remoteAddress.lastIndex(of: ":") else {
            // IPv6 endpoints print as "address.port".
            return remoteAddress
        }
        let tail = remoteAddress[remoteAddress.index(after: colon)...]
        if remoteAddress.filter({ $0 == ":" }).count > 1 {
            guard let dot = remoteAddress.lastIndex(of: "."), dot > colon else { return remoteAddress }
            return String(remoteAddress[..<dot])
        }
        return tail.allSatisfy(\.isNumber) ? String(remoteAddress[..<colon]) : remoteAddress
    }

    func pair(pin: String, deviceName: String, remoteAddress: String) -> Result<ConnectedSession, PairError> {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        let host = Self.hostKey(from: remoteAddress)
        if let record = failedAttempts[host], record.resetAt > now, record.count >= Self.maxFailuresPerHost {
            return .failure(.rateLimited)
        }

        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == activePin else {
            var count = 1
            if let existing = failedAttempts[host], existing.resetAt > now {
                count = existing.count + 1
            }
            failedAttempts[host] = (count, now.addingTimeInterval(300))
            failuresOnCurrentPin += 1
            // Guesses spread over many addresses must not add up on the same PIN.
            if failuresOnCurrentPin >= Self.maxFailuresPerPin && !pinIsFixed {
                rotatePinLocked()
            }
            return .failure(.invalidPin)
        }

        failedAttempts.removeValue(forKey: host)
        let cleanName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Mobile Device"
            : String(deviceName.prefix(48))

        let session = ConnectedSession(
            id: UUID().uuidString,
            token: AuthManager.generateToken(),
            deviceName: cleanName,
            createdAt: now,
            lastSeenAt: now,
            remoteAddress: remoteAddress,
            isConnected: true
        )
        failedAttempts = failedAttempts.filter { $0.value.resetAt > now }
        records.append(session)
        persistSessionsLocked()
        notifyPublishedLocked()
        if !pinIsFixed { rotatePinLocked() }
        return .success(session)
    }

    func validate(token: String?, remoteAddress: String? = nil) -> ConnectedSession? {
        guard let token = token, !token.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let idx = records.firstIndex(where: { $0.token == token }) else {
            return nil
        }
        records[idx].lastSeenAt = Date()
        if let addr = remoteAddress {
            records[idx].remoteAddress = addr
        }
        return records[idx]
    }

    func setConnected(token: String, connected: Bool, deviceName: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = records.firstIndex(where: { $0.token == token }) else { return }
        records[idx].isConnected = connected
        records[idx].lastSeenAt = Date()
        if let name = deviceName, !name.isEmpty {
            records[idx].deviceName = String(name.prefix(48))
        }
        notifyPublishedLocked()
    }

    /// Devices to notify, by their pairing token.
    var pushTokens: [(token: String, pushToken: String)] {
        lock.lock()
        defer { lock.unlock() }
        return records.compactMap { record in record.pushToken.map { (record.token, $0) } }
    }

    func setPushToken(_ pushToken: String?, for token: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = records.firstIndex(where: { $0.token == token }), records[idx].pushToken != pushToken else { return }
        if let pushToken {
            // A phone that was paired again would otherwise be told everything twice.
            for other in records.indices where records[other].pushToken == pushToken { records[other].pushToken = nil }
        }
        records[idx].pushToken = pushToken
        persistSessionsLocked()
    }

    func removePushToken(_ pushToken: String, for token: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = records.firstIndex(where: { $0.token == token && $0.pushToken == pushToken }) else { return }
        records[idx].pushToken = nil
        persistSessionsLocked()
    }

    func revoke(sessionId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = records.firstIndex(where: { $0.id == sessionId }) else { return nil }
        let removed = records.remove(at: idx)
        persistSessionsLocked()
        notifyPublishedLocked()
        return removed.token
    }

    func revokeAll() {
        lock.lock()
        records.removeAll()
        persistSessionsLocked()
        notifyPublishedLocked()
        lock.unlock()
    }

    private func loadSessions() {
        guard let saved = Self.read(storageURL) ?? Self.read(backupURL) else { return }
        records = saved.map { s in
            var copy = s
            copy.isConnected = false
            return copy
        }
        sessions = records
        // Also gives an install from before there was a backup its first one.
        persistSessionsLocked()
    }

    /// Reads each device on its own, so one bad entry doesn't unpair the others. Nil if the file can't be read at all.
    private static func read(_ url: URL) -> [ConnectedSession]? {
        struct Entry: Decodable {
            let session: ConnectedSession?
            init(from decoder: Decoder) { session = try? ConnectedSession(from: decoder) }
        }
        guard let data = try? Data(contentsOf: url), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return nil }
        let sessions = entries.compactMap(\.session)
        return sessions.isEmpty && !entries.isEmpty ? nil : sessions
    }

    /// Both files are written each time, so a device that was removed can't come back from the backup.
    private func persistSessionsLocked() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        for url in [storageURL, backupURL] {
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    private func notifyPublishedLocked() {
        let snapshot = records
        DispatchQueue.main.async {
            self.sessions = snapshot
        }
    }
}

enum PairError: Error {
    case invalidPin
    case rateLimited
}

import Foundation
import Combine
import Security

final class AuthManager: ObservableObject {
    @Published private(set) var pairingPin: String
    @Published private(set) var sessions: [ConnectedSession] = []

    private let lock = NSLock()
    private let storageURL: URL
    private var failedAttempts: [String: (count: Int, resetAt: Date)] = [:]

    init(customPin: String? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MacDeck", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("sessions.json")

        if let pin = customPin, pin.count >= 4 {
            self.pairingPin = pin
        } else {
            self.pairingPin = AuthManager.generatePin()
        }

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
        let next = AuthManager.generatePin()
        lock.unlock()
        DispatchQueue.main.async {
            self.pairingPin = next
        }
    }

    func pair(pin: String, deviceName: String, remoteAddress: String) -> Result<ConnectedSession, PairError> {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        if let record = failedAttempts[remoteAddress], record.resetAt > now, record.count >= 8 {
            return .failure(.rateLimited)
        }

        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == pairingPin else {
            var count = 1
            if let existing = failedAttempts[remoteAddress], existing.resetAt > now {
                count = existing.count + 1
            }
            failedAttempts[remoteAddress] = (count, now.addingTimeInterval(300))
            return .failure(.invalidPin)
        }

        failedAttempts.removeValue(forKey: remoteAddress)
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
        sessions.append(session)
        persistSessionsLocked()
        notifyPublishedLocked()
        return .success(session)
    }

    func validate(token: String?, remoteAddress: String? = nil) -> ConnectedSession? {
        guard let token = token, !token.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let idx = sessions.firstIndex(where: { $0.token == token }) else {
            return nil
        }
        sessions[idx].lastSeenAt = Date()
        if let addr = remoteAddress {
            sessions[idx].remoteAddress = addr
        }
        return sessions[idx]
    }

    func setConnected(token: String, connected: Bool, deviceName: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = sessions.firstIndex(where: { $0.token == token }) else { return }
        sessions[idx].isConnected = connected
        sessions[idx].lastSeenAt = Date()
        if let name = deviceName, !name.isEmpty {
            sessions[idx].deviceName = String(name.prefix(48))
        }
        notifyPublishedLocked()
    }

    func revoke(sessionId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = sessions.firstIndex(where: { $0.id == sessionId }) else { return nil }
        let removed = sessions.remove(at: idx)
        persistSessionsLocked()
        notifyPublishedLocked()
        return removed.token
    }

    func revokeAll() {
        lock.lock()
        sessions.removeAll()
        persistSessionsLocked()
        notifyPublishedLocked()
        lock.unlock()
    }

    private func loadSessions() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([ConnectedSession].self, from: data) else {
            return
        }
        sessions = decoded.map { s in
            var copy = s
            copy.isConnected = false
            return copy
        }
    }

    private func persistSessionsLocked() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    private func notifyPublishedLocked() {
        let snapshot = sessions
        DispatchQueue.main.async {
            self.sessions = snapshot
        }
    }
}

enum PairError: Error {
    case invalidPin
    case rateLimited
}

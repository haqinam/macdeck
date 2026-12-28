import Foundation

/// The quick replies and saved commands that every paired device shows.
final class SavedLists {
    struct Command: Codable, Equatable {
        let name: String
        let command: String
    }

    struct Content: Codable, Equatable {
        let replies: [String]
        let commands: [Command]
    }

    struct Answer: Encodable { let lists: Content? }

    private let file: URL
    private let lock = NSLock()

    init(directory: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        file = (directory ?? appSupport.appendingPathComponent("MacDeck", isDirectory: true)).appendingPathComponent("lists.json")
    }

    /// Nil until a device has saved some.
    func load() -> Content? {
        lock.lock()
        defer { lock.unlock() }
        return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Content.self, from: $0) }
    }

    func save(_ content: Content) throws {
        lock.lock()
        defer { lock.unlock() }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(content).write(to: file, options: .atomic)
        // Commands can hold keys and passwords.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

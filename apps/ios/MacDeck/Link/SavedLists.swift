import Foundation
import Observation

/// Quick replies and saved commands. The Mac keeps them for every paired device, and this device keeps a copy.
@MainActor @Observable
final class SavedLists {
    struct Command: Codable, Hashable, Identifiable {
        var name: String
        var command: String
        var id: String { command }
    }

    struct Content: Codable, Equatable {
        var replies: [String]
        var commands: [Command]

        static let starting = Content(
            replies: ["continue", "yes", "no", "run the tests and fix what fails"],
            commands: [
                Command(name: "Coding agents", command: #"ps -axo pid,etime,%cpu,comm | awk 'NR==1 || /[ \/](claude|codex|gemini|opencode)$/'"#),
                Command(name: "Busiest processes", command: "ps -Acro pid,%cpu,%mem,comm | head -12"),
                Command(name: "Free disk space", command: "df -h /"),
                Command(name: "Uptime and load", command: "uptime")
            ]
        )

        /// Everything in this one, then what only the other has.
        func adding(_ other: Content) -> Content {
            Content(
                replies: replies + other.replies.filter { !replies.contains($0) },
                commands: commands + other.commands.filter { new in !commands.contains { $0.id == new.id } }
            )
        }
    }

    private(set) var content: Content
    /// Changed here, and not on the Mac yet.
    @ObservationIgnored private(set) var isUnsent: Bool
    /// Whether these lists have ever matched the Mac's. Until then neither side may erase the other.
    @ObservationIgnored private var hasMet: Bool
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private let store: UserDefaults

    private struct Saved: Codable {
        let content: Content
        let isUnsent: Bool
        let hasMet: Bool
    }

    init(store: UserDefaults = .standard) {
        self.store = store
        let saved = store.data(forKey: "savedLists").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        content = saved?.content ?? .starting
        isUnsent = saved?.isUnsent ?? false
        hasMet = saved?.hasMet ?? false
    }

    func change(on remote: MacRemote?, _ edit: (inout Content) -> Void) {
        var next = content
        edit(&next)
        guard next != content else { return }
        content = next
        isUnsent = true
        keep()
        if let remote { Task { await sync(with: remote) } }
    }

    /// For when another Mac is paired: this device's lists join that Mac's.
    func meetNewMac() {
        hasMet = false
        keep()
    }

    /// Trades changes with the Mac. One with an older MacDeck can't keep lists, so they stay here until it's updated.
    func sync(with remote: MacRemote) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            if !isUnsent || !hasMet {
                let theirs = try await remote.savedLists()
                receive(theirs)
            }
            // Something may change again while it is being sent.
            while isUnsent {
                let sent = content
                try await remote.save(sent)
                hasMet = true
                if content == sent { isUnsent = false }
                keep()
            }
        } catch {
            // The next connection tries again.
        }
    }

    func receive(_ theirs: Content?) {
        if let theirs {
            if !isUnsent {
                content = theirs
            } else if !hasMet {
                content = theirs.adding(content)
            } else {
                // Changed here while asking. This change is newer, and goes out next.
                return
            }
        }
        hasMet = theirs != nil
        keep()
    }

    private func keep() {
        store.set(try? JSONEncoder().encode(Saved(content: content, isUnsent: isUnsent, hasMet: hasMet)), forKey: "savedLists")
    }

    /// iOS turns quotes and dashes into typographic ones, which a shell doesn't understand.
    nonisolated static func plain(_ command: String) -> String {
        var text = command
        for (curly, straight) in ["“": "\"", "”": "\"", "‘": "'", "’": "'", "—": "--", "–": "-", "…": "..."] {
            text = text.replacingOccurrences(of: curly, with: straight)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

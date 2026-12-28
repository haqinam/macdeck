import Foundation
import Testing
@testable import MacDeck

struct RemoteFileTests {
    @Test func neverReplacesAFile() {
        #expect(MacRemote.freeName(for: "a.png", among: []) == "a.png")
        #expect(MacRemote.freeName(for: "a.png", among: ["A.PNG"]) == "a 2.png")
        #expect(MacRemote.freeName(for: "a.png", among: ["a.png", "a 2.png"]) == "a 3.png")
        #expect(MacRemote.freeName(for: "notes", among: ["notes"]) == "notes 2")
        #expect(MacRemote.freeName(for: "e\u{301}.txt", among: ["\u{e9}.txt"]) == "e\u{301} 2.txt")
    }

    @Test func escapesPathsLikeTerminal() {
        #expect(MacRemote.typedPath("/Users/me/My Photo (1).png") == #"/Users/me/My\ Photo\ \(1\).png"#)
        #expect(MacRemote.typedPath("/tmp/it's $HOME;ls") == #"/tmp/it\'s\ \$HOME\;ls"#)
        #expect(MacRemote.typedPath("/tmp/é.txt") == "/tmp/é.txt")
    }

    /// Typing it would press Return halfway, and run what comes after.
    @Test func refusesPathsWithLineBreaks() {
        #expect(MacRemote.typedPath("/tmp/a\nrm") == nil)
        #expect(MacRemote.typedPath("/tmp/a\u{2028}b") == nil)
    }
}

struct CommandTextTests {
    @Test func undoesTypographicCharacters() {
        #expect(SavedLists.plain(" git log —oneline “x” ‘y’ ") == #"git log --oneline "x" 'y'"#)
    }

    @Test func dropsColorCodes() {
        let output = MacRemote.Output(exitCode: 1, stdout: "\u{1B}[1;32mok\u{1B}[0m\n", stderr: "bad\n")
        #expect(CommandText.readable(output) == "ok\n\nbad")
        #expect(CommandText.failure(output) == "Failed with code 1")
    }

    @Test func editingKeepsTheOrder() {
        typealias Command = SavedLists.Command
        var lists = SavedLists.Content(replies: [], commands: [Command(name: "A", command: "a"), Command(name: "B", command: "b"), Command(name: "C", command: "c")])
        lists.save(Command(name: "B2", command: "b2"), replacing: Command(name: "B", command: "b"))
        #expect(lists.commands.map(\.name) == ["A", "B2", "C"])
        lists.save(Command(name: "A again", command: "a"), replacing: lists.commands[2])
        #expect(lists.commands.map(\.command) == ["a", "b2"])
    }
}

@MainActor struct SavedListsTests {
    private func lists() throws -> (SavedLists, UserDefaults) {
        let name = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: name))
        store.removePersistentDomain(forName: name)
        return (SavedLists(store: store), store)
    }

    private let theirs = SavedLists.Content(replies: ["ship it"], commands: [])

    @Test func takesTheMacsLists() throws {
        let (lists, _) = try lists()
        lists.receive(theirs)
        #expect(lists.content == theirs)
        #expect(!lists.isUnsent)
    }

    @Test func joinsListsMadeBeforeTheyMet() throws {
        let (lists, _) = try lists()
        lists.change(on: nil) { $0.replies = ["mine", "ship it"] }
        lists.receive(theirs)
        #expect(lists.content.replies == ["ship it", "mine"])
        #expect(lists.isUnsent)
    }

    @Test func aChangeMadeHereSurvivesARestart() throws {
        let (lists, store) = try lists()
        lists.receive(theirs)
        lists.change(on: nil) { $0.replies = [] }
        let again = SavedLists(store: store)
        #expect(again.content.replies.isEmpty)
        #expect(again.isUnsent)
        // Already met, so what was deleted here stays deleted.
        again.receive(theirs)
        #expect(again.content.replies.isEmpty)
    }

    @Test func keepsListsAMacCannotStore() throws {
        let (lists, _) = try lists()
        lists.change(on: nil) { $0.replies = ["mine"] }
        lists.receive(nil)
        #expect(lists.content.replies == ["mine"])
        #expect(lists.isUnsent)
    }
}

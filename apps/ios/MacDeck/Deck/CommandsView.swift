import SwiftUI

/// Terminal commands on the Mac, saved or typed here, with their output.
struct CommandsView: View {
    typealias Command = SavedLists.Command

    @Environment(MacSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var runs: [Run] = []
    @State private var editing: Editing?

    /// Each run is its own screen, so running the same command again starts fresh.
    struct Run: Hashable {
        let id = UUID()
        let command: Command
    }

    struct Editing: Identifiable {
        let id = UUID()
        /// Nil for a new one.
        let original: Command?
    }

    var body: some View {
        NavigationStack(path: $runs) {
            List {
                Section {
                    HStack {
                        TextField("Type a command", text: $draft)
                            .commandField()
                            .submitLabel(.go)
                            .onSubmit(runDraft)
                        Button("Run", systemImage: "play.circle.fill", action: runDraft)
                            .labelStyle(.iconOnly)
                            .disabled(SavedLists.plain(draft).isEmpty)
                    }
                } footer: {
                    Text("Runs in your home folder, without opening Terminal. Your Mac stops it after 20 seconds.")
                }
                Section("Saved") {
                    ForEach(session.lists.content.commands) { command in
                        Button { run(command) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(command.name)
                                Text(command.command)
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                session.changeLists { $0.commands.removeAll { $0.id == command.id } }
                            }
                            Button("Edit", systemImage: "pencil") { editing = Editing(original: command) }.tint(.gray)
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editing = Editing(original: command) }
                        }
                    }
                    .onMove { from, to in session.changeLists { $0.commands.move(fromOffsets: from, toOffset: to) } }
                }
            }
            .navigationTitle("Commands")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Command", systemImage: "plus") { editing = Editing(original: nil) }
                }
            }
            .navigationDestination(for: Run.self) { OutputView(command: $0.command) }
        }
        .sheet(item: $editing) { CommandEditor(original: $0.original) }
        .onAppear { session.refreshLists() }
    }

    private func runDraft() {
        let command = SavedLists.plain(draft)
        guard !command.isEmpty else { return }
        run(Command(name: command, command: command))
    }

    private func run(_ command: Command) { runs.append(Run(command: command)) }
}

private extension View {
    /// Shells take every character literally, so nothing may be corrected.
    func commandField() -> some View {
        font(.body.monospaced())
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .keyboardType(.asciiCapable)
    }
}

private struct CommandEditor: View {
    @Environment(MacSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var command: String
    let original: SavedLists.Command?

    init(original: SavedLists.Command?) {
        self.original = original
        _name = State(initialValue: original?.name ?? "")
        _command = State(initialValue: original?.command ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Command", text: $command, axis: .vertical)
                    .commandField()
                    .lineLimit(2...8)
            }
            .navigationTitle(original == nil ? "New Command" : "Edit Command")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: save)
                        .disabled(SavedLists.plain(command).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let plain = SavedLists.plain(command)
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = SavedLists.Command(name: title.isEmpty ? plain : title, command: plain)
        session.changeLists { $0.save(saved, replacing: original) }
        dismiss()
    }
}

extension SavedLists.Content {
    /// Keeps an edited command in its place, and never lists the same command twice.
    mutating func save(_ command: SavedLists.Command, replacing original: SavedLists.Command?) {
        let place = commands.firstIndex { $0.id == original?.id } ?? commands.firstIndex { $0.id == command.id }
        if let place { commands[place] = command } else { commands.append(command) }
        var seen = false
        commands.removeAll { other in
            guard other.id == command.id else { return false }
            defer { seen = true }
            return seen
        }
    }
}

/// Runs a command once and shows what it printed.
private struct OutputView: View {
    @Environment(MacSession.self) private var session
    @State private var output: MacRemote.Output?
    @State private var problem: String?
    @State private var isRunning = false
    @State private var hasRun = false
    let command: SavedLists.Command

    private var text: String { output.map { CommandText.readable($0) } ?? "" }
    private var isSaved: Bool { session.lists.content.commands.contains { $0.id == command.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(command.command)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                if isRunning {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Running on \(session.mac?.name ?? "your Mac")")
                    }
                } else if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                } else if let output {
                    if let failure = CommandText.failure(output) { Label(failure, systemImage: "exclamationmark.triangle") }
                    Text(text.isEmpty ? "It printed nothing." : text)
                        .font(.footnote.monospaced())
                        .foregroundStyle(text.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(command.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !isSaved {
                    Button("Save Command", systemImage: "bookmark") { session.changeLists { $0.save(command, replacing: nil) } }
                }
                Button("Copy Output", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                    .disabled(text.isEmpty)
                Button("Run Again", systemImage: "arrow.clockwise") { Task { await run() } }
                    .disabled(isRunning)
            }
        }
        .task {
            // This also starts when coming back to the screen, and a command must not run twice by itself.
            guard !hasRun else { return }
            hasRun = true
            await run()
        }
    }

    private func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        output = nil
        problem = nil
        do {
            guard let remote = session.remote else { throw MacRemote.Failure.unreachable }
            output = try await remote.run(command.command)
        } catch is CancellationError {
        } catch MacRemote.Failure.unreachable {
            // The answer is lost, but the command may not be.
            problem = "Your Mac didn't answer. The command may still have run."
        } catch {
            problem = error.localizedDescription
        }
    }
}

enum CommandText {
    /// More than anyone reads on a phone, and little enough to scroll smoothly.
    static let limit = 40_000

    static func readable(_ output: MacRemote.Output) -> String {
        let parts = [output.stdout, output.exitCode == 124 ? "" : output.stderr].map(clean).filter { !$0.isEmpty }
        let text = parts.joined(separator: "\n\n")
        return text.count > limit ? "…" + text.suffix(limit) : text
    }

    /// Nil if it went well.
    static func failure(_ output: MacRemote.Output) -> String? {
        switch output.exitCode {
        case 0: nil
        // The Mac ends a slow command with signal 15, or gives up on one that ignores that.
        case 15, 124, 143: "Stopped before it finished. Commands can take up to 20 seconds."
        default: "Failed with code \(output.exitCode)"
        }
    }

    /// Takes out the codes that color text in a terminal.
    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{1B}(\\[[0-?]*[ -/]*[@-~]|\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\))", with: "", options: .regularExpression)
            .trimmingCharacters(in: .newlines)
    }
}

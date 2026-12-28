import SwiftUI

/// One tap types a reply on the Mac and sends it. Made for agents that wait for a word before they go on.
struct QuickReplies: View {
    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(Preferences.self) private var preferences
    @State private var taps = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(session.lists.content.replies, id: \.self) { reply in
                        Button {
                            taps += 1
                            session.reply(reply)
                        } label: {
                            Text(reply)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .frame(maxWidth: 220)
                                .fixedSize()
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(.white.opacity(0.1), in: .capsule)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityHint("Types this on your Mac and presses Return")
                    }
                    Button("Edit Quick Replies", systemImage: "pencil") { controls.tool = .replies }
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.1), in: .circle)
                        .contentShape(.circle)
                        .buttonStyle(PressStyle())
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            // Back to the start after a change, where a new reply is.
            .id(session.lists.content.replies)
            Text("Types into \(session.state?.activeApp ?? "the front app") and presses Return")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .disabled(session.phase != .live || session.state?.paused == true)
        .sensoryFeedback(.impact(weight: .light), trigger: taps) { _, _ in preferences.haptics }
    }
}

/// Where the replies are changed.
struct RepliesView: View {
    @Environment(MacSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isWriting: Bool
    @State private var draft = ""

    private var trimmed: String {
        // Return would send the first line on its own.
        draft.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("New reply", text: $draft)
                            .focused($isWriting)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("Add", systemImage: "plus.circle.fill", action: add)
                            .labelStyle(.iconOnly)
                            .disabled(trimmed.isEmpty)
                    }
                } footer: {
                    Text("Tapping a reply types it into the app in front on your Mac and presses Return.")
                }
                Section {
                    ForEach(session.lists.content.replies, id: \.self) { Text($0) }
                        .onDelete { offsets in session.changeLists { $0.replies.remove(atOffsets: offsets) } }
                        .onMove { from, to in session.changeLists { $0.replies.move(fromOffsets: from, toOffset: to) } }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Quick Replies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        add()
                        dismiss()
                    }
                }
            }
        }
        .writingSheet()
        .onAppear { session.refreshLists() }
    }

    private func add() {
        let reply = trimmed
        guard !reply.isEmpty else { return }
        session.changeLists { lists in
            if !lists.replies.contains(reply) { lists.replies.insert(reply, at: 0) }
        }
        draft = ""
        isWriting = true
    }
}

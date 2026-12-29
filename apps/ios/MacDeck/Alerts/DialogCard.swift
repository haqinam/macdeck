import SwiftUI

/// The question on the Mac's screen, with macOS's own buttons in a size made for fingers.
struct DialogCard: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var readyID: String?
    /// Put aside to deal with on the Mac's screen, or already answered.
    @State private var hidden: Set<String> = []

    private var dialog: MacDialog? {
        guard session.phase == .live, session.state?.paused != true else { return nil }
        return session.dialogs.first { !hidden.contains($0.id) }
    }

    var body: some View {
        ZStack {
            if let dialog {
                card(dialog)
                    .id(dialog.id)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.35), value: dialog)
        .sensoryFeedback(.warning, trigger: dialog?.id) { _, new in preferences.haptics && new != nil }
        // It appears where someone may be about to tap. That tap must not become a yes.
        .task(id: dialog?.id) {
            guard let id = dialog?.id else { return }
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { readyID = id }
        }
    }

    private func card(_ dialog: MacDialog) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Text(dialog.title).font(.headline)
                let detail = dialog.canAnswer ? dialog.detail : "Answer this one on your Mac's screen."
                if !detail.isEmpty {
                    Text(detail).font(.subheadline).foregroundStyle(Color.white.opacity(0.75)).lineLimit(4)
                }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons(dialog) }
                VStack(spacing: 8) { buttons(dialog) }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .padding(22)
        .frame(maxWidth: 360)
        .smokedGlass(in: .rect(cornerRadius: 30))
        .padding()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private func buttons(_ dialog: MacDialog) -> some View {
        if dialog.canAnswer {
            ForEach(dialog.buttons) { button in
                Button(button.title) {
                    hidden.insert(dialog.id)
                    session.answer(dialog, with: button)
                    // It comes back if macOS didn't take the answer.
                    Task {
                        try? await Task.sleep(for: .seconds(4))
                        hidden.remove(dialog.id)
                    }
                }
                .fixedSize()
                .disabled(readyID != dialog.id)
            }
        } else {
            Button("Show Me") { hidden.insert(dialog.id) }
        }
    }
}

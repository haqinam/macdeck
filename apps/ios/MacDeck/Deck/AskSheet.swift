import SwiftUI

/// Where a task, a note or an answer is written. The keyboard's microphone works here too.
struct AskSheet: View {
    enum Purpose: Identifiable, Equatable {
        case request, guidance
        case answer(AssistantStatus.Ask)

        var id: String {
            switch self {
            case .request: "request"
            case .guidance: "guidance"
            case .answer(let ask): ask.id
            }
        }
    }

    static let guide = URL(string: "https://github.com/haqinam/macdeck/blob/main/docs/ASK_YOUR_MAC.md")!

    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isWriting: Bool
    @State private var text = ""
    @State private var placeID: String?
    let purpose: Purpose

    private var places: [AssistantStatus.Place] { session.assistant?.places ?? [] }
    private var place: AssistantStatus.Place? { places.first { $0.id == placeID } ?? places.first }
    private var isReady: Bool { purpose != .request || place != nil }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Group {
                if isReady { form } else { setUp }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if isReady {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send", systemImage: "arrow.up", action: send)
                            .disabled(trimmed.isEmpty || session.phase != .live)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var title: String {
        switch purpose {
        case .request: "Ask Your Mac"
        case .guidance: "Add a Note"
        case .answer: "Answer"
        }
    }

    private var form: some View {
        Form {
            if case .answer(let ask) = purpose { Section { Text(ask.question) } }
            Section {
                TextField(prompt, text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($isWriting)
            } footer: {
                if purpose == .request, let place {
                    Text(place.isThisMac
                        ? "It asks before it acts. Touch the trackpad to take over at any time."
                        : "It works on \(place.name), a separate desktop, and asks before it acts.")
                }
            }
            if purpose == .request, places.count > 1 {
                Picker("Works on", selection: Binding(get: { place?.id }, set: { placeID = $0 })) {
                    ForEach(places) { Text($0.name).tag(Optional($0.id)) }
                }
            }
        }
        .onAppear { isWriting = true }
    }

    private var prompt: String {
        switch purpose {
        case .request: "Put the screenshots on my desktop into a folder"
        case .guidance: "What should it know or do differently?"
        case .answer: "Your answer"
        }
    }

    private var setUp: some View {
        ContentUnavailableView {
            Label("Let Your Mac Do It", systemImage: "sparkles")
        } description: {
            Text("Describe a task and watch it happen. This uses NVIDIA's open-source NOCA, which you set up once on your Mac with an AI model of your choice.")
        } actions: {
            Link("How to Set It Up", destination: Self.guide).buttonStyle(.glassProminent)
        }
    }

    private func send() {
        switch purpose {
        case .request:
            session.startTask(trimmed, on: place)
            controls.showsAssistant = true
        case .guidance: session.guideTask(trimmed)
        case .answer(let ask): session.answer(ask, with: trimmed)
        }
        dismiss()
    }
}

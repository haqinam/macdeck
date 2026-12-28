import SwiftUI

/// What could cut the Mac off while nobody is there. The Mac checks and words it.
struct Reachability: Decodable, Equatable {
    struct Item: Decodable, Equatable, Identifiable {
        let id: String
        let level: String
        let title: String
        let detail: String

        /// A level from a newer Mac counts as a note.
        var symbol: String {
            switch level {
            case "good": "checkmark.circle.fill"
            case "warning": "exclamationmark.triangle.fill"
            default: "info.circle.fill"
            }
        }

        var tint: Color {
            switch level {
            case "good": .green
            case "warning": .orange
            default: .secondary
            }
        }

        var spokenLevel: String { level == "good" ? "Good" : level == "warning" ? "Needs attention" : "Good to know" }
    }

    let items: [Item]
}

struct StayingConnectedView: View {
    @Environment(MacSession.self) private var session
    @State private var report: Result<Reachability, MacFinder.ReachabilityError>?

    var body: some View {
        Form {
            switch report {
            case nil:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Checking your Mac")
                }
            case .success(let reachability):
                Section {
                    ForEach(reachability.items) { row($0) }
                } footer: {
                    Text("If your Mac does restart, MacDeck reconnects by itself once someone has logged in on it. You won't need to pair again.")
                }
            case .failure(let error):
                Section {
                    Text(error.localizedDescription)
                    if error == .unreachable { Button("Try Again") { Task { await check() } } }
                }
            }
        }
        .navigationTitle("Staying Connected")
        .navigationBarTitleDisplayMode(.inline)
        .task { await check() }
        .refreshable { await check() }
    }

    private func row(_ item: Reachability.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: item.symbol)
                .foregroundStyle(item.tint)
                .accessibilityLabel(item.spokenLevel)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func check() async {
        let new = await session.reachability()
        if !Task.isCancelled { report = new }
    }
}

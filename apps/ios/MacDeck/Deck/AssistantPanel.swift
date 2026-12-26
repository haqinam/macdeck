import SwiftUI

/// The task NOCA is doing: its plan, what it needs from the person, and a way to stop it.
struct AssistantPanel: View {
    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(Preferences.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let task = session.assistant?.task {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(task)
                        if !task.problem.isEmpty {
                            Label(task.problem, systemImage: "exclamationmark.triangle.fill").font(.subheadline)
                        }
                        if let ask = task.ask { AskCard(ask: ask) }
                        if task.isOver { outcome(task) }
                        if !task.steps.isEmpty { plan(task) }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                footer(task)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
            } else {
                Color.clear
            }
        }
        .animation(.stage(reduceMotion: reduceMotion), value: session.assistant?.task)
        .sensoryFeedback(.warning, trigger: session.assistant?.task?.ask?.id) { _, new in preferences.haptics && new != nil }
        .sensoryFeedback(.success, trigger: session.assistant?.task?.state) { _, new in preferences.haptics && new == .done }
    }

    private func header(_ task: AssistantStatus.Task) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(task.request).font(.title3.weight(.semibold)).lineLimit(4)
            HStack(spacing: 8) {
                if task.isWorking || task.state == .pausing { ProgressView().controlSize(.small) }
                Text(summary(task)).contentTransition(.opacity)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func summary(_ task: AssistantStatus.Task) -> String {
        switch task.state {
        case .starting, .working: task.doing.isEmpty ? "Working" : task.doing
        case .asking: task.ask?.isPermission == true ? "Needs your permission" : "Has a question"
        case .pausing: "Finishing one action, then it's yours"
        case .paused: "Paused. You're in control."
        case .done: "Done"
        case .failed: "Couldn't finish"
        case .stopped: "Stopped. What it already did stays done."
        }
    }

    @ViewBuilder private func outcome(_ task: AssistantStatus.Task) -> some View {
        if !task.answer.isEmpty { Text(task.answer).textSelection(.enabled) }
        if !task.unmet.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Not done or not confirmed").font(.subheadline.weight(.semibold))
                ForEach(task.unmet, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }

    private func plan(_ task: AssistantStatus.Task) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(task.steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: symbol(step.state))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.pulse, isActive: step.state == .working && task.isWorking && !reduceMotion)
                        .frame(width: 20)
                        .accessibilityLabel(name(step.state))
                    Text(step.title).lineLimit(3)
                }
                .font(.subheadline)
                .foregroundStyle(step.state == .waiting ? .secondary : .primary)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func symbol(_ state: AssistantStatus.Step.State) -> String {
        switch state {
        case .waiting: "circle"
        case .working: "circle.dotted.circle"
        case .done: "checkmark.circle.fill"
        case .failed: "xmark.circle"
        }
    }

    private func name(_ state: AssistantStatus.Step.State) -> String {
        switch state {
        case .waiting: "Not started"
        case .working: "Working on"
        case .done: "Done"
        case .failed: "Failed"
        }
    }

    private func footer(_ task: AssistantStatus.Task) -> some View {
        HStack(spacing: 10) {
            if task.isOver {
                Button("Close") {
                    controls.showsAssistant = false
                    session.clearTask()
                }
                Button("Ask Again") { controls.composing = .request }
            } else {
                Button("Stop", role: .destructive) { session.stopTask() }
                if task.isLost {
                    Button("Forget It") {
                        controls.showsAssistant = false
                        session.clearTask()
                    }
                } else if task.state == .paused {
                    Button("Continue") { session.resumeTask() }
                } else if task.isWorking {
                    Button("Pause") { session.pauseTask() }
                    Button("Add a Note") { controls.composing = .guidance }
                }
            }
        }
        .buttonStyle(PanelButtonStyle())
    }
}

/// Something NOCA can't go on without. It shows all of what a yes would allow.
private struct AskCard: View {
    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    let ask: AssistantStatus.Ask

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if ask.isPermission {
                ForEach(Array(ask.actions.enumerated()), id: \.offset) { _, action in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(action.title).font(.headline)
                        if !action.detail.isEmpty {
                            Text(action.detail)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                HStack(spacing: 10) {
                    Button("Don't Allow") { session.decide(ask, allows: false) }.buttonStyle(PanelButtonStyle())
                    Button("Allow") { session.decide(ask, allows: true) }.buttonStyle(PanelButtonStyle(isMain: true))
                }
                if let kind = ask.lastingPermission {
                    VStack(alignment: .leading, spacing: 4) {
                        Button("Allow \(kind) for this task") { session.decide(ask, allows: true, forWholeTask: true) }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                            .buttonStyle(PressStyle())
                        Text("It could then send, buy or delete things without asking.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(ask.question).textSelection(.enabled)
                Button("Answer") { controls.composing = .answer(ask) }.buttonStyle(PanelButtonStyle(isMain: true))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 20))
    }
}

private struct PanelButtonStyle: ButtonStyle {
    var isMain = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isMain ? .black : .white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(isMain ? .white : .white.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
            .hoverEffect(.highlight)
    }
}

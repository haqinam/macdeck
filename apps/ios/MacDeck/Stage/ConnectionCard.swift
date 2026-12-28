import SwiftUI

/// Covers the picture while the Mac can't be reached, and says what to do about it.
struct ConnectionCard: View {
    @Environment(MacSession.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var isTakingLong = false

    private var isWaiting: Bool { session.phase != .live }

    var body: some View {
        ZStack {
            if isWaiting {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .transition(.opacity)
                card.transition(.scale(scale: 0.94).combined(with: .opacity))
            } else if let state = session.state, !state.permissions.screenRecording || !state.permissions.accessibility {
                permissionCard(state.permissions)
            } else if session.state?.paused == true {
                message("Paused on your Mac", detail: "Click MacDeck in your Mac's menu bar to resume.", symbol: "pause.circle")
            }
        }
        .animation(.smooth(duration: 0.35), value: isWaiting)
        .animation(.smooth(duration: 0.35), value: isTakingLong)
        // The card has to fit in half a phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .task(id: isWaiting) {
            isTakingLong = false
            guard isWaiting else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { isTakingLong = true }
        }
    }

    @ViewBuilder private var card: some View {
        let name = session.mac?.name ?? "your Mac"
        if isTakingLong {
            VStack(spacing: 14) {
                Text(session.hasLeft ? "Your Mac is restarting or off" : "Can't reach \(name)")
                    .font(.headline)
                    // A long name gives way before the words around it.
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.middle)
                Text(session.hasLeft
                    ? "After a restart, someone has to log in on the Mac. Then MacDeck reconnects by itself."
                    : "It may be asleep, waiting for its password after a restart, or Tailscale may be off. MacDeck keeps trying.")
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.8))
                    .multilineTextAlignment(.center)
                // Plain buttons, because the card is already glass.
                HStack(spacing: 10) {
                    Button("Open Tailscale") { openTailscale() }
                    Button("Try Now") { session.retryNow() }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
            .padding(22)
            .frame(maxWidth: 330)
            .glassEffect(.regular, in: .rect(cornerRadius: 30))
            .padding()
        } else {
            HStack(spacing: 12) {
                ProgressView()
                Text(session.state == nil ? "Connecting to \(name)" : "Reconnecting")
                    .font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .glassEffect(.regular, in: .capsule)
        }
    }

    private func openTailscale() {
        guard let app = URL(string: "tailscale://") else { return }
        openURL(app) { opened in
            if !opened, let store = URL(string: "https://apps.apple.com/app/tailscale/id1470499037") { openURL(store) }
        }
    }

    private func permissionCard(_ permissions: MacState.Permissions) -> some View {
        let missing = [
            permissions.screenRecording ? nil : "Screen Recording",
            permissions.accessibility ? nil : "Accessibility"
        ].compactMap { $0 }.formatted(.list(type: .and))
        return message(
            "Your Mac needs one more step",
            detail: "On your Mac, open System Settings, then Privacy & Security, and turn on \(missing) for MacDeck.",
            symbol: "lock.shield"
        )
    }

    private func message(_ title: LocalizedStringKey, detail: String, symbol: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(title).font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(22)
        .frame(maxWidth: 330)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .padding()
        .allowsHitTesting(false)
    }
}

/// A short line from the Mac, such as "Copied from your Mac".
struct NoticeView: View {
    @Environment(MacSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice = session.notice {
                Text(notice)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .glassEffect(.regular, in: .capsule)
                    .frame(maxWidth: 420)
                    .transition(arrival)
            }
        }
        .animation(.spring(duration: 0.4), value: session.notice)
        .onChange(of: session.notice) { _, notice in
            if let notice { AccessibilityNotification.Announcement(notice).post() }
        }
        .allowsHitTesting(false)
    }

    private var arrival: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }
}

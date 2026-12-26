import SwiftUI

/// The strip along the fold: modifiers on the left, keyboard and controls on the right.
struct Crease: View {
    static let height: CGFloat = 48

    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isCompact = false

    var body: some View {
        HStack(spacing: isCompact ? 2 : 4) {
            Button("esc") { session.tapKey("Escape") }
                .accessibilityLabel("Escape")
                .accessibilityShowsLargeContentViewer { Text("Escape") }
            ForEach([Modifier.ctrl, .opt, .cmd, .shift]) { ModifierKey(modifier: $0) }

            Spacer(minLength: 0)

            assistantButton
            keyboardButton
            controlsButton
        }
        .buttonStyle(CreaseKeyStyle())
        .padding(.horizontal, 6)
        .frame(height: Self.height)
    }

    private var assistantButton: some View {
        let task = session.assistant?.task
        return Button("Ask Your Mac", systemImage: "sparkles") { controls.toggleAssistant(hasTask: task != nil) }
            .labelStyle(.iconOnly)
            .symbolEffect(.pulse, isActive: task?.isWorking == true && !reduceMotion)
            .overlay(alignment: .topTrailing) {
                if task?.ask != nil { Circle().fill(.white).frame(width: 7, height: 7).offset(x: -6, y: 11) }
            }
            .accessibilityValue(task == nil ? "" : task?.ask != nil ? "Waiting for you" : task?.isOver == true ? "Finished" : "Working")
            .accessibilityShowsLargeContentViewer { Label("Ask Your Mac", systemImage: "sparkles") }
    }

    private var keyboardButton: some View {
        Button("Keyboard", systemImage: controls.typing ? "keyboard.chevron.compact.down" : "keyboard") {
            controls.typing.toggle()
        }
        .labelStyle(.iconOnly)
        .accessibilityValue(controls.typing ? "Showing" : "Hidden")
        .accessibilityShowsLargeContentViewer { Label("Keyboard", systemImage: "keyboard") }
    }

    private var controlsButton: some View {
        Button("Controls", systemImage: "square.grid.2x2") { controls.showsDeck.toggle() }
            .labelStyle(.iconOnly)
            .symbolVariant(controls.showsDeck ? .fill : .none)
            .accessibilityValue(controls.showsDeck ? "Showing" : "Hidden")
            .accessibilityShowsLargeContentViewer { Label("Controls", systemImage: "square.grid.2x2") }
    }
}

/// Tap once for the next key, twice to keep it on.
struct ModifierKey: View {
    @Environment(MacSession.self) private var session
    let modifier: Modifier

    var body: some View {
        let isLocked = session.locked.contains(modifier)
        let isOn = session.activeModifiers.contains(modifier)
        Button { session.toggle(modifier) } label: {
            Image(systemName: modifier.symbol)
                .overlay(alignment: .bottom) {
                    Circle().frame(width: 4, height: 4).offset(y: 8).opacity(isLocked ? 1 : 0)
                }
        }
        .buttonStyle(CreaseKeyStyle(isLit: isOn))
        .accessibilityLabel(modifier.title)
        .accessibilityValue(isLocked ? "Locked" : isOn ? "On for the next key" : "Off")
        .accessibilityShowsLargeContentViewer { Label(modifier.title, systemImage: modifier.symbol) }
    }
}

/// Keys light up white, like a backlit key. Color stays on the Mac's side of the fold.
struct CreaseKeyStyle: ButtonStyle {
    var isLit = false

    func makeBody(configuration: Configuration) -> some View {
        let lit = isLit || configuration.isPressed
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(lit ? .black : .white)
            .frame(minWidth: 36, maxWidth: 52, minHeight: 40)
            .background(lit ? .white : .clear, in: .capsule)
            .shadow(color: .white.opacity(isLit ? 0.5 : 0), radius: 10)
            .contentShape(.hoverEffect, .capsule)
            .hoverEffect(.highlight)
            // The whole height of the strip is the target.
            .frame(height: Crease.height)
            .contentShape(.rect)
            .animation(.snappy(duration: 0.18), value: lit)
    }
}

/// A line of light in the fold that shows how the connection feels: white when instant, warmer as it slows.
/// It takes the size it's given, so it can lie flat under the picture or stand in a book's spine.
struct LightLine: View {
    @Environment(MacSession.self) private var session

    var body: some View {
        Capsule()
            .fill(color)
            .shadow(color: color.opacity(0.9), radius: 6)
            .shadow(color: color.opacity(0.5), radius: 16)
            .opacity(session.phase == .live ? 1 : 0.35)
            .animation(.easeInOut(duration: 0.8), value: color)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Connection")
            .accessibilityValue(ConnectionQuality(session).summary)
    }

    private var color: Color { ConnectionQuality(session).color }
}

@MainActor
struct ConnectionQuality {
    let latency: Double?
    let route: MacSession.Route?
    let isLive: Bool

    init(_ session: MacSession) {
        latency = session.latency
        route = session.route
        isLive = session.phase == .live
    }

    var color: Color {
        guard isLive, let latency else { return .white }
        return latency < 60 ? .white : latency < 130 ? Color(red: 1, green: 0.78, blue: 0.36) : Color(red: 1, green: 0.42, blue: 0.32)
    }

    var summary: String {
        guard isLive, let latency else { return "Not connected" }
        let time = "\(Int(latency.rounded())) ms"
        guard let route else { return time }
        return route.isDirect ? "\(time), direct" : "\(time), relayed"
    }

    /// Only said when there's something the person can act on.
    var advice: String? {
        guard isLive, let route, !route.isDirect else { return nil }
        return "Tailscale is relaying this connection, which adds delay. It usually goes direct after a moment, or on another network."
    }
}

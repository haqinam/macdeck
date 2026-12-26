import SwiftUI

/// The surface below the fold: a glass trackpad, with a keyboard or controls when they're wanted.
struct DeckView: View {
    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: StagePlan
    let keyboard: StagePlan.Keyboard
    /// How brightly the key legends glow, from the hinge.
    let legendLight: Double
    let insets: EdgeInsets

    private var top: CGFloat { plan.style == .book ? insets.top + 12 : 6 }
    private var bottom: CGFloat { keyboard == .system ? 4 : max(insets.bottom, 10) }

    /// The height left under the strip.
    private var space: CGFloat { plan.deck.height - top - bottom - Crease.height - StagePlan.gap }
    private var keysHeight: CGFloat { keyboard == .mac ? StagePlan.keyboardHeight(in: space) : 0 }
    private var padHeight: CGFloat { keyboard == .mac ? space - keysHeight - StagePlan.gap : space }

    /// Wide enough to keep the trackpad beside the controls.
    private var isWide: Bool { plan.deck.width >= 640 }

    private var panelWidth: CGFloat { isWide ? min(plan.deck.width * 0.48, 400) : CGFloat.infinity }

    var body: some View {
        VStack(spacing: StagePlan.gap) {
            Crease(isCompact: plan.deck.width < 500)
                .smokedGlass(in: .capsule)
            if keyboard == .mac {
                MacKeyboard(legendLight: legendLight)
                    .frame(height: keysHeight)
                    .transition(unfold)
            }
            if padHeight >= StagePlan.shortestPad { surface }
        }
        .padding(.top, top)
        .padding(.bottom, bottom)
        .padding(.leading, plan.style == .book ? 4 : max(insets.leading, 10))
        .padding(.trailing, max(insets.trailing, 10))
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(.stage(reduceMotion: reduceMotion), value: controls.showsPanel)
        .animation(.stage(reduceMotion: reduceMotion), value: keyboard)
    }

    private var surface: some View {
        HStack(spacing: StagePlan.gap) {
            if isWide || !controls.showsPanel { pad }
            if controls.showsPanel { panel }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pad: some View {
        TouchPad(session: session, target: controls.screen)
            .background {
                // Clear glass lets the Mac's light through, so the pad looks lit by the screen above it.
                Color.clear.glassEffect(.clear, in: .rect(cornerRadius: 28))
            }
            .clipShape(.rect(cornerRadius: 28))
            .transition(.opacity)
    }

    private var panel: some View {
        PanelContent()
            .frame(maxWidth: panelWidth)
            .smokedGlass(in: .rect(cornerRadius: 28))
            .clipShape(.rect(cornerRadius: 28))
            .transition(unfold)
    }

    /// Things open out of the strip, by the buttons that ask for them.
    private var unfold: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity)
    }
}

/// The Mac's controls, or the task it's working on.
private struct PanelContent: View {
    @Environment(StageControls.self) private var controls

    var body: some View {
        if controls.showsAssistant { AssistantPanel() } else { ControlPanel() }
    }
}

/// Controls over a full-screen picture. They shrink to a sliver of glass when left alone.
struct FloatingControls: View {
    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var usesVoiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var usesSwitchControl

    @Namespace private var glass
    @State private var isOpen = true
    @State private var lastUse = Date.now

    /// They also wait while there's no picture to get out of the way of.
    private var staysOpen: Bool {
        controls.showsPanel || !session.activeModifiers.isEmpty || session.phase != .live || usesVoiceOver || usesSwitchControl
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if controls.showsPanel { panel }
            GlassEffectContainer {
                if isOpen { strip } else { sliver }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.2), value: isOpen)
        .animation(.stage(reduceMotion: reduceMotion), value: controls.showsPanel)
        .onChange(of: session.activeModifiers) { lastUse = .now }
        .onChange(of: controls.showsPanel) { wake() }
        .task(id: Trigger(use: lastUse, staysOpen: staysOpen, isOpen: isOpen)) {
            if staysOpen { isOpen = true }
            guard isOpen, !staysOpen else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { isOpen = false }
        }
    }

    private var strip: some View {
        Crease()
            .frame(maxWidth: 440)
            .smokedGlass(.regular.interactive(), in: .capsule)
            .glassEffectID("crease", in: glass)
    }

    /// Small to look at, but a full-sized target.
    private var sliver: some View {
        Button { wake() } label: {
            LightLine()
                .accessibilityHidden(true)
                .frame(width: 64, height: 2)
                .frame(width: 96, height: 22)
                .smokedGlass(.clear.interactive(), in: .capsule)
                .glassEffectID("crease", in: glass)
                .frame(width: 140, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show controls")
    }

    private var panel: some View {
        PanelContent()
            .frame(maxWidth: 400, maxHeight: 520)
            .smokedGlass(in: .rect(cornerRadius: 34))
            .clipShape(.rect(cornerRadius: 34))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.bottom, 62)
            .transition(arrival)
    }

    private var arrival: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity)
    }

    private struct Trigger: Equatable {
        let use: Date
        let staysOpen: Bool
        let isOpen: Bool
    }

    private func wake() {
        lastUse = .now
        isOpen = true
    }
}

import SwiftUI

/// The surface below the fold: a glass trackpad, with a keyboard or controls when they're wanted.
struct DeckView: View {
    @Environment(MacSession.self) private var session
    let plan: StagePlan
    let keyboard: StagePlan.Keyboard
    /// How brightly the key legends glow, from the hinge.
    let legendLight: Double
    let insets: EdgeInsets
    let screen: ScreenController
    @Binding var typing: Bool
    @Binding var showsDeck: Bool
    @Binding var showsSettings: Bool

    private var isCompact: Bool { plan.deck.width < 500 }

    var body: some View {
        VStack(spacing: 8) {
            Crease(typing: $typing, showsDeck: $showsDeck, isCompact: isCompact)
                .glassEffect(.regular, in: .capsule)
                .overlay(alignment: .top) { LightLine().padding(.horizontal, 40).offset(y: -5) }

            if keyboard != .system {
                surface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, plan.style == .book ? insets.top + 12 : keyboard == .system ? 2 : 9)
        .padding(.bottom, keyboard == .system ? 2 : max(insets.bottom, 10))
        .padding(.leading, plan.style == .book ? 4 : max(insets.leading, 10))
        .padding(.trailing, max(insets.trailing, 10))
    }

    @ViewBuilder private var surface: some View {
        if keyboard == .mac {
            MacKeyboard(legendLight: legendLight)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if showsDeck {
            ControlPanel(showsSettings: $showsSettings, screen: screen)
                .glassEffect(.regular, in: .rect(cornerRadius: 28))
                .clipShape(.rect(cornerRadius: 28))
                .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
        } else {
            TouchPad(session: session, target: screen)
                .background {
                    // Clear glass lets the Mac's light through, so the pad looks lit by the screen above it.
                    Color.clear.glassEffect(.clear, in: .rect(cornerRadius: 28))
                }
                .clipShape(.rect(cornerRadius: 28))
                .transition(.opacity)
        }
    }
}

/// Controls over a full-screen picture. They shrink to a sliver of glass when left alone.
struct FloatingControls: View {
    @Environment(MacSession.self) private var session
    @Binding var typing: Bool
    @Binding var showsDeck: Bool
    @Binding var showsSettings: Bool
    let screen: ScreenController

    @Namespace private var glass
    @State private var isOpen = true
    @State private var lastUse = Date.now

    private var staysOpen: Bool { showsDeck || !session.activeModifiers.isEmpty }

    var body: some View {
        ZStack(alignment: .bottom) {
            if showsDeck {
                ControlPanel(showsSettings: $showsSettings, screen: screen)
                    .frame(maxWidth: 400, maxHeight: 520)
                    .glassEffect(.regular, in: .rect(cornerRadius: 34))
                    .clipShape(.rect(cornerRadius: 34))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.bottom, 62)
                    .transition(.scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity))
            }
            GlassEffectContainer {
                if isOpen {
                    Crease(typing: $typing, showsDeck: $showsDeck)
                        .frame(maxWidth: 440)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID("crease", in: glass)
                } else {
                    Button { wake() } label: {
                        LightLine()
                            .frame(width: 64)
                            .frame(width: 96, height: 22)
                            .contentShape(.rect.inset(by: -14))
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .capsule)
                    .glassEffectID("crease", in: glass)
                    .accessibilityLabel("Show controls")
                }
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: isOpen)
        .animation(.spring(duration: 0.4, bounce: 0.12), value: showsDeck)
        .onChange(of: session.activeModifiers) { lastUse = .now }
        .onChange(of: showsDeck) { lastUse = .now }
        .task(id: Trigger(use: lastUse, staysOpen: staysOpen, isOpen: isOpen)) {
            guard isOpen, !staysOpen else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { isOpen = false }
        }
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

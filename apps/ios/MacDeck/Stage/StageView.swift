import SwiftUI

/// The Mac's screen and its controls, arranged for however the device is being held.
struct StageView: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var screen = ScreenController()
    @State private var hinge = HingeLight()
    @State private var typing = false
    @State private var showsDeck = false
    @State private var showsSettings = false

    var body: some View {
        // The outer reader knows what the system covers. The inner one spans the whole window, fold included.
        GeometryReader { safe in
            GeometryReader { full in
                stage(size: full.size, insets: safe.safeAreaInsets, fold: full.activeFold)
            }
            .ignoresSafeArea()
        }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .followsHinge(hinge)
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .onChange(of: session.textFocusCount) {
            if preferences.raisesKeyboard { typing = true }
        }
    }

    private func stage(size: CGSize, insets: EdgeInsets, fold: CGRect?) -> some View {
        // A full Mac keyboard needs room for fourteen keys across. Narrower than that, iOS's own is better.
        let deckWidth = fold.map { $0.height > $0.width ? size.width - $0.maxX : size.width } ?? size.width
        let fitsMacKeyboard = deckWidth >= 600
        let keyboard: StagePlan.Keyboard = !typing ? .none : fitsMacKeyboard ? .mac : .system
        let plan = StagePlan(
            size: size,
            insets: (insets.top, insets.leading, insets.bottom, insets.trailing),
            fold: fold,
            pictureAspect: session.pictureSize.width / max(session.pictureSize.height, 1),
            keyboard: keyboard
        )

        return ZStack(alignment: .topLeading) {
            Ambience(colors: session.glow, horizon: plan.style == .immersive ? 0.5 : plan.style == .book ? 0 : plan.screen.maxY / max(size.height, 1), isSideways: plan.style == .book)
                .opacity(hinge.lift)
                .animation(.easeOut(duration: 0.3), value: hinge.lift)

            MacScreen(session: session, controller: screen)
                .overlay { TouchPad(session: session, target: screen, coversPicture: true) }
                .overlay { Color.black.opacity(0.92 * (1 - hinge.lift)).allowsHitTesting(false) }
                .placed(in: plan.screen)

            if plan.style == .immersive {
                FloatingControls(typing: $typing, showsDeck: $showsDeck, showsSettings: $showsSettings, screen: screen)
                    .padding(insets)
                    .padding(12)
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity)
            } else {
                DeckView(
                    plan: plan, keyboard: keyboard, legendLight: hinge.lift, insets: insets, screen: screen,
                    typing: $typing, showsDeck: $showsDeck, showsSettings: $showsSettings
                )
                .placed(in: plan.deck)
                .transition(.opacity)
            }

            KeyCapture(session: session, showsKeyboard: Binding(
                get: { typing && !fitsMacKeyboard },
                set: { typing = $0 }
            ))
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)

            ConnectionCard()
                .placed(in: plan.screen)

            NoticeView()
                .frame(width: size.width)
                .padding(.top, insets.top + 14)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.12), value: plan)
        .sensoryFeedback(trigger: plan.style) { old, new in
            // The click of a lid settling into place.
            preferences.haptics && old != new && (new == .laptop || new == .book) ? .impact(weight: .medium, intensity: 0.8) : nil
        }
    }
}

extension View {
    func placed(in rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0))
            .offset(x: rect.minX, y: rect.minY)
    }
}

extension GeometryProxy {
    /// Where a half-folded iPhone Duo creases. Nil when the screen is flat or doesn't fold.
    var activeFold: CGRect? {
        if #available(iOS 27.1, *) {
            return reservedRegions(kind: .division).first?.frame
        }
        return nil
    }
}

/// Raises the light as the device opens, like lifting a laptop's lid.
///
/// It only drives light. Layout follows the fold's reserved region, as Apple asks.
@MainActor @Observable
final class HingeLight {
    /// 0 is dark, 1 is fully lit. Devices without a hinge are always lit.
    private(set) var lift = 1.0

    func follow(degrees: Double?, isPartlyOpen: Bool) {
        guard let degrees, isPartlyOpen else {
            lift = 1
            return
        }
        let t = min(max((degrees - 25) / 60, 0), 1)
        let next = t * t * (3 - 2 * t)
        if abs(next - lift) > 0.004 { lift = next }
    }
}

private struct HingeFollower: ViewModifier {
    let light: HingeLight

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                light.follow(degrees: context.hinge?.angle.degrees, isPartlyOpen: context.hinge?.status == .partiallyOpen)
            }
        } else {
            content
        }
    }
}

private extension View {
    func followsHinge(_ light: HingeLight) -> some View { modifier(HingeFollower(light: light)) }
}

/// The Mac's own colors spilling from its screen onto the controls.
struct Ambience: View {
    let colors: [Color]
    /// Where the light comes from: the bottom edge of the picture, as a fraction of the height.
    let horizon: Double
    var isSideways = false

    var body: some View {
        MeshGradient(width: 4, height: 4, points: points, colors: mesh, smoothsColors: true)
            .saturation(1.5)
            .brightness(0.04)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var points: [SIMD2<Float>] {
        if isSideways {
            let rows: [Float] = [0, 0.33, 0.66, 1]
            return rows.flatMap { y in [0, 0.5, 0.74, 1].map { SIMD2(Float($0), y) } }
        }
        let light = Float(min(max(horizon, 0.05), 0.9))
        let rows: [Float] = [0, light, light + (1 - light) * 0.42, 1]
        return rows.flatMap { y in [0, 0.33, 0.66, 1].map { SIMD2(Float($0), y) } }
    }

    private var mesh: [Color] {
        let top = Array(colors.prefix(4)), bottom = Array(colors.suffix(4))
        if isSideways {
            let edge = [top[3], top[3], bottom[3], bottom[3]]
            return (0..<4).flatMap { [edge[$0].opacity(0.5), edge[$0].opacity(0.85), edge[$0].opacity(0.32), Color.black] }
        }
        return top.map { $0.opacity(0.4) }
            + bottom.map { $0.opacity(0.9) }
            + bottom.map { $0.opacity(0.36) }
            + Array(repeating: .black, count: 4)
    }
}

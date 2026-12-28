import GameController
import SwiftUI

/// The Mac's screen and its controls, arranged for however the device is being held.
struct StageView: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    @Environment(StageControls.self) private var controls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hinge = HingeLight()
    /// Whether the trial is over, or hasn't started. The Mac can be seen but not used.
    var isShut = false

    var body: some View {
        @Bindable var controls = controls
        // The outer reader knows what the system covers. The inner one spans the whole window, fold included.
        GeometryReader { safe in
            GeometryReader { full in
                stage(size: full.size, insets: full.clearing(safe.safeAreaInsets), fold: full.activeFold, cameras: full.cameras)
            }
            .ignoresSafeArea()
        }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .followsHinge(hinge)
        .sheet(isPresented: $controls.showsSettings) { SettingsView() }
        .sheet(item: $controls.composing) { AskSheet(purpose: $0) }
        .sheet(item: $controls.tool) { tool in
            switch tool {
            case .files: FilesView()
            case .commands: CommandsView()
            case .replies: RepliesView()
            }
        }
        .onChange(of: session.assistant?.task?.ask?.id, initial: true) { _, asked in
            // It can't go on without an answer, so it doesn't wait to be found.
            if asked != nil, !isShut { self.controls.showsAssistant = true }
        }
        .onChange(of: isShut, initial: true) {
            guard isShut else { return }
            self.controls.closeAll()
            session.playsSound = false
        }
        .onChange(of: session.assistant?.task == nil) { _, isGone in
            if isGone { self.controls.showsAssistant = false }
        }
        .onChange(of: session.textFocusCount) {
            // With a real keyboard attached, one on screen would only be in the way.
            if !isShut, preferences.raisesKeyboard, GCKeyboard.coalesced == nil { self.controls.typing = true }
        }
    }

    private func stage(size: CGSize, insets: EdgeInsets, fold: CGRect?, cameras: [CGRect]) -> some View {
        let fitsMacKeyboard = StagePlan.fitsMacKeyboard(size: size, fold: fold)
        let keyboard: StagePlan.Keyboard = !controls.typing ? .none : fitsMacKeyboard ? .mac : .system
        let plan = StagePlan.filling(
            size: size,
            insets: insets,
            cameras: cameras,
            fold: fold,
            pictureAspect: session.pictureSize.width / max(session.pictureSize.height, 1),
            keyboard: keyboard
        )

        return ZStack(alignment: .topLeading) {
            ambience(plan, height: size.height)
            picture(plan, keyboard: keyboard)
            // Under the controls, so Settings can be reached while the Mac can't.
            ConnectionCard()
                .placed(in: plan.screen)
            if !isShut { DialogCard().placed(in: plan.screen) }
            LightLine()
                .placed(in: plan.light)
                .opacity(plan.style == .immersive ? 0 : 1)
            surface(plan, keyboard: keyboard, size: size, insets: plan.deckInsets(insets, cameras: cameras))
            if !isShut { keyCapture(usesSystemKeyboard: !fitsMacKeyboard) }
            NoticeView()
                .frame(width: plan.screen.width)
                .offset(x: plan.screen.minX, y: insets.top + 14)
        }
        .animation(.stage(reduceMotion: reduceMotion), value: plan)
        .sensoryFeedback(trigger: plan.style) { old, new in
            // The click of a lid settling into place.
            guard preferences.haptics, old != new, new == .laptop || new == .book else { return nil }
            return .impact(weight: .medium, intensity: 0.8)
        }
    }

    private func ambience(_ plan: StagePlan, height: CGFloat) -> some View {
        let horizon: Double
        switch plan.style {
        case .immersive: horizon = 0.5
        case .book: horizon = 0
        case .laptop, .stacked: horizon = plan.screen.maxY / max(height, 1)
        }
        // Until the Mac sends its colors, the light is the app icon's.
        let isDark = session.glow.allSatisfy { $0 == .black }
        return Ambience(colors: isDark ? Ambience.dawn : session.glow, horizon: horizon, isSideways: plan.style == .book)
            .opacity(hinge.lift)
            .animation(.easeOut(duration: 0.3), value: hinge.lift)
    }

    private func picture(_ plan: StagePlan, keyboard: StagePlan.Keyboard) -> some View {
        MacScreen(session: session, controller: controls.screen, fillsWidth: keyboard == .system)
            .overlay { TouchPad(session: session, target: controls.screen, coversPicture: true) }
            .overlay { Color.black.opacity(0.92 * (1 - hinge.lift)).allowsHitTesting(false) }
            .placed(in: plan.screen)
    }

    @ViewBuilder private func surface(_ plan: StagePlan, keyboard: StagePlan.Keyboard, size: CGSize, insets: EdgeInsets) -> some View {
        if plan.style == .immersive {
            FloatingControls()
                .padding(insets)
                .padding(12)
                .frame(width: size.width, height: size.height, alignment: .bottom)
                .transition(.opacity)
        } else {
            DeckView(plan: plan, keyboard: keyboard, legendLight: hinge.lift, insets: insets)
                .placed(in: plan.deck)
                .transition(.opacity)
        }
    }

    private func keyCapture(usesSystemKeyboard: Bool) -> some View {
        KeyCapture(session: session, showsKeyboard: Binding(
            get: { controls.typing && usesSystemKeyboard },
            set: { controls.typing = $0 }
        ))
        .frame(width: 1, height: 1)
        .accessibilityHidden(true)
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

    /// Cameras and other parts of the screen that can't show anything.
    var cameras: [CGRect] {
        guard #available(iOS 27.1, *) else { return [] }
        return reservedRegions(kind: .occlusion).map(\.frame)
    }

    /// The safe area, grown to clear a camera or iPad's window buttons in a top corner. iOS doesn't count those itself.
    func clearing(_ safeArea: EdgeInsets) -> EdgeInsets {
        // Anything taller is at the side, where moving down wouldn't help.
        let corners = cameras.filter { $0.maxY <= 100 }
        var insets = safeArea
        insets.top = max(insets.top, corners.map(\.maxY).max() ?? 0)
        return insets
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

    /// The app icon's own light: sky, violet, rose, amber.
    static let dawn: [Color] = {
        let light = [
            Color(red: 0.36, green: 0.49, blue: 1), Color(red: 0.65, green: 0.42, blue: 1),
            Color(red: 1, green: 0.44, blue: 0.61), Color(red: 1, green: 0.7, blue: 0.37)
        ]
        return light + light
    }()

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

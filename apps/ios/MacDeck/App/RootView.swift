import SwiftUI

struct RootView: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lock = AppLock()

    private var isShut: Bool { store.level == .nothing }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if lock.isLocked {
                LockedView(lock: lock)
            } else if session.phase == .unpaired || session.phase == .rejected {
                WelcomeView()
                    .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 1.04)))
            } else {
                StageView()
                    .transition(.opacity)
                    .allowsHitTesting(!isShut)
                    .accessibilityHidden(isShut)
                if isShut {
                    // The Mac stays visible behind it, so it's clear that it is connected.
                    UnlockView()
                        .background(.ultraThinMaterial)
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth(duration: 0.6), value: session.phase == .unpaired || session.phase == .rejected)
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                store.tick()
                UIApplication.shared.isIdleTimerDisabled = true
                Task {
                    await lock.unlock(ifNeeded: preferences.requiresUnlock)
                    if !lock.isLocked { session.becomeActive() }
                }
            case .background:
                UIApplication.shared.isIdleTimerDisabled = false
                session.resignActive()
                if preferences.requiresUnlock { lock.lock() }
            default: break
            }
        }
        .onChange(of: lock.isLocked) { _, isLocked in
            if !isLocked, scenePhase == .active { session.becomeActive() }
        }
    }
}

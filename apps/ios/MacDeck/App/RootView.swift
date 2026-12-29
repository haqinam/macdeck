import SwiftUI

struct RootView: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lock = AppLock()
    @State private var wasAway = true

    private var isShut: Bool { !store.isOpen && !session.isSample }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if lock.isLocked {
                LockedView(lock: lock)
            } else if session.phase == .unpaired || session.phase == .rejected {
                WelcomeView()
                    .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 1.04)))
            } else {
                StageView(isShut: isShut)
                    .transition(.opacity)
                    .allowsHitTesting(!isShut)
                    // VoiceOver can press a button without touching it.
                    .disabled(isShut)
                    .accessibilityHidden(isShut)
                if isShut {
                    // The Mac stays visible behind it, so it's clear that it is connected.
                    UnlockView()
                        .background(.regularMaterial)
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth(duration: 0.6), value: session.phase == .unpaired || session.phase == .rejected)
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                // Not after a glance at Control Center, which would end a trial in the middle of something.
                if wasAway {
                    wasAway = false
                    store.checkTime()
                    Task { await store.load() }
                }
                UIApplication.shared.isIdleTimerDisabled = true
                Task {
                    await lock.unlock(ifNeeded: preferences.requiresUnlock)
                    if !lock.isLocked { session.becomeActive() }
                }
            case .background:
                wasAway = true
                UIApplication.shared.isIdleTimerDisabled = false
                session.resignActive()
                if preferences.requiresUnlock { lock.lock() }
            default: break
            }
        }
        .onChange(of: session.phase == .live) { _, isLive in
            // In time to decide, and not in the middle of something.
            if isLive { updateAlerts() }
            guard isLive, let left = store.daysLeft, left <= 2 else { return }
            session.show(left == 1 ? "Last day of your trial. Unlock in Settings." : "2 days left in your trial", for: 6)
        }
        .onChange(of: preferences.wantsAlerts) { updateAlerts() }
        .onChange(of: isShut) { updateAlerts() }
        .onChange(of: lock.isLocked) { _, isLocked in
            if !isLocked, scenePhase == .active { session.becomeActive() }
        }
    }

    private func updateAlerts() {
        guard session.phase == .live, !session.isSample, let mac = session.mac, let address = session.address else { return }
        Task { await Alerts.shared.update(isWanted: preferences.wantsAlerts && !isShut, mac: mac, address: address) }
    }
}

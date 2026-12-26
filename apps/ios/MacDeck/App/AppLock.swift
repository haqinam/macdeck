import LocalAuthentication
import SwiftUI

/// Asks for Touch ID, Face ID or the passcode before showing the Mac, when the person wants that.
@MainActor @Observable
final class AppLock {
    private(set) var isLocked: Bool
    @ObservationIgnored private var isAsking = false

    init(defaults: UserDefaults = .standard) {
        isLocked = defaults.bool(forKey: "requiresUnlock")
    }

    func lock() { isLocked = true }

    func unlock(ifNeeded isRequired: Bool) async {
        guard isRequired else {
            isLocked = false
            return
        }
        guard isLocked, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        if (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock control of your Mac")) == true {
            isLocked = false
        }
    }
}

struct LockedView: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: 28) {
            FoldMark(openness: 0.35)
                .frame(width: 96, height: 72)
            Button("Unlock", systemImage: "lock.open") {
                Task { await lock.unlock(ifNeeded: true) }
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
    }
}

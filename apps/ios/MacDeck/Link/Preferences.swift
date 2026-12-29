import Foundation
import Observation

/// Settings that belong to this device.
@MainActor @Observable
final class Preferences {
    enum TouchStyle: String, CaseIterable, Identifiable {
        case trackpad, direct
        var id: Self { self }
        var title: String { self == .trackpad ? "Trackpad" : "Touch" }
    }

    var pointerSpeed: Double { didSet { store.set(pointerSpeed, forKey: "pointerSpeed") } }
    var touchStyle: TouchStyle { didSet { store.set(touchStyle.rawValue, forKey: "touchStyle") } }
    var naturalScrolling: Bool { didSet { store.set(naturalScrolling, forKey: "naturalScrolling") } }
    var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    var raisesKeyboard: Bool { didSet { store.set(raisesKeyboard, forKey: "raisesKeyboard") } }
    var smoothMotion: Bool { didSet { store.set(smoothMotion, forKey: "smoothMotion") } }
    var wantsAlerts: Bool { didSet { store.set(wantsAlerts, forKey: "wantsAlerts") } }
    var requiresUnlock: Bool { didSet { store.set(requiresUnlock, forKey: "requiresUnlock") } }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        store.register(defaults: ["pointerSpeed": 1.0, "naturalScrolling": true, "haptics": true, "raisesKeyboard": true, "smoothMotion": true, "wantsAlerts": true])
        self.store = store
        pointerSpeed = store.double(forKey: "pointerSpeed")
        touchStyle = TouchStyle(rawValue: store.string(forKey: "touchStyle") ?? "") ?? .trackpad
        naturalScrolling = store.bool(forKey: "naturalScrolling")
        haptics = store.bool(forKey: "haptics")
        raisesKeyboard = store.bool(forKey: "raisesKeyboard")
        smoothMotion = store.bool(forKey: "smoothMotion")
        wantsAlerts = store.bool(forKey: "wantsAlerts")
        requiresUnlock = store.bool(forKey: "requiresUnlock")
    }
}

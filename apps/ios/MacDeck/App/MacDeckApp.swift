import SwiftUI

@main
struct MacDeckApp: App {
    @State private var preferences: Preferences
    @State private var session: MacSession
    @State private var store: Store
    @State private var controls: StageControls

    init() {
        let preferences = Preferences()
        _preferences = State(initialValue: preferences)
        let store = Store()
        _store = State(initialValue: store)
        _controls = State(initialValue: StageControls(store: store))
        _session = State(initialValue: MacSession(preferences: preferences))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(preferences)
                .environment(controls)
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
        .commands { MacCommands(session: session, controls: controls) }
    }
}

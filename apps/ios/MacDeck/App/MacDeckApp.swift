import SwiftUI

@main
struct MacDeckApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var preferences: Preferences
    @State private var session: MacSession
    @State private var store = Store(connects: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
    @State private var controls = StageControls()

    init() {
        let preferences = Preferences()
        _preferences = State(initialValue: preferences)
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
        .commands { MacCommands(session: session, controls: controls, isOpen: store.isOpen || session.isSample) }
    }
}

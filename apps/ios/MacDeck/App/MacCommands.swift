import SwiftUI

/// The iPad's menu bar. A keyboard's own shortcuts belong to the Mac, so the few here use ⌃⌥⌘.
struct MacCommands: Commands {
    let session: MacSession
    let controls: StageControls
    /// False once the trial is over.
    let isOpen: Bool

    var body: some Commands {
        // There's only ever one Mac on screen, and ⌘N is worth more over there.
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .appSettings) { SettingsItem(session: session, controls: controls).disabled(!isOpen) }
        CommandGroup(before: .toolbar) { ViewItems(session: session, controls: controls).disabled(!isOpen) }
        CommandMenu("Mac") { MacItems(session: session, controls: controls).disabled(!isOpen) }
    }
}

private extension MacSession {
    var isPaired: Bool { phase != .unpaired && phase != .rejected }
}

private extension View {
    func deckShortcut(_ key: KeyEquivalent) -> some View {
        keyboardShortcut(key, modifiers: [.control, .option, .command])
    }
}

private struct SettingsItem: View {
    let session: MacSession
    let controls: StageControls

    var body: some View {
        Button("Settings…", systemImage: "gearshape") { controls.showsSettings = true }
            .deckShortcut(",")
            .disabled(!session.isPaired)
    }
}

private struct ViewItems: View {
    let session: MacSession
    @Bindable var controls: StageControls

    var body: some View {
        Group {
            Toggle("Keyboard", systemImage: "keyboard", isOn: $controls.typing)
                .deckShortcut("k")
            Toggle("Controls", systemImage: "square.grid.2x2", isOn: $controls.showsDeck)
                .deckShortcut("c")
        }
        .disabled(!session.isPaired)
        Button("Zoom to Fit", systemImage: "minus.magnifyingglass") { controls.screen.resetZoom() }
            .deckShortcut("0")
            .disabled(!controls.screen.isZoomed)
    }
}

private struct MacItems: View {
    let session: MacSession
    let controls: StageControls

    var body: some View {
        Group {
            Button("Ask Your Mac…", systemImage: "sparkles") { controls.toggleAssistant(hasTask: session.assistant?.task != nil) }
                .deckShortcut("a")
            Button("Files…", systemImage: "folder") { controls.tool = .files }
                .deckShortcut("f")
            Button("Commands…", systemImage: "apple.terminal") { controls.tool = .commands }
                .deckShortcut("t")
            Divider()
            Button("Spotlight", systemImage: "magnifyingglass") { session.shortcut("spotlight") }
            Button("Mission Control", systemImage: "rectangle.3.group") { session.gesture("mission_control") }
            Button("Screenshot", systemImage: "camera.viewfinder") { session.shortcut("screenshot_ui") }
            Divider()
            Button("Copy from Mac", systemImage: "arrow.down.doc") { session.copyFromMac() }
            Divider()
            Toggle("Keep Awake", systemImage: "cup.and.saucer", isOn: Binding(
                get: { session.state?.caffeinate == true },
                set: { session.setKeepAwake($0) }
            ))
            Button("Lock Mac", systemImage: "lock") { session.lockMac() }
        }
        .disabled(session.phase != .live)
    }
}

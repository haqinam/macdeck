import SwiftUI

/// What's open on the stage. Shared, so the iPad's menu bar and the glass controls do the same things.
@MainActor @Observable
final class StageControls {
    /// The keyboard, the controls and the assistant take turns in the same place.
    var typing = false { didSet { if typing { showsDeck = false; showsAssistant = false } } }
    var showsDeck = false { didSet { if showsDeck { typing = false; showsAssistant = false } } }
    var showsAssistant = false { didSet { if showsAssistant { typing = false; showsDeck = false } } }
    var showsPanel: Bool { showsDeck || showsAssistant }
    /// What is being written to the assistant.
    var composing: AskSheet.Purpose?
    var showsSettings = false
    var showsUnlock = false
    @ObservationIgnored private let store: Store
    let screen = ScreenController()

    init(store: Store) {
        self.store = store
    }

    /// Runs something the unlock adds, or offers the unlock.
    func extra(_ action: () -> Void) {
        if store.allowsExtras { action() } else { showsUnlock = true }
    }

    func toggleDeck() {
        if showsDeck { showsDeck = false } else { extra { showsDeck = true } }
    }

    /// Shows the task there is, or asks for one. A task that's already running can always be seen and stopped.
    func toggleAssistant(hasTask: Bool) {
        if hasTask { showsAssistant.toggle() } else { extra { composing = .request } }
    }
}

extension Animation {
    /// How everything on the stage moves. It doesn't bounce, so the picture never swings past the fold.
    static func stage(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.45)
    }
}

extension View {
    /// Glass with a little smoke in it, so white legends stay readable over a bright Mac.
    func smokedGlass(_ glass: Glass = .regular, in shape: some Shape) -> some View {
        modifier(SmokedGlass(glass: glass, shape: shape))
    }
}

private struct SmokedGlass<Outline: Shape>: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let glass: Glass
    let shape: Outline

    func body(content: Content) -> some View {
        content.glassEffect(glass.tint(.black.opacity(contrast == .increased ? 0.75 : 0.35)), in: shape)
    }
}

import SwiftUI

/// What's open on the stage. Shared, so the iPad's menu bar and the glass controls do the same things.
@MainActor @Observable
final class StageControls {
    /// The keyboard and the controls take turns in the same place.
    var typing = false { didSet { if typing { showsDeck = false } } }
    var showsDeck = false { didSet { if showsDeck { typing = false } } }
    var showsSettings = false
    let screen = ScreenController()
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

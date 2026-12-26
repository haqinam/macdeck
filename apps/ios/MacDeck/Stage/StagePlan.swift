import CoreGraphics

/// Divides the window between the Mac's screen and the controls.
///
/// One rule covers every device: if the controls fit beside the picture they get their own
/// surface, and otherwise they float over it. A half-folded screen always divides at the fold.
struct StagePlan: Equatable {
    enum Style { case laptop, book, stacked, immersive }

    /// Which keyboard is showing: iOS's own, or the full Mac keyboard drawn on the deck.
    enum Keyboard { case none, system, mac }

    let style: Style
    let screen: CGRect
    /// Where the controls go. Empty when they float.
    let deck: CGRect

    static let minimumDeck: CGFloat = 230
    static let crease: CGFloat = 52

    /// `insets` are the parts of `size` covered by the system: status bar, camera, home indicator, keyboard.
    init(size: CGSize, insets: (top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat), fold: CGRect?, pictureAspect: CGFloat, keyboard: Keyboard) {
        let full = CGRect(origin: .zero, size: size)
        let keyboardIsUp = keyboard == .system
        let aspect = max(pictureAspect, 0.2)

        if let fold, fold.width > fold.height, !keyboardIsUp {
            style = .laptop
            screen = CGRect(x: 0, y: 0, width: size.width, height: max(fold.minY, 0))
            deck = CGRect(x: 0, y: fold.maxY, width: size.width, height: max(size.height - fold.maxY, 0))
            return
        }
        if let fold, fold.height >= fold.width, !keyboardIsUp {
            style = .book
            screen = CGRect(x: 0, y: 0, width: max(fold.minX, 0), height: size.height)
            deck = CGRect(x: fold.maxX, y: 0, width: max(size.width - fold.maxX, 0), height: size.height)
            return
        }

        let usableWidth = size.width - insets.leading - insets.trailing
        let pictureHeight = usableWidth / aspect
        let usableBottom = size.height - (keyboardIsUp ? insets.bottom : 0)

        if keyboardIsUp {
            // The system keyboard is the deck. Only the crease stays, riding on top of it.
            let height = max(min(pictureHeight, usableBottom - insets.top - Self.crease), 0)
            style = .stacked
            screen = CGRect(x: insets.leading, y: insets.top, width: usableWidth, height: height)
            deck = CGRect(x: 0, y: usableBottom - Self.crease, width: size.width, height: Self.crease)
        } else if keyboard == .mac {
            let height = min(330, size.height * 0.46) + insets.bottom
            style = .stacked
            deck = CGRect(x: 0, y: size.height - height, width: size.width, height: height)
            screen = CGRect(x: insets.leading, y: insets.top, width: usableWidth, height: max(deck.minY - insets.top, 0))
        } else if size.height - insets.top - pictureHeight >= Self.minimumDeck + insets.bottom {
            style = .stacked
            screen = CGRect(x: insets.leading, y: insets.top, width: usableWidth, height: pictureHeight)
            deck = CGRect(x: 0, y: screen.maxY, width: size.width, height: size.height - screen.maxY)
        } else {
            style = .immersive
            screen = full
            deck = .zero
        }
    }
}

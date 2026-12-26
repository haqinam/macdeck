import SwiftUI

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
    /// The line of light between the two. It lies in the fold when there is one.
    let light: CGRect

    static let minimumDeck: CGFloat = 230
    /// The strip of modifiers, with the room around it.
    static let crease: CGFloat = 58
    /// The shortest trackpad that's still useful next to a keyboard.
    static let shortestPad: CGFloat = 72
    static let gap: CGFloat = 8

    /// `insets` are the parts of `size` covered by the system: status bar, camera, home indicator, keyboard.
    init(size: CGSize, insets: (top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat), fold: CGRect?, pictureAspect: CGFloat, keyboard: Keyboard) {
        // Everything below here is behind iOS's keyboard.
        let floor = size.height - (keyboard == .system ? insets.bottom : 0)

        if let fold, fold.width > fold.height {
            // Usually the fold itself. In a narrow window iOS's keyboard can reach it, and the strip rides on top.
            let top = max(min(fold.maxY, floor - Self.crease), 0)
            style = .laptop
            screen = CGRect(x: 0, y: 0, width: size.width, height: max(min(fold.minY, top), 0))
            deck = CGRect(x: 0, y: top, width: size.width, height: max(floor - top, 0))
            light = Self.line(y: min(fold.midY, top + 3), width: size.width)
            return
        }
        if let fold {
            style = .book
            screen = CGRect(x: 0, y: 0, width: max(fold.minX, 0), height: max(floor, 0))
            deck = CGRect(x: fold.maxX, y: 0, width: max(size.width - fold.maxX, 0), height: max(floor, 0))
            light = CGRect(x: fold.midX - 1, y: 40, width: 2, height: max(floor - 80, 0))
            return
        }

        let usableWidth = max(size.width - insets.leading - insets.trailing, 0)
        let pictureHeight = usableWidth / max(pictureAspect, 0.2)
        // What's left under the picture once it's as wide as it can be.
        let room = floor - insets.top - pictureHeight
        let needed: CGFloat
        switch keyboard {
        case .none:
            needed = Self.minimumDeck + insets.bottom
        case .mac:
            needed = min(330, size.height * 0.46) + insets.bottom
        case .system:
            // A little trackpad stays above the keyboard when it fits. Otherwise the picture gets the room.
            needed = room >= Self.crease + Self.gap + Self.shortestPad ? room : Self.crease
        }

        if keyboard == .none, room < needed {
            style = .immersive
            screen = CGRect(origin: .zero, size: size)
            deck = .zero
            light = CGRect(x: size.width / 2 - 32, y: size.height - insets.bottom - 37, width: 64, height: 2)
            return
        }
        let height = keyboard == .system ? needed : max(room, needed)
        style = .stacked
        deck = CGRect(x: 0, y: floor - height, width: size.width, height: height)
        screen = CGRect(x: insets.leading, y: insets.top, width: usableWidth, height: max(deck.minY - insets.top, 0))
        light = Self.line(y: deck.minY + 3, width: size.width)
    }

    /// A closed iPhone Duo keeps a whole column clear beside its camera. The picture starts below the camera, so it can
    /// use that column too, as long as a trackpad still fits under the wider picture.
    static func filling(size: CGSize, insets: EdgeInsets, cameras: [CGRect], fold: CGRect?, pictureAspect: CGFloat, keyboard: Keyboard) -> StagePlan {
        func plan(leading: CGFloat, trailing: CGFloat) -> StagePlan {
            StagePlan(size: size, insets: (insets.top, leading, insets.bottom, trailing), fold: fold, pictureAspect: pictureAspect, keyboard: keyboard)
        }
        let clear = plan(leading: insets.leading, trailing: insets.trailing)
        guard clear.style == .stacked, !cameras.isEmpty, cameras.allSatisfy({ $0.maxY <= insets.top }) else { return clear }
        let wide = plan(leading: 0, trailing: 0)
        return wide.style == .stacked ? wide : clear
    }

    private static func line(y: CGFloat, width: CGFloat) -> CGRect {
        CGRect(x: 40, y: y - 1, width: max(width - 80, 0), height: 2)
    }

    /// The Mac keyboard needs room for fourteen keys across and five rows a finger can hit. Smaller than that, iOS's own is better.
    static func fitsMacKeyboard(size: CGSize, fold: CGRect?) -> Bool {
        guard let fold else { return size.width >= 600 && min(330, size.height * 0.46) >= 290 }
        return fold.width > fold.height
            ? size.width >= 600 && size.height - fold.maxY >= 290
            : size.width - fold.maxX >= 600
    }

    /// How much of the deck the Mac keyboard takes. It leaves a trackpad below it when both fit, like a laptop.
    static func keyboardHeight(in space: CGFloat) -> CGFloat {
        let shared = min(max(space * 0.56, 230), 320)
        return space - shared - gap >= shortestPad ? shared : max(space, 0)
    }

    /// A closed iPhone Duo keeps a whole column clear beside its camera. Below the camera, the controls can use it.
    func deckInsets(_ insets: EdgeInsets, cameras: [CGRect]) -> EdgeInsets {
        guard style == .stacked, !cameras.isEmpty, !cameras.contains(where: { $0.intersects(deck) }) else { return insets }
        return EdgeInsets(top: insets.top, leading: 0, bottom: insets.bottom, trailing: 0)
    }
}

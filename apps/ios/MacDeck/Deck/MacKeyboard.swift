import SwiftUI

/// A full Mac keyboard on one slab of glass. The space bar doubles as a small trackpad.
struct MacKeyboard: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    let legendLight: Double

    struct Key: Identifiable {
        let id: String
        var label: String
        var shifted: String?
        var width: CGFloat = 1
        var symbol: String?
        var modifier: Modifier?
    }

    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = 5
            let height = (proxy.size.height - gap * CGFloat(Self.rows.count - 1)) / CGFloat(Self.rows.count)
            VStack(spacing: gap) {
                ForEach(Self.rows.indices, id: \.self) { row in
                    let keys = Self.rows[row]
                    let units = keys.map(\.width).reduce(0, +)
                    let unit = (proxy.size.width - gap * CGFloat(keys.count - 1)) / units
                    HStack(spacing: gap) {
                        ForEach(keys) { key in
                            KeyCap(key: key, legendLight: legendLight)
                                .frame(width: unit * key.width, height: height)
                        }
                    }
                }
            }
        }
        .padding(8)
        .smokedGlass(.clear, in: .rect(cornerRadius: 28))
    }

    private static func letters(_ text: String) -> [Key] {
        text.map { Key(id: "Key\($0)", label: String($0)) }
    }

    static let rows: [[Key]] = [
        [Key(id: "Backquote", label: "`", shifted: "~")]
            + zip("1234567890", "!@#$%^&*()").map { Key(id: "Digit\($0)", label: String($0), shifted: String($1)) }
            + [Key(id: "Minus", label: "-", shifted: "_"), Key(id: "Equal", label: "=", shifted: "+"),
               Key(id: "Backspace", label: "delete", width: 1.5, symbol: "delete.left")],
        [Key(id: "Tab", label: "tab", width: 1.5, symbol: "arrow.right.to.line")]
            + letters("QWERTYUIOP")
            + [Key(id: "BracketLeft", label: "[", shifted: "{"), Key(id: "BracketRight", label: "]", shifted: "}"),
               Key(id: "Backslash", label: "\\", shifted: "|")],
        [Key(id: "Escape", label: "esc", width: 1.75)]
            + letters("ASDFGHJKL")
            + [Key(id: "Semicolon", label: ";", shifted: ":"), Key(id: "Quote", label: "'", shifted: "\""),
               Key(id: "Enter", label: "return", width: 1.75, symbol: "return")],
        [Key(id: "ShiftLeft", label: "shift", width: 2.25, symbol: "shift", modifier: .shift)]
            + letters("ZXCVBNM")
            + [Key(id: "Comma", label: ",", shifted: "<"), Key(id: "Period", label: ".", shifted: ">"),
               Key(id: "Slash", label: "/", shifted: "?"), Key(id: "ArrowUp", label: "up", symbol: "chevron.up"),
               Key(id: "Delete", label: "forward delete", width: 1.25, symbol: "delete.right")],
        [Key(id: "Fn", label: "fn", modifier: .fn),
         Key(id: "ControlLeft", label: "control", symbol: "control", modifier: .ctrl),
         Key(id: "AltLeft", label: "option", symbol: "option", modifier: .opt),
         Key(id: "MetaLeft", label: "command", width: 1.35, symbol: "command", modifier: .cmd),
         Key(id: "Space", label: "space", width: 5.15),
         Key(id: "MetaRight", label: "command", width: 1.35, symbol: "command", modifier: .cmd),
         Key(id: "ArrowLeft", label: "left", symbol: "chevron.left"),
         Key(id: "ArrowDown", label: "down", symbol: "chevron.down"),
         Key(id: "ArrowRight", label: "right", symbol: "chevron.right")]
    ]
}

private struct KeyCap: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    let key: MacKeyboard.Key
    let legendLight: Double

    @State private var isDown = false
    @State private var repeating: Task<Void, Never>?
    @State private var isGliding = false
    @State private var lastPoint = CGPoint.zero

    @GestureState private var isTouched = false

    private static let feedback = UIImpactFeedbackGenerator(style: .light)

    private var isLit: Bool {
        isDown || key.modifier.map { session.activeModifiers.contains($0) } == true
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(isLit ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.1)))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            }
            .overlay { legend }
            .scaleEffect(isDown ? 0.95 : 1)
            .animation(isDown ? nil : .spring(duration: 0.28, bounce: 0.3), value: isDown)
            .contentShape(.rect.inset(by: -2.5))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouched) { _, touched, _ in touched = true }
                    .onChanged { value in
                        if !isDown { press(at: value.location) } else { move(to: value.location, from: value.startLocation) }
                    }
                    .onEnded { _ in release() }
            )
            .onChange(of: isTouched) {
                // iOS can take a touch away without ending the gesture, which would leave the key repeating.
                guard !isTouched else { return }
                Task { if isDown, !isTouched { letGo() } }
            }
            .onDisappear { repeating?.cancel() }
            .accessibilityElement()
            .accessibilityLabel(key.label)
            .accessibilityAddTraits(.isKeyboardKey)
            .accessibilityAction { press(at: .zero); release() }
    }

    private var legend: some View {
        Group {
            if let symbol = key.symbol {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
            } else if key.id == "Space" {
                Capsule().frame(width: 34, height: 3).opacity(isGliding ? 1 : 0.4)
            } else if let shifted = key.shifted {
                let usesShift = session.activeModifiers.contains(.shift)
                VStack(spacing: 0) {
                    Text(shifted).opacity(usesShift ? 1 : 0.55)
                    Text(key.label).opacity(usesShift ? 0.55 : 1)
                }
                .font(.system(size: 14, weight: .medium))
            } else {
                Text(key.label).font(.system(size: key.label.count > 1 ? 13 : 18, weight: .medium))
            }
        }
        .foregroundStyle(isLit ? .black : .white)
        .shadow(color: .white.opacity(isLit ? 0 : 0.55 * legendLight), radius: 5)
        .opacity(0.35 + 0.65 * legendLight)
    }

    private func press(at point: CGPoint) {
        isDown = true
        isGliding = false
        lastPoint = point
        if preferences.haptics { Self.feedback.impactOccurred(intensity: 0.75) }
        if let modifier = key.modifier {
            session.toggle(modifier)
            return
        }
        // The space bar waits for the finger to lift, because it may be about to move the pointer.
        guard key.id != "Space" else { return }
        session.tapKey(key.id)
        repeating = Task {
            try? await Task.sleep(for: .milliseconds(420))
            while !Task.isCancelled {
                session.tapKey(key.id)
                try? await Task.sleep(for: .milliseconds(38))
            }
        }
    }

    private func move(to point: CGPoint, from start: CGPoint) {
        guard key.id == "Space" else { return }
        if !isGliding, hypot(point.x - start.x, point.y - start.y) > 10 {
            isGliding = true
            lastPoint = point
        }
        guard isGliding else { return }
        let gain = 1.9 * preferences.pointerSpeed
        session.movePointer(by: CGVector(dx: (point.x - lastPoint.x) * gain, dy: (point.y - lastPoint.y) * gain))
        lastPoint = point
    }

    private func release() {
        if key.id == "Space", !isGliding { session.tapKey("Space") }
        letGo()
    }

    private func letGo() {
        repeating?.cancel()
        repeating = nil
        isGliding = false
        isDown = false
    }
}

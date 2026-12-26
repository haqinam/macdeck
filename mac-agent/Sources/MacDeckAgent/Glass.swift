import SwiftUI

/// Liquid Glass where macOS has it, and the closest material where it doesn't.
extension View {
    @ViewBuilder func glassPanel(cornerRadius: CGFloat = 22) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            materialPanel(shape)
        }
        #else
        materialPanel(shape)
        #endif
    }

    private func materialPanel(_ shape: RoundedRectangle) -> some View {
        background(.white.opacity(0.07), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
    }

    @ViewBuilder func glassButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
        #else
        buttonStyle(.bordered)
        #endif
    }
}

/// Lets the panel's pieces of glass share what they see behind them, instead of each sampling the others.
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// A button that sits on a glass panel, where more glass would only blur the glass below it.
/// Drawn like the controls on the iPhone app's deck.
struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Color.white.opacity(configuration.isPressed ? 0.28 : 0.14), in: Capsule())
            .contentShape(Capsule())
    }
}

/// Frosts whatever is behind the window, as a popover does by itself.
struct WindowBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The colors of the MacDeck icon.
enum Palette {
    static let sky = Color(red: 0.65, green: 0.71, blue: 1)
    static let violet = Color(red: 0.63, green: 0.4, blue: 1)
    static let rose = Color(red: 1, green: 0.43, blue: 0.61)
    static let amber = Color(red: 1, green: 0.7, blue: 0.37)
    static let screen = [sky, violet, rose, amber]
}

/// Light spilling from the crease onto the glass below it, as it does in the iPhone app.
/// Give it the height and position of the `FoldingMac` it shines from.
struct CreaseGlow: View {
    /// 0 is dark, 1 is fully lit.
    let light: Double

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: -50) {
                ForEach(0..<Palette.screen.count, id: \.self) { index in
                    Ellipse().fill(Palette.screen[index])
                }
            }
            .frame(width: 380, height: 230)
            .blur(radius: 70)
            .position(x: proxy.size.width / 2, y: proxy.size.height * FoldingMac.creaseHeight + 40)
            .opacity(0.5 * light)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The icon come to life: a small glass Mac that folds shut while MacDeck is paused.
struct FoldingMac: View, Animatable {
    /// 0 is folded shut, 1 is standing open.
    var openness: Double
    /// Whether a device is using this Mac, which wakes its screen.
    var isInUse: Bool

    var animatableData: Double {
        get { openness }
        set { openness = newValue }
    }

    /// Where the crease sits, as a fraction of the height.
    static let creaseHeight: CGFloat = 0.6

    var body: some View {
        Canvas { context, size in
            let width = size.width * 0.72
            let left = (size.width - width) / 2
            let crease = size.height * Self.creaseHeight
            let lift = size.height * 0.56 * openness
            let flare = width * 0.13
            let lean = width * (0.03 + 0.09 * (1 - openness))

            let lid = pane(
                CGPoint(x: left + lean, y: crease - lift), CGPoint(x: left + width - lean, y: crease - lift),
                CGPoint(x: left + width, y: crease), CGPoint(x: left, y: crease), roundsTop: true
            )
            let base = pane(
                CGPoint(x: left, y: crease), CGPoint(x: left + width, y: crease),
                CGPoint(x: left + width + flare, y: size.height * 0.95), CGPoint(x: left - flare, y: size.height * 0.95), roundsTop: false
            )

            let strength = (isInUse ? 1 : 0.55) * openness
            context.fill(lid, with: .linearGradient(
                Gradient(colors: Palette.screen.map { $0.opacity(strength) }),
                startPoint: CGPoint(x: left, y: crease - lift), endPoint: CGPoint(x: left + width, y: crease)
            ))
            context.stroke(lid, with: .color(.white.opacity(0.7)), lineWidth: 1.2)

            context.fill(base, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.1 + 0.28 * openness), .white.opacity(0.04)]),
                startPoint: CGPoint(x: 0, y: crease), endPoint: CGPoint(x: 0, y: size.height)
            ))
            context.stroke(base, with: .color(.white.opacity(0.28)), lineWidth: 1)

            let light = Path { path in
                path.move(to: CGPoint(x: left - 2, y: crease))
                path.addLine(to: CGPoint(x: left + width + 2, y: crease))
            }
            var glow = context
            glow.addFilter(.blur(radius: 6))
            glow.stroke(light, with: .color(.white.opacity(openness)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            context.stroke(light, with: .color(.white.opacity(0.45 + 0.55 * openness)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .accessibilityHidden(true)
    }

    /// A four-cornered pane, rounded on the edge away from the crease. Points run clockwise from the top left.
    private func pane(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, roundsTop: Bool) -> Path {
        let radius = min(9, abs(d.y - a.y) / 2)
        return Path { path in
            if roundsTop {
                path.move(to: d)
                path.addArc(tangent1End: a, tangent2End: b, radius: radius)
                path.addArc(tangent1End: b, tangent2End: c, radius: radius)
                path.addLine(to: c)
            } else {
                path.move(to: a)
                path.addLine(to: b)
                path.addArc(tangent1End: c, tangent2End: d, radius: radius)
                path.addArc(tangent1End: d, tangent2End: a, radius: radius)
            }
            path.closeSubpath()
        }
    }
}

import SwiftUI

/// MacDeck's mark: two panes of glass meeting at a lit crease.
struct FoldMark: View, Animatable {
    /// 0 is folded shut, 1 is standing open like a laptop.
    var openness: Double

    var animatableData: Double {
        get { openness }
        set { openness = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let width = size.width * 0.8
            let left = (size.width - width) / 2
            let crease = size.height * 0.6
            let lift = size.height * 0.56 * openness
            let flare = width * 0.13

            // The lid stands up from the crease. Its top edge narrows as it leans away.
            let lean = (1 - openness) * width * 0.09
            var lid = Path()
            lid.move(to: CGPoint(x: left, y: crease))
            lid.addLine(to: CGPoint(x: left + lean, y: crease - lift))
            lid.addLine(to: CGPoint(x: left + width - lean, y: crease - lift))
            lid.addLine(to: CGPoint(x: left + width, y: crease))
            lid.closeSubpath()

            var base = Path()
            base.move(to: CGPoint(x: left, y: crease))
            base.addLine(to: CGPoint(x: left + width, y: crease))
            base.addLine(to: CGPoint(x: left + width + flare, y: size.height * 0.94))
            base.addLine(to: CGPoint(x: left - flare, y: size.height * 0.94))
            base.closeSubpath()

            let line = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            context.fill(lid, with: .linearGradient(Gradient(colors: [.white.opacity(0.04), .white.opacity(0.34 * openness + 0.05)]),
                                                    startPoint: CGPoint(x: 0, y: crease - lift), endPoint: CGPoint(x: 0, y: crease)))
            context.stroke(lid, with: .color(.white.opacity(0.55)), style: line)
            context.fill(base, with: .linearGradient(Gradient(colors: [.white.opacity(0.42 * openness), .white.opacity(0.02)]),
                                                     startPoint: CGPoint(x: 0, y: crease), endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(base, with: .color(.white.opacity(0.28)), style: line)

            var light = Path()
            light.move(to: CGPoint(x: left, y: crease))
            light.addLine(to: CGPoint(x: left + width, y: crease))
            var glow = context
            glow.addFilter(.blur(radius: 7))
            glow.stroke(light, with: .color(.white.opacity(openness)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(light, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

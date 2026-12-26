import CoreGraphics

/// Moves the pointer the instant the finger moves, then agrees with the Mac once it answers.
///
/// Every input is numbered. The Mac reports a position along with the last input it had applied,
/// so inputs still on their way are replayed on top of the reported position. When nothing is in
/// flight, the prediction and the Mac are the same by construction.
struct PointerPredictor {
    private enum Input {
        case move(CGVector)
        case place(CGPoint)
    }

    private(set) var position = CGPoint(x: 0.5, y: 0.5)
    private var pending: [(number: Int, input: Input)] = []
    private var lastNumber = 0

    /// Coordinates are normalized to the display: 0...1 on both axes.
    mutating func move(by delta: CGVector) -> Int {
        record(.move(delta))
    }

    mutating func place(at point: CGPoint) -> Int {
        record(.place(point))
    }

    mutating func confirm(_ reported: CGPoint, through number: Int) {
        pending.removeAll { $0.number <= number }
        position = pending.reduce(reported) { Self.apply($1.input, to: $0) }
    }

    /// Forgets inputs that were lost with the old connection.
    mutating func reset() {
        pending.removeAll()
        lastNumber = 0
    }

    private mutating func record(_ input: Input) -> Int {
        lastNumber += 1
        pending.append((lastNumber, input))
        if pending.count > 600 { pending.removeFirst(300) }
        position = Self.apply(input, to: position)
        return lastNumber
    }

    private static func apply(_ input: Input, to point: CGPoint) -> CGPoint {
        switch input {
        case .move(let delta): clamp(CGPoint(x: point.x + delta.dx, y: point.y + delta.dy))
        case .place(let target): clamp(target)
        }
    }

    private static func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
    }
}

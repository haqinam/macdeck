import SwiftUI
import UIKit

/// What a touch surface controls besides the pointer.
@MainActor
protocol TouchPadTarget: AnyObject {
    /// The point on the Mac's display under a point in the pad, normalized. Nil when the pad isn't over the picture.
    func displayPoint(for point: CGPoint, in view: UIView) -> CGPoint?
    func zoom(by factor: CGFloat)
}

/// A multi-touch surface that behaves like a Mac trackpad, or like touching the Mac's screen directly.
struct TouchPad: UIViewRepresentable {
    let session: MacSession
    var target: TouchPadTarget?
    var coversPicture = false

    func makeUIView(context: Context) -> TouchPadView {
        let view = TouchPadView()
        view.session = session
        return view
    }

    func updateUIView(_ view: TouchPadView, context: Context) {
        view.target = target
        view.coversPicture = coversPicture
    }
}

final class TouchPadView: UIView, UIPointerInteractionDelegate {
    weak var session: MacSession?
    weak var target: TouchPadTarget?
    var coversPicture = false

    private enum Mode { case undecided, pointing, dragging, scrolling, zooming, swiping, ignoring }

    private struct Finger {
        var start: CGPoint
        var last: CGPoint
        var lastTime: TimeInterval
    }

    private var fingers: [UITouch: Finger] = [:]
    private var mode = Mode.undecided
    private var mostFingers = 0
    private var beganAt: TimeInterval = 0
    private var travel: CGFloat = 0
    private var lastTap: (at: TimeInterval, point: CGPoint, count: Int)?
    private var pinchDistance: CGFloat = 0
    private var startPinchDistance: CGFloat = 0
    private var holdTimer: Timer?
    private var mouseButton: MacSession.MouseButton?

    private var velocity = CGVector.zero
    private var glide: CADisplayLink?
    private var lastScrollAt: TimeInterval = 0

    /// Light under the fingertip, so the glass answers a touch before the Mac does.
    private let bloom: CAGradientLayer = {
        let layer = CAGradientLayer()
        layer.type = .radial
        layer.colors = [UIColor.white.withAlphaComponent(0.26).cgColor, UIColor.white.withAlphaComponent(0.07).cgColor, UIColor.clear.cgColor]
        layer.locations = [0, 0.4, 1]
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 1)
        layer.bounds = CGRect(x: 0, y: 0, width: 190, height: 190)
        layer.opacity = 0
        return layer
    }()

    private let tick = UIImpactFeedbackGenerator(style: .rigid)
    private let thud = UIImpactFeedbackGenerator(style: .heavy)

    private static let tapTravel: CGFloat = 9
    private static let tapTime: TimeInterval = 0.24
    private static let doubleTapTime: TimeInterval = 0.32

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        clipsToBounds = true
        layer.addSublayer(bloom)
        addInteraction(UIPointerInteraction(delegate: self))
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered)))
        addScrolling(.discrete, action: #selector(wheeled))
        addScrolling(.continuous, action: #selector(trackpadScrolled))
        isAccessibilityElement = true
        accessibilityLabel = "Trackpad"
        accessibilityTraits = .allowsDirectInteraction
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used with storyboards") }

    private func addScrolling(_ type: UIScrollTypeMask, action: Selector) {
        let scrolling = UIPanGestureRecognizer(target: self, action: action)
        scrolling.allowedScrollTypesMask = type
        scrolling.allowedTouchTypes = []
        addGestureRecognizer(scrolling)
    }

    private var isDirect: Bool { coversPicture && session?.preferences.touchStyle == .direct }

    private func feel(_ generator: UIImpactFeedbackGenerator, _ strength: CGFloat = 0.7) {
        if session?.preferences.haptics == true { generator.impactOccurred(intensity: strength) }
    }

    private func light(at point: CGPoint?) {
        guard !coversPicture else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(point != nil)
        CATransaction.setAnimationDuration(0.6)
        if let point { bloom.position = point }
        bloom.opacity = point == nil ? 0 : 1
        CATransaction.commit()
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopGlide()
        if let mouse = touches.first(where: { isMouse($0) }) {
            pressMouse(mouse, secondary: event?.buttonMask.contains(.secondary) == true)
        }
        let touches = touches.filter { !isMouse($0) }
        // A drag belongs to the finger that began it. Others landing now are ignored until it lifts.
        guard !touches.isEmpty, mode != .dragging else { return }
        if fingers.isEmpty {
            mode = .undecided
            mostFingers = 0
            travel = 0
            beganAt = touches.first?.timestamp ?? 0
            tick.prepare()
        }
        for touch in touches {
            let point = touch.preciseLocation(in: self)
            fingers[touch] = Finger(start: point, last: point, lastTime: touch.timestamp)
        }
        mostFingers = max(mostFingers, fingers.count)
        light(at: touches.first?.location(in: self))

        if fingers.count == 1 {
            startHoldTimer()
        } else {
            holdTimer?.invalidate()
            if mode == .pointing { mode = .undecided }
            if fingers.count == 2 {
                pinchDistance = spread()
                startPinchDistance = pinchDistance
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let mouse = touches.first(where: { isMouse($0) }),
           let point = target?.displayPoint(for: mouse.preciseLocation(in: self), in: self) { session?.placePointer(at: point) }
        let touches = touches.filter { fingers[$0] != nil }
        guard !touches.isEmpty else { return }
        var total = CGVector.zero
        var elapsed: TimeInterval = 0
        for touch in touches {
            guard var finger = fingers[touch] else { continue }
            let point = touch.preciseLocation(in: self)
            total.dx += point.x - finger.last.x
            total.dy += point.y - finger.last.y
            elapsed = max(elapsed, touch.timestamp - finger.lastTime)
            finger.last = point
            finger.lastTime = touch.timestamp
            fingers[touch] = finger
        }
        light(at: touches.first?.location(in: self))
        let count = CGFloat(max(fingers.count, 1))
        let delta = CGVector(dx: total.dx / count, dy: total.dy / count)
        travel += hypot(delta.dx, delta.dy)
        elapsed = max(elapsed, 1.0 / 240)

        switch fingers.count {
        case 1: moveOne(delta, elapsed: elapsed)
        case 2: moveTwo(delta, elapsed: elapsed)
        case 3: moveThree()
        default: break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let mouse = touches.first(where: { isMouse($0) }) { releaseMouse(count: mouse.tapCount) }
        let touches = touches.filter { fingers[$0] != nil }
        guard !touches.isEmpty else { return }
        let lastPoint = touches.first?.location(in: self) ?? .zero
        touches.forEach { fingers[$0] = nil }
        guard fingers.isEmpty else { return }
        light(at: nil)
        holdTimer?.invalidate()

        let duration = (touches.first?.timestamp ?? 0) - beganAt
        switch mode {
        case .dragging:
            session?.release()
        case .scrolling:
            // Fingers that stopped before lifting meant to stop there.
            if CACurrentMediaTime() - lastScrollAt < 0.1 { startGlide() } else { velocity = .zero }
        case .undecided where duration < Self.tapTime && travel < Self.tapTravel:
            tapped(at: lastPoint, time: touches.first?.timestamp ?? 0)
        default: break
        }
        mode = .undecided
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if touches.isEmpty || touches.contains(where: { isMouse($0) }) { releaseMouse() }
        // iOS cancels a resting palm when the Pencil lands. That mustn't end what the Pencil is doing.
        guard touches.isEmpty || touches.contains(where: { fingers[$0] != nil }) else { return }
        holdTimer?.invalidate()
        if mode == .dragging { session?.release() }
        fingers = [:]
        light(at: nil)
        mode = .undecided
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            touchesCancelled([], with: nil)
            stopGlide()
        }
    }

    // MARK: - One finger

    private func moveOne(_ delta: CGVector, elapsed: TimeInterval) {
        // After lifting one of two fingers, the other shouldn't start moving the pointer.
        guard mostFingers == 1 || mode == .dragging else { return }
        if mode == .undecided {
            guard travel > 2.5 else { return }
            holdTimer?.invalidate()
            if let tap = lastTap, beganAt - tap.at < Self.doubleTapTime, let start = fingers.values.first?.start,
               hypot(start.x - tap.point.x, start.y - tap.point.y) < 40 {
                beginDrag(at: start)
            } else {
                mode = isDirect ? .scrolling : .pointing
            }
        }
        switch mode {
        case .scrolling:
            scroll(delta, elapsed: elapsed)
        case .dragging where isDirect:
            if let last = fingers.values.first?.last, let point = target?.displayPoint(for: last, in: self) { session?.placePointer(at: point) }
        case .pointing, .dragging:
            let gain = Self.gain(speed: hypot(delta.dx, delta.dy) / elapsed) * (session?.preferences.pointerSpeed ?? 1)
            session?.movePointer(by: CGVector(dx: delta.dx * gain, dy: delta.dy * gain))
        default: break
        }
    }

    /// Slow fingers get precision, fast fingers get distance.
    static func gain(speed: CGFloat) -> CGFloat {
        let t = min(max((speed - 40) / 1100, 0), 1)
        return 0.85 + 3.1 * t * t * (3 - 2 * t)
    }

    private func startHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.mode == .undecided, self.fingers.count == 1, let finger = self.fingers.values.first else { return }
                self.beginDrag(at: finger.start)
            }
        }
    }

    private func beginDrag(at point: CGPoint) {
        if isDirect {
            // Beside the picture there is nothing under the finger to drag.
            guard let displayPoint = target?.displayPoint(for: point, in: self) else {
                mode = .ignoring
                return
            }
            session?.placePointer(at: displayPoint)
        }
        mode = .dragging
        session?.press()
        feel(thud, 0.9)
    }

    private func tapped(at point: CGPoint, time: TimeInterval) {
        if isDirect {
            guard let displayPoint = target?.displayPoint(for: point, in: self) else { return }
            session?.placePointer(at: displayPoint)
        }
        feel(tick)
        switch mostFingers {
        case 1:
            var count = 1
            if let lastTap, time - lastTap.at < Self.doubleTapTime, hypot(point.x - lastTap.point.x, point.y - lastTap.point.y) < 40 {
                count = min(lastTap.count + 1, 3)
            }
            lastTap = (time, point, count)
            session?.click(.left, count: count)
        case 2: session?.click(.right)
        default: break
        }
    }

    // MARK: - Two fingers

    private func moveTwo(_ delta: CGVector, elapsed: TimeInterval) {
        let distance = spread()
        if mode == .undecided {
            if abs(distance - startPinchDistance) > 14, abs(distance - startPinchDistance) > travel {
                mode = .zooming
                pinchDistance = distance
            } else if travel > 4 {
                mode = .scrolling
            }
        }
        switch mode {
        case .zooming where pinchDistance > 0:
            target?.zoom(by: distance / pinchDistance)
            pinchDistance = distance
        case .scrolling:
            scroll(delta, elapsed: elapsed)
        default: break
        }
    }

    private func spread() -> CGFloat {
        let points = fingers.values.map(\.last)
        guard points.count >= 2 else { return 0 }
        return hypot(points[0].x - points[1].x, points[0].y - points[1].y)
    }

    private func scroll(_ delta: CGVector, elapsed: TimeInterval) {
        let scale: CGFloat = 1.7
        let step = CGVector(dx: delta.dx * scale, dy: delta.dy * scale)
        session?.scroll(by: step)
        lastScrollAt = CACurrentMediaTime()
        let speed = CGVector(dx: step.dx / elapsed, dy: step.dy / elapsed)
        velocity = CGVector(dx: velocity.dx * 0.6 + speed.dx * 0.4, dy: velocity.dy * 0.6 + speed.dy * 0.4)
    }

    private func startGlide() {
        glide?.invalidate()
        glide = nil
        guard hypot(velocity.dx, velocity.dy) > 120 else {
            velocity = .zero
            return
        }
        let link = CADisplayLink(target: self, selector: #selector(glideStep))
        link.add(to: .main, forMode: .common)
        glide = link
    }

    @objc private func glideStep(_ link: CADisplayLink) {
        let elapsed = link.targetTimestamp - link.timestamp
        session?.scroll(by: CGVector(dx: velocity.dx * elapsed, dy: velocity.dy * elapsed))
        let decay = pow(0.045, elapsed)
        velocity = CGVector(dx: velocity.dx * decay, dy: velocity.dy * decay)
        if hypot(velocity.dx, velocity.dy) < 12 { stopGlide() }
    }

    private func stopGlide() {
        glide?.invalidate()
        glide = nil
        velocity = .zero
    }

    // MARK: - Three fingers

    private func moveThree() {
        guard mode != .ignoring else { return }
        mode = .swiping
        let moves = fingers.values.map { CGVector(dx: $0.last.x - $0.start.x, dy: $0.last.y - $0.start.y) }
        let dx = moves.map(\.dx).reduce(0, +) / 3, dy = moves.map(\.dy).reduce(0, +) / 3
        guard max(abs(dx), abs(dy)) > 36 else { return }
        mode = .ignoring
        feel(tick, 0.9)
        if abs(dx) > abs(dy) {
            // Pushing left brings in the space on the right, as on a Mac.
            session?.gesture(dx < 0 ? "space_right" : "space_left")
        } else {
            session?.gesture(dy < 0 ? "mission_control" : "app_expose")
        }
    }

    // MARK: - Mouse, trackpad and Pencil on an iPad

    /// A Pencil on the picture points exactly, like a mouse. Elsewhere it is one more finger.
    private func isMouse(_ touch: UITouch) -> Bool {
        touch.type == .indirectPointer || (touch.type == .pencil && coversPicture)
    }

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        guard coversPicture, recognizer.state == .changed || recognizer.state == .began,
              let point = target?.displayPoint(for: recognizer.location(in: self), in: self) else { return }
        session?.placePointer(at: point)
    }

    @objc private func wheeled(_ recognizer: UIPanGestureRecognizer) {
        let move = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        session?.scroll(by: CGVector(dx: move.x * 1.7, dy: move.y * 1.7))
    }

    /// iOS sends a trackpad's scrolling without the coasting that follows it.
    @objc private func trackpadScrolled(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began { stopGlide() }
        wheeled(recognizer)
        guard recognizer.state == .ended else { return }
        let speed = recognizer.velocity(in: self)
        velocity = CGVector(dx: speed.x * 1.7, dy: speed.y * 1.7)
        startGlide()
    }

    private func pressMouse(_ touch: UITouch, secondary: Bool) {
        releaseMouse()
        if let point = target?.displayPoint(for: touch.preciseLocation(in: self), in: self) {
            session?.placePointer(at: point)
        } else if coversPicture {
            return
        }
        let button: MacSession.MouseButton = secondary ? .right : .left
        mouseButton = button
        session?.press(button, count: min(max(touch.tapCount, 1), 3))
    }

    private func releaseMouse(count: Int = 1) {
        if let mouseButton { session?.release(mouseButton, count: min(max(count, 1), 3)) }
        mouseButton = nil
    }

    /// The Mac's own pointer is drawn in the picture, so the iPad's would be a second one.
    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        coversPicture ? .hidden() : nil
    }
}

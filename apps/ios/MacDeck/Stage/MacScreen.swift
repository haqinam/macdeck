import AVFoundation
import SwiftUI
import UIKit

/// The Mac's picture, with the pointer drawn on top.
struct MacScreen: UIViewRepresentable {
    let session: MacSession
    let controller: ScreenController
    /// Fills the width in a space too short for the whole picture, and follows the pointer up and down it.
    var fillsWidth = false

    func makeUIView(context: Context) -> MacScreenView {
        let view = MacScreenView(video: session.video.layer)
        controller.view = view
        session.onPointer = { [weak view] in view?.pointer = $0 }
        view.pointer = session.pointer.position
        return view
    }

    func updateUIView(_ view: MacScreenView, context: Context) {
        view.pictureSize = session.pictureSize
        view.fillsWidth = fillsWidth
        view.pointerSize = session.state?.activeDisplay?.pointSize
        view.pointerImage = session.pointerImage
    }
}

/// Lets touch surfaces elsewhere on screen zoom and hit-test the picture.
@MainActor @Observable
final class ScreenController: TouchPadTarget {
    @ObservationIgnored weak var view: MacScreenView?
    private(set) var isZoomed = false

    func zoom(by factor: CGFloat) {
        guard let view else { return }
        view.zoom = min(max(view.zoom * factor, 1), 6)
        let zoomed = view.zoom > 1.02
        if zoomed != isZoomed { isZoomed = zoomed }
    }

    func resetZoom() {
        view?.animateZoom(to: 1)
        isZoomed = false
    }

    func displayPoint(for point: CGPoint, in source: UIView) -> CGPoint? {
        guard let view else { return nil }
        let frame = view.pictureFrame
        let local = view.convert(point, from: source)
        guard frame.width > 0, frame.contains(local) else { return nil }
        return CGPoint(x: (local.x - frame.minX) / frame.width, y: (local.y - frame.minY) / frame.height)
    }
}

final class MacScreenView: UIView {
    var pictureSize = CGSize(width: 16, height: 10) { didSet { if pictureSize != oldValue { setNeedsLayout() } } }
    /// The Mac display's size in points, which sets how big its pointer is drawn.
    var pointerSize: CGSize? { didSet { if pointerSize != oldValue { setNeedsLayout() } } }
    var fillsWidth = false { didSet { if fillsWidth != oldValue { setNeedsLayout() } } }
    var pointer = CGPoint(x: 0.5, y: 0.5) { didSet { place() } }
    var zoom: CGFloat = 1 { didSet { place() } }
    var pointerImage: MacSession.PointerImage? {
        didSet {
            guard pointerImage != oldValue, let pointerImage else { return }
            withoutAnimation { cursor.contents = pointerImage.image.cgImage }
            place()
        }
    }

    private(set) var pictureFrame = CGRect.zero
    private let video: AVSampleBufferDisplayLayer
    private let cursor = CALayer()
    /// The normalized point of the picture at the middle of the view while zoomed.
    private var focus = CGPoint(x: 0.5, y: 0.5)

    init(video: AVSampleBufferDisplayLayer) {
        self.video = video
        super.init(frame: .zero)
        clipsToBounds = true
        isUserInteractionEnabled = false
        layer.addSublayer(video)
        layer.addSublayer(cursor)
        cursor.contentsGravity = .resize
        cursor.shadowOpacity = 0.35
        cursor.shadowRadius = 2
        cursor.shadowOffset = CGSize(width: 0, height: 1)
        isAccessibilityElement = true
        accessibilityLabel = "Your Mac's screen"
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used with storyboards") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A fold animates this view's frame. Give the picture the same curve so they move as one.
        if let animation = layer.animation(forKey: "bounds.size") ?? layer.animation(forKey: "position") {
            CATransaction.begin()
            CATransaction.setAnimationDuration(animation.duration)
            CATransaction.setAnimationTimingFunction(animation.timingFunction ?? CAMediaTimingFunction(name: .easeOut))
            positionLayers()
            CATransaction.commit()
        } else {
            place()
        }
    }

    func animateZoom(to value: CGFloat) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1))
        isAnimatingZoom = true
        zoom = value
        isAnimatingZoom = false
        CATransaction.commit()
    }

    private var isAnimatingZoom = false

    private func place() {
        if isAnimatingZoom { positionLayers() } else { withoutAnimation { positionLayers() } }
    }

    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    private func positionLayers() {
        guard bounds.width > 0, bounds.height > 0, pictureSize.width > 0, pictureSize.height > 0 else { return }
        let fit = min(bounds.width / pictureSize.width, bounds.height / pictureSize.height)
        let magnification = max(zoom, fillsWidth ? bounds.width / (pictureSize.width * fit) : 1)
        let size = CGSize(width: pictureSize.width * fit * magnification, height: pictureSize.height * fit * magnification)
        followPointer(in: size)
        pictureFrame = CGRect(
            x: Self.origin(length: size.width, space: bounds.width, focus: focus.x),
            y: Self.origin(length: size.height, space: bounds.height, focus: focus.y),
            width: size.width, height: size.height
        )
        video.frame = pictureFrame

        guard let image = pointerImage else { return }
        let scale = max(size.width / max(pointerSize?.width ?? 1512, 1), 0.62)
        let cursorSize = CGSize(width: image.image.size.width * scale, height: image.image.size.height * scale)
        cursor.frame = CGRect(
            x: pictureFrame.minX + pointer.x * size.width - image.hotSpot.x * scale,
            y: pictureFrame.minY + pointer.y * size.height - image.hotSpot.y * scale,
            width: cursorSize.width, height: cursorSize.height
        )
    }

    /// While zoomed, the view holds still until the pointer nears an edge, then moves with it.
    private func followPointer(in size: CGSize) {
        guard size.width > bounds.width + 1 || size.height > bounds.height + 1 else {
            focus = CGPoint(x: 0.5, y: 0.5)
            return
        }
        func follow(_ focus: CGFloat, _ pointer: CGFloat, _ length: CGFloat, _ space: CGFloat) -> CGFloat {
            let reach = space / length / 2
            guard reach < 0.5 else { return 0.5 }
            let slack = reach * 0.62
            return min(max(min(max(focus, pointer - slack), pointer + slack), reach), 1 - reach)
        }
        focus = CGPoint(
            x: follow(focus.x, pointer.x, size.width, bounds.width),
            y: follow(focus.y, pointer.y, size.height, bounds.height)
        )
    }

    private static func origin(length: CGFloat, space: CGFloat, focus: CGFloat) -> CGFloat {
        length <= space ? (space - length) / 2 : space / 2 - focus * length
    }
}

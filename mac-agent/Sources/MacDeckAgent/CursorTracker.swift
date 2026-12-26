import AppKit

/// Publishes the Mac's current pointer image so clients can draw the pointer themselves.
///
/// A pointer drawn on the phone moves with the finger, with no wait for the video round trip.
final class CursorTracker {
    var onImage: (([String: Any]) -> Void)?
    @Guarded private(set) var lastMessage: [String: Any]?
    private var timer: Timer?
    private var lastTIFF: Data?

    func start() {
        DispatchQueue.main.async { [self] in
            guard self.timer == nil else { return }
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.sample() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            self.sample()
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.timer?.invalidate()
            self.timer = nil
            self.lastTIFF = nil
        }
    }

    private func sample() {
        // Without a system pointer to copy, clients still need something to draw.
        guard let cursor = NSCursor.currentSystem ?? (lastMessage == nil ? NSCursor.arrow : nil),
              let tiff = cursor.image.tiffRepresentation,
              tiff != lastTIFF else { return }
        lastTIFF = tiff
        let reps = NSBitmapImageRep.imageReps(with: tiff).compactMap { $0 as? NSBitmapImageRep }
        guard let sharpest = reps.max(by: { $0.pixelsWide < $1.pixelsWide }),
              let png = sharpest.representation(using: .png, properties: [:]) else { return }
        let message: [String: Any] = [
            "t": "cursor.image",
            "png": png.base64EncodedString(),
            "w": cursor.image.size.width,
            "h": cursor.image.size.height,
            "hx": cursor.hotSpot.x,
            "hy": cursor.hotSpot.y
        ]
        lastMessage = message
        onImage?(message)
    }
}

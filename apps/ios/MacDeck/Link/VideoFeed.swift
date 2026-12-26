import AVFoundation
import UIKit

/// Carries video from the socket's queue straight to the display layer, without crossing the main thread.
final class VideoFeed: @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()

    /// Called on the main queue when the picture's pixel size changes.
    var onSizeChange: ((CGSize) -> Void)?

    private let renderer: AVSampleBufferVideoRenderer
    // Used on the socket's queue only.
    private var assembler = VideoAssembler()
    private var size = CGSize.zero
    private var showsStill = false
    private var requestKeyframe: (() -> Void)?
    private var isWaiting = false
    private var waitNumber = 0

    init() {
        renderer = layer.sampleBufferRenderer
        layer.videoGravity = .resize
        layer.preventsDisplaySleepDuringVideoPlayback = false
    }

    /// Call on the socket's queue when a connection opens. The Mac starts every connection with a keyframe.
    func begin(requestKeyframe: @escaping () -> Void) {
        self.requestKeyframe = requestKeyframe
        startWaiting()
    }

    private func startWaiting() {
        isWaiting = true
        waitNumber += 1
        remind(after: 3, number: waitNumber)
    }

    /// Asks again if no keyframe has come. Each wait is longer, because on a slow link one may still be arriving.
    private func remind(after delay: TimeInterval, number: Int) {
        MacSocket.queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isWaiting, self.waitNumber == number else { return }
            self.requestKeyframe?()
            self.remind(after: min(delay * 2, 30), number: number)
        }
    }

    private func needKeyframe() {
        guard !isWaiting else { return }
        requestKeyframe?()
        startWaiting()
    }

    func receive(_ packet: MediaPacket) {
        let newSize = CGSize(width: packet.width, height: packet.height)
        if newSize != size {
            size = newSize
            DispatchQueue.main.async { self.onSizeChange?(newSize) }
        }
        switch packet.kind {
        case .h264, .hevc: receiveVideo(packet)
        case .jpeg: receiveJPEG(packet)
        case .audio: break
        }
    }

    private func receiveVideo(_ packet: MediaPacket) {
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
            if !packet.isKeyframe { needKeyframe() }
        }
        // Frames between a flush and the next keyframe build on a picture the decoder no longer has.
        guard packet.isKeyframe || !isWaiting else { return }
        guard let sample = assembler.sampleBuffer(from: packet.payload, isHEVC: packet.kind == .hevc) else {
            needKeyframe()
            return
        }
        isWaiting = false
        renderer.enqueue(sample)
        if showsStill {
            showsStill = false
            setStill(nil)
        }
    }

    /// The Mac falls back to JPEG when it has no video encoder.
    private func receiveJPEG(_ packet: MediaPacket) {
        guard let image = UIImage(data: packet.payload)?.preparingForDisplay()?.cgImage else { return }
        isWaiting = false
        showsStill = true
        setStill(image)
    }

    private func setStill(_ image: CGImage?) {
        DispatchQueue.main.async {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.layer.contents = image
            CATransaction.commit()
        }
    }
}

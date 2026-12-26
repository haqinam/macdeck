import AVFoundation
import UIKit

/// Carries video from the socket's queue straight to the display layer, without crossing the main thread.
final class VideoFeed: @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()

    /// Called on the main queue when the picture's pixel size changes.
    var onSizeChange: ((CGSize) -> Void)?
    /// Called on the socket's queue when decoding can't continue without a fresh keyframe.
    var onNeedsKeyframe: (() -> Void)?

    private let renderer: AVSampleBufferVideoRenderer
    // Used on the socket's queue only.
    private var assembler = H264Assembler()
    private var size = CGSize.zero
    private var showsStill = false

    init() {
        renderer = layer.sampleBufferRenderer
        layer.videoGravity = .resize
        layer.preventsDisplaySleepDuringVideoPlayback = false
    }

    func receive(_ packet: MediaPacket) {
        let newSize = CGSize(width: packet.width, height: packet.height)
        if newSize != size {
            size = newSize
            DispatchQueue.main.async { self.onSizeChange?(newSize) }
        }
        switch packet.kind {
        case .h264: receiveH264(packet)
        case .jpeg: receiveJPEG(packet)
        case .audio: break
        }
    }

    private func receiveH264(_ packet: MediaPacket) {
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
            if !packet.isKeyframe {
                onNeedsKeyframe?()
                return
            }
        }
        guard let sample = assembler.sampleBuffer(from: packet.payload) else {
            onNeedsKeyframe?()
            return
        }
        renderer.enqueue(sample)
        if showsStill {
            showsStill = false
            setStill(nil)
        }
    }

    /// The Mac falls back to JPEG when it has no video encoder.
    private func receiveJPEG(_ packet: MediaPacket) {
        guard let image = UIImage(data: packet.payload)?.preparingForDisplay()?.cgImage else { return }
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

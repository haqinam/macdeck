import AVFoundation

/// Plays the Mac's sound: 48 kHz stereo, 16-bit little-endian samples.
final class AudioFeed: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    private let queue = DispatchQueue(label: "macdeck.audio")
    private var queuedBuffers = 0
    private var isRunning = false

    func setEnabled(_ enabled: Bool) {
        queue.async {
            guard enabled != self.isRunning else { return }
            if enabled {
                try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
                try? AVAudioSession.sharedInstance().setActive(true)
                if self.player.engine == nil {
                    self.engine.attach(self.player)
                    self.engine.connect(self.player, to: self.engine.mainMixerNode, format: self.format)
                }
                guard (try? self.engine.start()) != nil else { return }
                self.player.play()
            } else {
                self.player.stop()
                self.engine.stop()
                self.queuedBuffers = 0
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
            self.isRunning = enabled
        }
    }

    func receive(_ payload: Data) {
        queue.async {
            // About a quarter second waiting means the link hiccuped. Skip ahead instead of lagging the picture.
            guard self.isRunning, self.engine.isRunning, self.queuedBuffers < 12 else { return }
            let frames = payload.count / 4
            guard frames > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: self.format, frameCapacity: AVAudioFrameCount(frames)),
                  let channels = buffer.floatChannelData else { return }
            buffer.frameLength = AVAudioFrameCount(frames)
            payload.withUnsafeBytes { raw in
                for frame in 0..<frames {
                    for channel in 0..<2 {
                        let sample = raw.loadUnaligned(fromByteOffset: (frame * 2 + channel) * 2, as: Int16.self)
                        channels[channel][frame] = Float(Int16(littleEndian: sample)) / 32_768
                    }
                }
            }
            self.queuedBuffers += 1
            self.player.scheduleBuffer(buffer) {
                self.queue.async { self.queuedBuffers = max(0, self.queuedBuffers - 1) }
            }
        }
    }
}

import AVFoundation

/// Plays the Mac's sound: 48 kHz stereo, 16-bit little-endian samples.
final class AudioFeed: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    private let queue = DispatchQueue(label: "macdeck.audio")
    private var queuedBuffers = 0
    private var isWanted = false
    private var isCatchingUp = false
    private var lastStart: TimeInterval = 0

    func setEnabled(_ enabled: Bool) {
        queue.async {
            guard enabled != self.isWanted else { return }
            self.isWanted = enabled
            if enabled {
                self.start()
            } else {
                self.player.stop()
                self.engine.stop()
                self.queuedBuffers = 0
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func start() {
        lastStart = ProcessInfo.processInfo.systemUptime
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        if player.engine == nil {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        player.stop()
        queuedBuffers = 0
        isCatchingUp = false
        guard (try? engine.start()) != nil else { return }
        player.play()
    }

    func receive(_ payload: Data) {
        queue.async {
            guard self.isWanted else { return }
            // A phone call or unplugged headphones stop the engine. Sound still arriving is the cue to try again.
            if !self.engine.isRunning || !self.player.isPlaying {
                guard ProcessInfo.processInfo.systemUptime - self.lastStart > 1 else { return }
                self.start()
                guard self.engine.isRunning, self.player.isPlaying else { return }
            }
            // About a quarter second waiting means the link hiccuped. Let it drain, or the sound stays behind the picture.
            if self.queuedBuffers >= 12 { self.isCatchingUp = true }
            if self.isCatchingUp {
                guard self.queuedBuffers <= 3 else { return }
                self.isCatchingUp = false
            }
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

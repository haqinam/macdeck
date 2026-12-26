import Foundation
import ScreenCaptureKit
import VideoToolbox
import CoreMedia
import CoreImage
import CoreVideo
import ImageIO
import AppKit

final class ScreenStreamer: NSObject, SCStreamOutput, SCStreamDelegate {
    private let captureQueue = DispatchQueue(label: "com.macdeck.capture", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let stateLock = NSLock()

    private var stream: SCStream?
    private var compressionSession: VTCompressionSession?
    private var isRunning = false
    private var shouldRun = false
    private var isRestarting = false
    private var config = StreamConfig()
    private var seq: UInt32 = 0
    private var encodedWidth: Int = 1920
    private var encodedHeight: Int = 1200
    private var lastJpegPacketValue: Data?
    private var forceNextKeyFrame = false

    var onPacket: ((Data, FramePacketType, UInt32) -> Void)?
    var onError: ((String) -> Void)?
    var onDisplaysChanged: ((Int) -> Void)?

    var lastJpegPacket: Data? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return lastJpegPacketValue
    }

    func requestKeyFrame() {
        stateLock.lock()
        forceNextKeyFrame = true
        stateLock.unlock()
    }

    override init() {
        super.init()
        setupDisplayObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func setupDisplayObservers() {
        // React immediately when Mac lid closes (clamshell), external monitor connects/disconnects, or resolution changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenTopologyChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleScreenTopologyChange),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleScreenTopologyChange),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func handleScreenTopologyChange() {
        guard shouldRun else { return }
        scheduleRestart(delaySeconds: 0.45)
    }

    private func scheduleRestart(delaySeconds: Double) {
        stateLock.lock()
        if isRestarting {
            stateLock.unlock()
            return
        }
        isRestarting = true
        stateLock.unlock()

        Task {
            try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            await stopInternal(keepDesired: true)
            stateLock.lock()
            let want = shouldRun
            isRestarting = false
            stateLock.unlock()
            if want {
                await start()
            }
        }
    }

    func updateConfig(_ newConfig: StreamConfig) {
        let needsRestart = !isRunning
            || newConfig.displayIndex != config.displayIndex
            || newConfig.scale != config.scale
            || newConfig.fps != config.fps
            || newConfig.audio != config.audio
            || newConfig.codec != config.codec
        self.config = newConfig
        if needsRestart && shouldRun {
            scheduleRestart(delaySeconds: 0.05)
        }
    }

    func start() async {
        stateLock.lock()
        shouldRun = true
        let alreadyRunning = isRunning
        stateLock.unlock()
        guard !alreadyRunning else { return }

        guard CGPreflightScreenCaptureAccess() else {
            onError?("Screen Recording permission needed on Mac: enable MacDeck in System Settings → Privacy & Security → Screen Recording, then Quit & Reopen MacDeck.")
            return
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard !content.displays.isEmpty else {
                onError?("No active Mac displays found (waiting for display)...")
                scheduleRestart(delaySeconds: 1.5)
                return
            }

            let clampedIdx = max(0, min(config.displayIndex, content.displays.count - 1))
            if clampedIdx != config.displayIndex {
                config.displayIndex = clampedIdx
            }
            onDisplaysChanged?(clampedIdx)

            let display = content.displays[clampedIdx]
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let scConfig = SCStreamConfiguration()

            let scale = max(0.5, min(2.0, config.scale))
            var rawW = Double(display.width) * scale
            var rawH = Double(display.height) * scale
            // Cap max dimension at 2560px to keep H.264 encoding & decode sub-10ms while staying razor-sharp Retina
            let maxEdge = 2560.0
            if max(rawW, rawH) > maxEdge {
                let ratio = maxEdge / max(rawW, rawH)
                rawW *= ratio
                rawH *= ratio
            }
            let targetW = max(640, Int(rawW.rounded()) & ~1)
            let targetH = max(360, Int(rawH.rounded()) & ~1)
            self.encodedWidth = targetW
            self.encodedHeight = targetH

            scConfig.width = targetW
            scConfig.height = targetH
            scConfig.scalesToFit = true
            scConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(5, min(60, config.fps))))
            scConfig.showsCursor = true
            scConfig.pixelFormat = kCVPixelFormatType_32BGRA
            scConfig.queueDepth = 4
            scConfig.capturesAudio = config.audio
            scConfig.sampleRate = 48000
            scConfig.channelCount = 2

            if config.codec == "h264" {
                setupH264Encoder(width: targetW, height: targetH, fps: config.fps)
            } else {
                teardownH264Encoder()
            }

            let scStream = SCStream(filter: filter, configuration: scConfig, delegate: self)
            try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
            if config.audio {
                try scStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: captureQueue)
            }
            try await scStream.startCapture()
            self.stream = scStream
            stateLock.lock()
            self.isRunning = true
            self.forceNextKeyFrame = true
            stateLock.unlock()
        } catch {
            let msg = "ScreenCaptureKit restarting: \(error.localizedDescription)"
            print("[MacDeck] \(msg)")
            stateLock.lock()
            self.isRunning = false
            let want = self.shouldRun
            stateLock.unlock()
            if want {
                scheduleRestart(delaySeconds: 1.5)
            }
        }
    }

    func stop() async {
        await stopInternal(keepDesired: false)
    }

    private func stopInternal(keepDesired: Bool) async {
        stateLock.lock()
        if !keepDesired {
            shouldRun = false
        }
        let wasRunning = isRunning
        isRunning = false
        let currentStream = stream
        stream = nil
        stateLock.unlock()

        if wasRunning, let s = currentStream {
            try? await s.stopCapture()
        }
        teardownH264Encoder()
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferIsValid(sampleBuffer) else { return }
        switch type {
        case .screen:
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            if config.codec == "h264", let session = compressionSession {
                stateLock.lock()
                let forceKey = forceNextKeyFrame
                forceNextKeyFrame = false
                stateLock.unlock()
                let frameProps: CFDictionary? = forceKey
                    ? ([kVTEncodeFrameOptionKey_ForceKeyFrame as String: true] as CFDictionary)
                    : nil
                VTCompressionSessionEncodeFrame(session, imageBuffer: pixelBuffer, presentationTimeStamp: pts, duration: .invalid, frameProperties: frameProps, sourceFrameRefcon: nil, infoFlagsOut: nil)
            } else {
                encodeJPEG(pixelBuffer: pixelBuffer)
            }
        case .audio:
            encodeAudio(sampleBuffer: sampleBuffer)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("[MacDeck] SCStream stopped: \(error.localizedDescription)")
        stateLock.lock()
        isRunning = false
        let want = shouldRun
        stateLock.unlock()
        if want {
            scheduleRestart(delaySeconds: 1.0)
        }
    }

    // MARK: - Adaptive GPU JPEG Path

    private func encodeJPEG(pixelBuffer: CVPixelBuffer) {
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let qualityFloat = CGFloat(max(30, min(95, config.quality))) / 100.0
        let displayId = UInt16(max(0, config.displayIndex))

        autoreleasepool {
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let jpeg = self.ciContext.jpegRepresentation(
                of: ciImage,
                colorSpace: colorSpace,
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): qualityFloat]
            ) else { return }

            self.seq &+= 1
            let ts = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
            let header = FrameHeader(
                type: .jpeg,
                flags: 0x03,
                displayId: displayId,
                width: UInt16(clamping: w),
                height: UInt16(clamping: h),
                seq: self.seq,
                timestampMs: ts
            )
            let packet = header.encode(with: jpeg)
            self.stateLock.lock()
            self.lastJpegPacketValue = packet
            self.stateLock.unlock()
            self.onPacket?(packet, .jpeg, self.seq)
        }
    }

    // MARK: - Hardware VideoToolbox H.264 Path (WebCodecs Annex-B)

    private func setupH264Encoder(width: Int, height: Int, fps: Int) {
        teardownH264Encoder()
        var session: VTCompressionSession?
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: h264OutputCallback,
            refcon: refcon,
            compressionSessionOut: &session
        )
        guard status == noErr, let s = session else { return }
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Main_AutoLevel)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxFrameDelayCount, value: NSNumber(value: 1))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: fps))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: max(30, fps * 2)))
        let bitrate = max(3_500_000, min(18_000_000, config.quality * 140_000))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitrate))
        VTCompressionSessionPrepareToEncodeFrames(s)
        compressionSession = s
    }

    private func teardownH264Encoder() {
        if let s = compressionSession {
            VTCompressionSessionInvalidate(s)
            compressionSession = nil
        }
    }

    fileprivate func handleEncodedH264(sampleBuffer: CMSampleBuffer) {
        guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]]
        let isKeyframe = !(attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)

        let startCode: [UInt8] = [0x00, 0x00, 0x00, 0x01]
        var annexB = Data()

        if isKeyframe, let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer) {
            var psCount = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(formatDesc, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil, parameterSetCountOut: &psCount, nalUnitHeaderLengthOut: nil)
            for idx in 0..<psCount {
                var ptr: UnsafePointer<UInt8>?
                var size = 0
                if CMVideoFormatDescriptionGetH264ParameterSetAtIndex(formatDesc, parameterSetIndex: idx, parameterSetPointerOut: &ptr, parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil) == noErr,
                   let p = ptr {
                    annexB.append(contentsOf: startCode)
                    annexB.append(p, count: size)
                }
            }
        }

        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &totalLength, dataPointerOut: &dataPointer) == noErr,
              let basePtr = dataPointer else { return }

        var offset = 0
        while offset + 4 <= totalLength {
            var naluLenBE: UInt32 = 0
            memcpy(&naluLenBE, basePtr.advanced(by: offset), 4)
            let naluLen = Int(UInt32(bigEndian: naluLenBE))
            offset += 4
            guard offset + naluLen <= totalLength else { break }
            annexB.append(contentsOf: startCode)
            basePtr.advanced(by: offset).withMemoryRebound(to: UInt8.self, capacity: naluLen) { u8 in
                annexB.append(u8, count: naluLen)
            }
            offset += naluLen
        }

        seq &+= 1
        let ts = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
        let header = FrameHeader(
            type: .h264,
            flags: isKeyframe ? 0x03 : 0x02,
            displayId: UInt16(max(0, config.displayIndex)),
            width: UInt16(clamping: encodedWidth),
            height: UInt16(clamping: encodedHeight),
            seq: seq,
            timestampMs: ts
        )
        onPacket?(header.encode(with: annexB), .h264, seq)
    }

    // MARK: - System Audio (PCM Int16 Stereo 48kHz)

    private func encodeAudio(sampleBuffer: CMSampleBuffer) {
        guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var length = 0
        var ptr: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &ptr) == noErr,
              let raw = ptr, length >= 4 else { return }

        let floatCount = length / MemoryLayout<Float32>.size
        var pcm = Data(capacity: floatCount * 2)
        raw.withMemoryRebound(to: Float32.self, capacity: floatCount) { floats in
            for i in 0..<floatCount {
                let clamped = max(-1.0, min(1.0, floats[i]))
                var sample = Int16(clamped * 32767.0).littleEndian
                withUnsafeBytes(of: &sample) { pcm.append(contentsOf: $0) }
            }
        }

        let ts = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
        let header = FrameHeader(
            type: .pcmAudio,
            flags: 0x00,
            displayId: 0,
            width: 48000,
            height: 2,
            seq: seq,
            timestampMs: ts
        )
        onPacket?(header.encode(with: pcm), .pcmAudio, seq)
    }
}

private let h264OutputCallback: VTCompressionOutputCallback = { refcon, _, status, _, sampleBuffer in
    guard status == noErr, let refcon = refcon, let sb = sampleBuffer else { return }
    let streamer = Unmanaged<ScreenStreamer>.fromOpaque(refcon).takeUnretainedValue()
    streamer.handleEncodedH264(sampleBuffer: sb)
}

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
    private let encodeQueue = DispatchQueue(label: "com.macdeck.encode", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var stream: SCStream?
    private var compressionSession: VTCompressionSession?
    private var isRunning = false
    private var config = StreamConfig()
    private var seq: UInt32 = 0
    private var encodedWidth: Int = 1280
    private var encodedHeight: Int = 720

    var onPacket: ((Data, FramePacketType, UInt32) -> Void)?
    var onError: ((String) -> Void)?

    func updateConfig(_ newConfig: StreamConfig) {
        let needsRestart = !isRunning
            || newConfig.displayIndex != config.displayIndex
            || newConfig.scale != config.scale
            || newConfig.fps != config.fps
            || newConfig.audio != config.audio
            || newConfig.codec != config.codec
        self.config = newConfig
        if needsRestart && isRunning {
            Task {
                await stop()
                await start()
            }
        } else if !isRunning {
            Task { await start() }
        }
    }

    func start() async {
        guard !isRunning else { return }
        guard CGPreflightScreenCaptureAccess() else {
            onError?("Screen Recording permission needed on Mac: enable MacDeck in System Settings → Privacy & Security → Screen Recording, then Quit & Reopen MacDeck.")
            return
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard !content.displays.isEmpty else {
                onError?("No active Mac displays found to stream.")
                return
            }
            let idx = max(0, min(config.displayIndex, content.displays.count - 1))
            let display = content.displays[idx]

            let filter = SCContentFilter(display: display, excludingWindows: [])
            let scConfig = SCStreamConfiguration()

            let scale = max(0.35, min(1.5, config.scale))
            // Keep dimensions even for H.264 encoder compatibility
            let targetW = max(320, Int((Double(display.width) * scale).rounded()) & ~1)
            let targetH = max(240, Int((Double(display.height) * scale).rounded()) & ~1)
            self.encodedWidth = targetW
            self.encodedHeight = targetH

            scConfig.width = targetW
            scConfig.height = targetH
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
            self.isRunning = true
        } catch {
            let msg = "ScreenCaptureKit failed: \(error.localizedDescription)"
            print("[MacDeck] \(msg)")
            onError?(msg)
            self.isRunning = false
        }
    }

    func stop() async {
        guard isRunning else { return }
        isRunning = false
        if let s = stream {
            try? await s.stopCapture()
        }
        stream = nil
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
                VTCompressionSessionEncodeFrame(session, imageBuffer: pixelBuffer, presentationTimeStamp: pts, duration: .invalid, frameProperties: nil, sourceFrameRefcon: nil, infoFlagsOut: nil)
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
        let msg = "Stream stopped: \(error.localizedDescription)"
        print("[MacDeck] \(msg)")
        onError?(msg)
        isRunning = false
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
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Baseline_AutoLevel)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: fps))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: fps * 2))
        let bitrate = max(1_500_000, min(12_000_000, config.quality * 90_000))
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

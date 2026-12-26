import Foundation
import ScreenCaptureKit
import VideoToolbox
import CoreMedia
import CoreImage
import CoreVideo
import ImageIO
import AppKit
import CoreAudio

final class ScreenStreamer: NSObject, SCStreamOutput, SCStreamDelegate {
    private let captureQueue = DispatchQueue(label: "com.macdeck.capture", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let stateLock = NSLock()

    // Capture is started and stopped by one loop, `reconcile`. These say what it should achieve
    // and how far it is. All of them are guarded by stateLock.
    private var isWanted = false
    private var isStale = false
    private var isRunning = false
    private var isReconciling = false
    private var nextDelay: TimeInterval = 0
    private var stream: SCStream?
    private var lastProblem: String?

    private var seq: UInt32 = 0
    private var forceNextKeyFrame = false
    @Guarded private var config = StreamConfig()

    // Used on captureQueue only.
    private var compressionSession: VTCompressionSession?
    private var captureStartedAt: TimeInterval = 0
    private var lastForcedKeyAt: TimeInterval = 0
    private var lastRebuildAt: TimeInterval = 0
    private var latestFrame: CVPixelBuffer?
    private var latestIsUnsent = false
    private var lastEncodeAt: TimeInterval = 0
    private var refinementsLeft = 0
    private var housekeeping: DispatchSourceTimer?
    private var bitrate = BitrateController(ceiling: 12_000_000)

    private var lastGlow: [Int] = []
    private var lastGlowAt: TimeInterval = 0

    /// Average screen colors, for clients that light their controls with them.
    /// Eight 0xRRGGBB values: four across the top half, then four across the bottom half.
    var onGlow: (([Int]) -> Void)?
    /// Asked before each encode. Returning false holds the newest capture until `pump()`.
    var mayEncode: (() -> Bool)?
    var onPacket: ((Data, FramePacketType, UInt32, _ isKeyframe: Bool) -> Void)?
    var onError: ((String) -> Void)?
    /// The requested display is gone, and another is shown in its place.
    var onDisplaysChanged: ((_ requested: Int, _ shown: Int) -> Void)?

    func requestKeyFrame() {
        stateLock.lock()
        forceNextKeyFrame = true
        stateLock.unlock()
        // A still screen produces no captures, so answer from the last one.
        captureQueue.async { [weak self] in self?.encodeLatest() }
    }

    /// Call when a client catches up, to send the newest capture that was held back.
    func pump() {
        captureQueue.async { [weak self] in
            guard let self, self.latestIsUnsent else { return }
            self.encodeLatest()
        }
    }

    /// Feeds the bitrate controller with how long frames are queueing on the way to a client.
    func report(queueDelay: TimeInterval) {
        captureQueue.async { [weak self] in
            guard let self, let session = self.compressionSession,
                  let rate = self.bitrate.observe(queueDelay: queueDelay, now: ProcessInfo.processInfo.systemUptime) else { return }
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: rate))
        }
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
        // Capture stops while another account has the screen.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleScreenTopologyChange),
            name: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func handleScreenTopologyChange() {
        // Displays report several changes in a row. The delay lets them settle into one restart.
        reconcile(restart: true, after: 0.45)
    }

    func updateConfig(_ newConfig: StreamConfig) {
        let old = _config.exchange(newConfig)
        if newConfig.displayIndex != old.displayIndex
            || newConfig.scale != old.scale
            || newConfig.fps != old.fps
            || newConfig.audio != old.audio
            || newConfig.showsCursor != old.showsCursor
            || newConfig.codec != old.codec {
            reconcile(restart: true, after: 0.05)
        } else if newConfig.quality != old.quality {
            captureQueue.async { [weak self] in
                guard let self, let session = self.compressionSession else { return }
                self.applyBitrate(quality: newConfig.quality, to: session)
            }
        }
    }

    func start() {
        stateLock.withLock {
            isWanted = true
            lastProblem = nil
        }
        reconcile()
    }

    func stop() {
        stateLock.withLock { isWanted = false }
        reconcile()
    }

    // MARK: - Starting and stopping

    private enum Step { case wait(TimeInterval), start, stop, done }

    /// Brings capture in line with what is wanted. Calls can come from anywhere and overlap;
    /// one loop does the work, so there is never a second capture running unseen.
    private func reconcile(restart: Bool = false, after delay: TimeInterval = 0) {
        let begins: Bool = stateLock.withLock {
            if restart && !isWanted { return false }
            if restart { isStale = true }
            nextDelay = max(nextDelay, delay)
            if isReconciling { return false }
            isReconciling = true
            return true
        }
        if begins { Task { await self.reconcileLoop() } }
    }

    private func reconcileLoop() async {
        while true {
            let step: Step = stateLock.withLock {
                if isWanted, nextDelay > 0 {
                    let delay = nextDelay
                    nextDelay = 0
                    return .wait(delay)
                }
                nextDelay = 0
                if isRunning && (!isWanted || isStale) { return .stop }
                isStale = false
                if isWanted && !isRunning { return .start }
                isReconciling = false
                return .done
            }
            switch step {
            case .wait(let delay):
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            case .stop:
                await stopCapture()
            case .start:
                if await !startCapture() {
                    stateLock.withLock { nextDelay = max(nextDelay, 1.5) }
                }
            case .done:
                return
            }
        }
    }

    private func isCurrent(_ candidate: SCStream) -> Bool {
        stateLock.withLock { stream === candidate }
    }

    /// Tells clients what is wrong once, not on every retry.
    private func report(_ problem: String) {
        let isNew: Bool = stateLock.withLock {
            defer { lastProblem = problem }
            return lastProblem != problem
        }
        if isNew { onError?(problem) }
    }

    private enum CaptureError: LocalizedError {
        case noAnswer
        var errorDescription: String? { "macOS didn't answer" }
    }

    /// ScreenCaptureKit sometimes never answers when displays sleep or change mid-call.
    private func answered<T>(within seconds: TimeInterval, _ work: @escaping () async throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let waiting = Guarded<CheckedContinuation<T, Error>?>(wrappedValue: continuation)
            Task {
                do {
                    let value = try await work()
                    waiting.exchange(nil)?.resume(returning: value)
                } catch {
                    waiting.exchange(nil)?.resume(throwing: error)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                waiting.exchange(nil)?.resume(throwing: CaptureError.noAnswer)
            }
        }
    }

    /// Returns false when it should be tried again later.
    private func startCapture() async -> Bool {
        guard CGPreflightScreenCaptureAccess() else {
            report("Your Mac isn't sharing its screen yet. Allow Screen Recording for MacDeck in its System Settings, then reopen MacDeck there.")
            return false
        }
        let config = self.config
        do {
            let content = try await answered(within: 6) {
                try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            }
            guard !content.displays.isEmpty else {
                report("Your Mac has no display on. Waiting for one.")
                return false
            }

            let index = max(0, min(config.displayIndex, content.displays.count - 1))
            if index != config.displayIndex {
                // Unless someone picked another display in the meantime.
                _config.update { if $0.displayIndex == config.displayIndex { $0.displayIndex = index } }
                onDisplaysChanged?(config.displayIndex, index)
            }

            // The two display lists can be in a different order, so match by ID.
            let display = Self.displayID(at: index).flatMap { id in
                content.displays.first { $0.displayID == id }
            } ?? content.displays[index]
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let scConfig = SCStreamConfiguration()

            let (targetW, targetH) = PictureSize.pixels(
                width: Double(display.width), height: Double(display.height), requested: config.scale,
                backing: Self.backingScale(of: display.displayID), longestEdge: PictureSize.longestEdge(codec: config.codec)
            )

            scConfig.width = targetW
            scConfig.height = targetH
            scConfig.scalesToFit = true
            scConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(PictureSize.frameRate(requested: config.fps, width: targetW, height: targetH)))
            scConfig.showsCursor = config.showsCursor
            scConfig.pixelFormat = kCVPixelFormatType_32BGRA
            // The display's own wide colors. The encoder labels them, so the device shows the same ones.
            if config.codec == "hevc" { scConfig.colorSpaceName = CGColorSpace.displayP3 }
            // One buffer is retained here for refinement, on top of those ScreenCaptureKit cycles.
            scConfig.queueDepth = 6
            scConfig.capturesAudio = config.audio
            scConfig.sampleRate = 48000
            scConfig.channelCount = 2

            captureQueue.sync {
                captureStartedAt = ProcessInfo.processInfo.systemUptime
                if config.codec == "h264" || config.codec == "hevc" {
                    setupEncoder(width: targetW, height: targetH)
                } else {
                    teardownEncoder()
                }
            }

            let scStream = SCStream(filter: filter, configuration: scConfig, delegate: self)
            try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
            if config.audio {
                try scStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: captureQueue)
            }
            stateLock.withLock {
                stream = scStream
                forceNextKeyFrame = true
            }
            try await answered(within: 8) {
                try await scStream.startCapture()
                // Started after we gave up on it. Nobody else would ever stop it.
                if !self.isCurrent(scStream) { try? await scStream.stopCapture() }
            }
            stateLock.withLock {
                isRunning = true
                lastProblem = nil
            }
            startHousekeeping()
            return true
        } catch {
            print("[MacDeck] Capture didn't start, trying again: \(error.localizedDescription)")
            stateLock.withLock { stream = nil }
            return false
        }
    }

    private func stopCapture() async {
        let old: SCStream? = stateLock.withLock {
            defer {
                isRunning = false
                stream = nil
            }
            return stream
        }
        if let old {
            try? await answered(within: 4) { try await old.stopCapture() }
        }
        captureQueue.sync {
            housekeeping?.cancel()
            housekeeping = nil
            latestFrame = nil
            latestIsUnsent = false
            lastGlow = []
            teardownEncoder()
        }
    }

    private static func displayID(at index: Int) -> CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.indices.contains(index) ? ids[index] : nil
    }

    // MARK: - Encoding decisions

    private func startHousekeeping() {
        captureQueue.async { [weak self] in
            guard let self else { return }
            self.housekeeping?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: self.captureQueue)
            timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
            timer.setEventHandler { [weak self] in self?.settle() }
            timer.resume()
            self.housekeeping = timer
        }
    }

    /// Once motion stops, resends the last capture a few times so text sharpens from
    /// motion quality to full quality. Also retries a capture or keyframe that was held back.
    private func settle() {
        let now = ProcessInfo.processInfo.systemUptime
        guard latestFrame != nil else {
            // A capture always begins with a picture. If none came, it started in name only.
            if now - captureStartedAt > 3 {
                captureStartedAt = now
                reconcile(restart: true)
            }
            return
        }
        guard now - lastEncodeAt > 0.09 else { return }
        if latestIsUnsent || stateLock.withLock({ forceNextKeyFrame }) {
            encodeLatest()
        } else if refinementsLeft > 0, compressionSession != nil {
            refinementsLeft -= 1
            encodeLatest()
        }
    }

    private func encodeLatest() {
        guard let frame = latestFrame else { return }
        guard mayEncode?() ?? true else {
            latestIsUnsent = true
            return
        }
        latestIsUnsent = false
        let now = ProcessInfo.processInfo.systemUptime
        lastEncodeAt = now
        guard let session = compressionSession else {
            stateLock.withLock { forceNextKeyFrame = false }
            encodeJPEG(pixelBuffer: frame)
            return
        }

        // Keyframes are large, and several requests often mean the same one. Early ones wait for `settle`.
        let forceKey: Bool = stateLock.withLock {
            guard forceNextKeyFrame, now - lastForcedKeyAt > 0.25 else { return false }
            forceNextKeyFrame = false
            return true
        }
        if forceKey { lastForcedKeyAt = now }
        let properties: CFDictionary? = forceKey
            ? ([kVTEncodeFrameOptionKey_ForceKeyFrame as String: true] as CFDictionary)
            : nil
        // Host time rather than capture time: a refined frame reuses an old capture.
        let pts = CMClockGetTime(CMClockGetHostTimeClock())
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: frame, presentationTimeStamp: pts, duration: .invalid, frameProperties: properties,
            sourceFrameRefcon: forceKey ? UnsafeMutableRawPointer(bitPattern: 1) : nil, infoFlagsOut: nil
        )
        if status != noErr { frameWasLost(status: status, wasKeyframe: forceKey) }
    }

    /// Called on captureQueue or the encoder's own thread.
    fileprivate func frameWasLost(status: OSStatus, wasKeyframe: Bool) {
        if wasKeyframe { stateLock.withLock { forceNextKeyFrame = true } }
        guard status != noErr else { return }
        // Encoder sessions can die when the Mac sleeps or the GPU resets, and never recover.
        captureQueue.async { [weak self] in
            guard let self, self.compressionSession != nil, let frame = self.latestFrame else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - self.lastRebuildAt > 1 else { return }
            self.lastRebuildAt = now
            print("[MacDeck] Restarting the video encoder after error \(status)")
            self.setupEncoder(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
            self.stateLock.withLock { self.forceNextKeyFrame = true }
            self.encodeLatest()
        }
    }

    private func updateGlow(from buffer: CVPixelBuffer) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let onGlow, now - lastGlowAt > 0.2 else { return }
        lastGlowAt = now
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let columns = 4, rows = 2, samples = 14

        var colors: [Int] = []
        for row in 0..<rows {
            for column in 0..<columns {
                var red = 0, green = 0, blue = 0
                for y in 0..<samples {
                    for x in 0..<samples {
                        let px = (column * samples + x) * width / (columns * samples)
                        let py = (row * samples + y) * height / (rows * samples)
                        let pixel = base + py * rowBytes + px * 4
                        blue += Int(pixel[0]); green += Int(pixel[1]); red += Int(pixel[2])
                    }
                }
                let count = samples * samples
                colors.append((red / count) << 16 | (green / count) << 8 | (blue / count))
            }
        }
        guard colors != lastGlow else { return }
        lastGlow = colors
        onGlow(colors)
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferIsValid(sampleBuffer), isCurrent(stream) else { return }
        switch type {
        case .screen:
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            if config.codec == "hevc" {
                // Captures carry only a CGColorSpace, which the encoder ignores. Unlabeled, it would convert to P3 twice.
                CVBufferSetAttachment(pixelBuffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate)
                CVBufferSetAttachment(pixelBuffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
            }
            latestFrame = pixelBuffer
            refinementsLeft = 8
            encodeLatest()
            updateGlow(from: pixelBuffer)
        case .audio:
            encodeAudio(sampleBuffer: sampleBuffer)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("[MacDeck] SCStream stopped: \(error.localizedDescription)")
        guard isCurrent(stream) else { return }
        reconcile(restart: true, after: 1)
    }

    // MARK: - Adaptive GPU JPEG Path

    private func encodeJPEG(pixelBuffer: CVPixelBuffer) {
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let qualityFloat = CGFloat(max(30, min(95, config.quality))) / 100.0

        autoreleasepool {
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let jpeg = self.ciContext.jpegRepresentation(
                of: ciImage,
                colorSpace: colorSpace,
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): qualityFloat]
            ) else { return }

            let seq = self.nextSequence()
            let ts = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
            let header = FrameHeader(
                type: .jpeg,
                flags: 0x03,
                displayId: UInt16(clamping: config.displayIndex),
                width: UInt16(clamping: w),
                height: UInt16(clamping: h),
                seq: seq,
                timestampMs: ts
            )
            self.onPacket?(header.encode(with: jpeg), .jpeg, seq, true)
        }
    }

    private func nextSequence() -> UInt32 {
        stateLock.withLock {
            seq &+= 1
            return seq
        }
    }

    // MARK: - Hardware video, as Annex B

    private func setupEncoder(width: Int, height: Int) {
        teardownEncoder()
        lastForcedKeyAt = 0
        let config = self.config
        var session: VTCompressionSession?
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        // Low-latency rate control keeps each frame close to its share of the bitrate,
        // so one busy frame can't clog the link. Not every encoder offers it.
        let lowLatency = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: kCFBooleanTrue] as CFDictionary
        let codecs = config.codec == "hevc" ? [kCMVideoCodecType_HEVC, kCMVideoCodecType_H264] : [kCMVideoCodecType_H264]
        let attempts: [(CMVideoCodecType, CFDictionary?)] = codecs.flatMap { [($0, lowLatency), ($0, nil)] }
        var isHEVC = false
        for (codec, specification) in attempts where session == nil {
            isHEVC = codec == kCMVideoCodecType_HEVC
            _ = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                width: Int32(width),
                height: Int32(height),
                codecType: codec,
                encoderSpecification: specification,
                imageBufferAttributes: nil,
                compressedDataAllocator: nil,
                outputCallback: videoOutputCallback,
                refcon: refcon,
                compressionSessionOut: &session
            )
        }
        guard let s = session else {
            report("Your Mac's video encoder is busy, so the picture may be less smooth.")
            return
        }
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(
            s, key: kVTCompressionPropertyKey_ProfileLevel,
            value: isHEVC ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_Main_AutoLevel
        )
        if config.codec == "hevc" {
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ColorPrimaries, value: kCMFormatDescriptionColorPrimaries_P3_D65)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_TransferFunction, value: kCMFormatDescriptionTransferFunction_sRGB)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_YCbCrMatrix, value: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
        }
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxFrameDelayCount, value: NSNumber(value: 1))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: config.fps))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: config.fps * 20))
        applyBitrate(quality: config.quality, to: s)
        VTCompressionSessionPrepareToEncodeFrames(s)
        compressionSession = s
    }

    private func applyBitrate(quality: Int, to session: VTCompressionSession) {
        // Every pixel of a Retina display takes more, and clients that ask for that adapt when the link can't carry it.
        let ceiling = config.codec == "hevc" ? quality * 500_000 : min(20_000_000, quality * 200_000)
        bitrate = BitrateController(ceiling: max(3_500_000, ceiling))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitrate.current))
    }

    private func teardownEncoder() {
        if let s = compressionSession {
            // Lets frames being encoded come out first, so none can arrive after the next encoder's.
            VTCompressionSessionCompleteFrames(s, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(s)
            compressionSession = nil
        }
    }

    fileprivate func handleEncodedVideo(sampleBuffer: CMSampleBuffer) {
        guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]]
        let isKeyframe = !(attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)

        let length = CMBlockBufferGetDataLength(dataBuffer)
        var units = [UInt8](repeating: 0, count: length)
        guard length > 0,
              CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: length, destination: &units) == noErr,
              AnnexB.replaceLengths(in: &units) else {
            frameWasLost(status: noErr, wasKeyframe: true)
            return
        }

        var annexB = Data(capacity: length + 128)
        let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer)
        if isKeyframe, let formatDesc {
            for set in Self.parameterSets(of: formatDesc) {
                annexB.append(contentsOf: AnnexB.startCode)
                annexB.append(set)
            }
        }
        annexB.append(contentsOf: units)

        let type: FramePacketType = formatDesc.map { CMFormatDescriptionGetMediaSubType($0) } == kCMVideoCodecType_HEVC ? .hevc : .h264
        let size = formatDesc.map { CMVideoFormatDescriptionGetDimensions($0) } ?? CMVideoDimensions(width: 0, height: 0)
        let seq = nextSequence()
        let ts = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
        let header = FrameHeader(
            type: type,
            flags: isKeyframe ? 0x03 : 0x02,
            displayId: UInt16(clamping: config.displayIndex),
            width: UInt16(clamping: size.width),
            height: UInt16(clamping: size.height),
            seq: seq,
            timestampMs: ts
        )
        onPacket?(header.encode(with: annexB), type, seq, isKeyframe)
    }

    /// What the decoder needs before the first picture: SPS and PPS, and for HEVC the VPS too.
    private static func parameterSets(of format: CMFormatDescription) -> [Data] {
        let read = CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_HEVC
            ? CMVideoFormatDescriptionGetHEVCParameterSetAtIndex
            : CMVideoFormatDescriptionGetH264ParameterSetAtIndex
        var count = 0
        _ = read(format, 0, nil, nil, &count, nil)
        return (0..<count).compactMap { index in
            var bytes: UnsafePointer<UInt8>?
            var size = 0
            guard read(format, index, &bytes, &size, nil, nil) == noErr, let bytes else { return nil }
            return Data(bytes: bytes, count: size)
        }
    }

    private static func backingScale(of id: CGDirectDisplayID) -> Double {
        guard let mode = CGDisplayCopyDisplayMode(id), mode.width > 0 else { return 2 }
        return Double(mode.pixelWidth) / Double(mode.width)
    }

    // MARK: - System Audio (PCM Int16 Stereo 48kHz)

    private func encodeAudio(sampleBuffer: CMSampleBuffer) {
        // ScreenCaptureKit gives each channel its own buffer. Clients expect the two interleaved.
        let pcm = try? sampleBuffer.withAudioBufferList { buffers, _ -> Data in
            let bytesPerSample = MemoryLayout<Float32>.size
            guard let first = buffers.first, first.mNumberChannels > 0 else { return Data() }
            let isPlanar = buffers.count > 1
            let channels = isPlanar ? buffers.count : Int(first.mNumberChannels)
            let planes = buffers.map { $0.mData?.assumingMemoryBound(to: Float32.self) }
            let samples = buffers.map { Int($0.mDataByteSize) / bytesPerSample }.min() ?? 0
            guard planes.allSatisfy({ $0 != nil }) else { return Data() }
            return StereoPCM.encode(frames: isPlanar ? samples : samples / channels, channels: channels) { channel, frame in
                isPlanar ? planes[channel]![frame] : planes[0]![frame * channels + channel]
            }
        }
        guard let pcm, !pcm.isEmpty else { return }

        let seq = stateLock.withLock { self.seq }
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
        onPacket?(header.encode(with: pcm), .pcmAudio, seq, true)
    }
}

private let videoOutputCallback: VTCompressionOutputCallback = { refcon, frameRefcon, status, _, sampleBuffer in
    guard let refcon else { return }
    let streamer = Unmanaged<ScreenStreamer>.fromOpaque(refcon).takeUnretainedValue()
    guard status == noErr, let sampleBuffer else {
        streamer.frameWasLost(status: status, wasKeyframe: frameRefcon != nil)
        return
    }
    streamer.handleEncodedVideo(sampleBuffer: sampleBuffer)
}

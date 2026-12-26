import CoreMedia
import Foundation

/// One binary message from the Mac: a 16-byte big-endian header, then the payload.
struct MediaPacket {
    enum Kind: UInt8 {
        case jpeg = 1, h264 = 2, audio = 3, hevc = 4
    }

    let kind: Kind
    let isKeyframe: Bool
    let width: Int
    let height: Int
    let sequence: UInt32
    let payload: Data

    init?(_ data: Data) {
        guard data.count > 16, let kind = Kind(rawValue: data[data.startIndex]) else { return nil }
        func read(_ offset: Int, _ length: Int) -> UInt32 {
            data[(data.startIndex + offset)..<(data.startIndex + offset + length)].reduce(0) { $0 << 8 | UInt32($1) }
        }
        self.kind = kind
        isKeyframe = data[data.startIndex + 1] & 1 == 1
        width = Int(read(4, 2))
        height = Int(read(6, 2))
        sequence = read(8, 4)
        payload = data.dropFirst(16)
    }
}

/// Turns the Mac's H.264 or HEVC stream into sample buffers the display layer can decode.
struct VideoAssembler {
    private var format: CMVideoFormatDescription?
    private var parameterSets: [Data] = []

    /// Splits an Annex B stream at its four-byte start codes, which is the only kind the Mac sends.
    static func units(in stream: Data) -> [Data] {
        let bytes = [UInt8](stream)
        var starts: [Int] = []
        var index = 0
        while index + 3 < bytes.count {
            if bytes[index + 2] > 1 {
                index += 3
            } else if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 0, bytes[index + 3] == 1 {
                starts.append(index)
                index += 4
            } else {
                index += 1
            }
        }
        return starts.enumerated().compactMap { position, start in
            let end = position + 1 < starts.count ? starts[position + 1] : bytes.count
            return end > start + 4 ? Data(bytes[(start + 4)..<end]) : nil
        }
    }

    mutating func sampleBuffer(from stream: Data, isHEVC: Bool) -> CMSampleBuffer? {
        var sets: [Data] = []
        var body = Data(capacity: stream.count)
        for unit in Self.units(in: stream) {
            if Self.isParameterSet(unit, isHEVC: isHEVC) {
                sets.append(unit)
            } else {
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { body.append(contentsOf: $0) }
                body.append(unit)
            }
        }
        if sets.count >= 2, sets != parameterSets {
            format = Self.makeFormat(from: sets, isHEVC: isHEVC)
            parameterSets = sets
        }
        guard let format, !body.isEmpty else { return nil }
        return Self.makeSample(body, format: format)
    }

    /// SPS and PPS, and for HEVC the VPS before them.
    static func isParameterSet(_ unit: Data, isHEVC: Bool) -> Bool {
        let first = unit[unit.startIndex]
        return isHEVC ? (32...34).contains(first >> 1 & 0x3F) : (7...8).contains(first & 0x1F)
    }

    private static func makeFormat(from sets: [Data], isHEVC: Bool) -> CMVideoFormatDescription? {
        let buffers = sets.map { set -> UnsafeMutableBufferPointer<UInt8> in
            let buffer = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: set.count)
            _ = buffer.initialize(from: set)
            return buffer
        }
        defer { buffers.forEach { $0.deallocate() } }
        let pointers = buffers.map { UnsafePointer($0.baseAddress!) }
        let sizes = buffers.map(\.count)
        var format: CMFormatDescription?
        if isHEVC {
            CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &format
            )
        } else {
            CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                nalUnitHeaderLength: 4, formatDescriptionOut: &format
            )
        }
        return format
    }

    private static func makeSample(_ body: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: body.count, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: body.count, flags: 0, blockBufferOut: &block
        ) == noErr, let block else { return nil }
        let copied = body.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: body.count)
        }
        guard copied == noErr else { return nil }

        var sample: CMSampleBuffer?
        var size = body.count
        guard CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size,
            sampleBufferOut: &sample
        ) == noErr, let sample else { return nil }

        // Show each frame the moment it is decoded. There is no clock to wait for.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                first,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sample
    }
}

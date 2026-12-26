import Foundation

/// H.264 as clients expect it: units separated by start codes.
enum AnnexB {
    static let startCode: [UInt8] = [0, 0, 0, 1]

    /// Swaps the encoder's four-byte lengths for start codes, in place. False if the lengths don't add up.
    static func replaceLengths(in bytes: inout [UInt8]) -> Bool {
        var offset = 0
        while offset < bytes.count {
            guard offset + 4 <= bytes.count else { return false }
            let length = bytes[offset..<(offset + 4)].reduce(0) { $0 << 8 | Int($1) }
            guard length > 0, length <= bytes.count - offset - 4 else { return false }
            for index in 0..<4 { bytes[offset + index] = startCode[index] }
            offset += 4 + length
        }
        return !bytes.isEmpty
    }
}

/// Sound as clients expect it: 16-bit little-endian stereo, left and right taking turns.
enum StereoPCM {
    /// `sample(channel, frame)` reads one value from -1 to 1.
    static func encode(frames: Int, channels: Int, sample: (Int, Int) -> Float32) -> Data {
        var pcm = [Int16](repeating: 0, count: frames * 2)
        for frame in 0..<frames {
            for side in 0..<2 {
                let value = sample(min(side, channels - 1), frame)
                pcm[frame * 2 + side] = Int16(max(-1, min(1, value)) * 32767).littleEndian
            }
        }
        return pcm.withUnsafeBytes { Data($0) }
    }
}

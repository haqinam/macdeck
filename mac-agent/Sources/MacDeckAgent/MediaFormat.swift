import Foundation

/// Video as clients expect it: units separated by start codes.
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

/// How large to send the screen.
enum PictureSize {
    /// H.264 clients are browsers, where larger pictures cost smoothness. HEVC carries every pixel up to a 5K display's.
    static func longestEdge(codec: String) -> Double { codec == "hevc" ? 5120 : 2560 }

    /// `requested` and `backing` are pixels per point. Asking for more than the display has would only blur it.
    static func pixels(width: Double, height: Double, requested: Double, backing: Double, longestEdge: Double) -> (width: Int, height: Int) {
        let scale = max(0.5, min(requested, max(backing, 1)))
        let fit = min(1, longestEdge / (max(width, height, 1) * scale))
        func even(_ value: Double) -> Int { Int((value * scale * fit).rounded()) & ~1 }
        return (max(640, even(width)), max(360, even(height)))
    }

    /// Very large displays give up frames before they give up pixels, so the encoder can keep up.
    static func frameRate(requested: Int, width: Int, height: Int) -> Int {
        let affordable = 1_000_000_000 / max(width * height, 1)
        return max(5, min(requested, 120, affordable >= 120 ? 120 : 60))
    }
}

/// Every client gets the same video, so it has to be in a format all of them can play.
enum SharedCodec {
    static func choose(_ wanted: [String]) -> String {
        if let other = wanted.first(where: { $0 != "hevc" && $0 != "h264" }) { return other }
        return wanted.allSatisfy { $0 == "hevc" } && !wanted.isEmpty ? "hevc" : "h264"
    }
}

import Foundation

/// Turns bytes from a client into WebSocket messages, following RFC 6455.
struct WebSocketReader {
    enum Message: Equatable {
        case text(String), ping([UInt8]), close
    }

    enum Failure: Error { case malformed, tooLarge }

    /// Room for a big clipboard. Anything past this is a broken client.
    static let maxMessageLength = 32_000_000

    private var buffer: [UInt8] = []
    private var position = 0
    /// Pieces of a message sent as several frames.
    private var pieces: [UInt8] = []
    private var piecesOpcode: UInt8?

    mutating func append(_ data: Data) { buffer.append(contentsOf: data) }

    /// The next whole message, or nil until more bytes arrive.
    mutating func next() throws -> Message? {
        while let frame = try nextFrame() {
            switch frame.opcode {
            case 0x0:
                guard piecesOpcode != nil else { throw Failure.malformed }
                pieces.append(contentsOf: frame.payload)
            case 0x1, 0x2:
                guard piecesOpcode == nil else { throw Failure.malformed }
                piecesOpcode = frame.opcode
                pieces = frame.payload
            case 0x8: return .close
            case 0x9: return .ping(frame.payload)
            case 0xA: continue
            default: throw Failure.malformed
            }
            guard frame.isFinal else { continue }
            let opcode = piecesOpcode, bytes = pieces
            piecesOpcode = nil
            pieces = []
            // Clients only have text to say. Binary messages are read and dropped.
            guard opcode == 0x1 else { continue }
            guard let text = String(bytes: bytes, encoding: .utf8) else { throw Failure.malformed }
            return .text(text)
        }
        return nil
    }

    private mutating func nextFrame() throws -> (opcode: UInt8, isFinal: Bool, payload: [UInt8])? {
        let available = buffer.count - position
        guard available >= 2 else { return keepRest() }
        let first = buffer[position], second = buffer[position + 1]
        let opcode = first & 0x0F
        let isFinal = first & 0x80 != 0
        // No extensions are ever agreed to, and clients must mask what they send.
        guard first & 0x70 == 0, second & 0x80 != 0 else { throw Failure.malformed }

        var length = UInt64(second & 0x7F)
        var header = 2
        if length >= 126 {
            let extra = length == 126 ? 2 : 8
            guard available >= header + extra else { return keepRest() }
            length = buffer[(position + 2)..<(position + 2 + extra)].reduce(0) { $0 << 8 | UInt64($1) }
            header += extra
        }
        if opcode >= 0x8 {
            guard isFinal, length <= 125 else { throw Failure.malformed }
        } else {
            // Compared as unsigned before it becomes an Int, so a huge length can't overflow.
            guard length <= UInt64(Self.maxMessageLength - pieces.count) else { throw Failure.tooLarge }
        }

        let bodyStart = position + header + 4
        let end = bodyStart + Int(length)
        guard buffer.count >= end else { return keepRest() }
        let mask = Array(buffer[(position + header)..<bodyStart])
        var payload = Array(buffer[bodyStart..<end])
        for index in payload.indices { payload[index] ^= mask[index & 3] }
        position = end
        return (opcode, isFinal, payload)
    }

    /// Drops what has been read once there is no whole frame left to read.
    private mutating func keepRest() -> (opcode: UInt8, isFinal: Bool, payload: [UInt8])? {
        if position > 0 {
            buffer.removeFirst(position)
            position = 0
        }
        return nil
    }
}

import XCTest
@testable import MacDeckAgent

final class WebSocketReaderTests: XCTestCase {
    /// A frame as a client sends it, masked.
    private func frame(_ opcode: UInt8, _ payload: [UInt8], isFinal: Bool = true) -> Data {
        var bytes: [UInt8] = [(isFinal ? 0x80 : 0) | opcode]
        if payload.count < 126 {
            bytes.append(0x80 | UInt8(payload.count))
        } else if payload.count <= 0xFFFF {
            bytes.append(0x80 | 126)
            bytes += [UInt8(payload.count >> 8), UInt8(payload.count & 0xFF)]
        } else {
            bytes.append(0x80 | 127)
            bytes += (0..<8).reversed().map { UInt8(payload.count >> ($0 * 8) & 0xFF) }
        }
        let mask: [UInt8] = [1, 2, 3, 4]
        bytes += mask
        bytes += payload.enumerated().map { $0.element ^ mask[$0.offset % 4] }
        return Data(bytes)
    }

    func testReadsMessagesThatArriveAByteAtATime() throws {
        var reader = WebSocketReader()
        var seen: [WebSocketReader.Message] = []
        for byte in frame(1, Array("hello".utf8)) + frame(9, [7]) + frame(1, Array("é".utf8)) {
            reader.append(Data([byte]))
            while let message = try reader.next() { seen.append(message) }
        }
        XCTAssertEqual(seen, [.text("hello"), .ping([7]), .text("é")])
    }

    func testReadsEveryLengthEncoding() throws {
        for count in [0, 125, 126, 65_535, 65_536, 200_000] {
            var reader = WebSocketReader()
            reader.append(frame(1, [UInt8](repeating: 65, count: count)))
            XCTAssertEqual(try reader.next(), .text(String(repeating: "A", count: count)))
            XCTAssertNil(try reader.next())
        }
    }

    func testJoinsPiecesAroundAPing() throws {
        var reader = WebSocketReader()
        reader.append(frame(1, Array("one ".utf8), isFinal: false) + frame(9, []) + frame(0, Array("two".utf8)))
        XCTAssertEqual(try reader.next(), .ping([]))
        XCTAssertEqual(try reader.next(), .text("one two"))
    }

    func testRefusesBrokenFrames() {
        let huge: [UInt8] = [0x81, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0]
        let broken: [Data] = [
            Data(huge),
            Data([0x81, 0x01, 65]),                      // not masked
            Data([0xC1, 0x81, 0, 0, 0, 0, 65]),          // compressed, which was never agreed to
            frame(0, [65]),                              // a continuation of nothing
            frame(9, [], isFinal: false),                // a ping in pieces
            frame(3, []),                                // no such opcode
            frame(1, [0xFF]),                            // not text
            frame(1, [65], isFinal: false) + frame(1, [66])
        ]
        for data in broken {
            var reader = WebSocketReader()
            reader.append(data)
            XCTAssertThrowsError(try reader.next())
        }
    }
}

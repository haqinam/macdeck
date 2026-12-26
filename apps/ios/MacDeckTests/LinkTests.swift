import CoreGraphics
import Foundation
import Testing
@testable import MacDeck

struct PointerPredictorTests {
    @Test func movesAtOnce() {
        var pointer = PointerPredictor()
        _ = pointer.move(by: CGVector(dx: 0.1, dy: -0.1))
        #expect(abs(pointer.position.x - 0.6) < 1e-9)
        #expect(abs(pointer.position.y - 0.4) < 1e-9)
    }

    @Test func confirmationReplaysWhatTheMacHasNotSeen() {
        var pointer = PointerPredictor()
        let first = pointer.move(by: CGVector(dx: 0.1, dy: 0))
        _ = pointer.move(by: CGVector(dx: 0.1, dy: 0))
        pointer.confirm(CGPoint(x: 0.6, y: 0.5), through: first)
        #expect(abs(pointer.position.x - 0.7) < 1e-9)
    }

    @Test func agreesWithTheMacWhenNothingIsInFlight() {
        var pointer = PointerPredictor()
        let last = pointer.move(by: CGVector(dx: 0.3, dy: 0))
        pointer.confirm(CGPoint(x: 0.42, y: 0.9), through: last)
        #expect(pointer.position == CGPoint(x: 0.42, y: 0.9))
    }

    @Test func staysOnTheDisplay() {
        var pointer = PointerPredictor()
        _ = pointer.move(by: CGVector(dx: 5, dy: -5))
        #expect(pointer.position == CGPoint(x: 1, y: 0))
        // Clamping happens at each step, as on the Mac, so coming back starts from the edge.
        _ = pointer.move(by: CGVector(dx: -0.25, dy: 0))
        #expect(pointer.position.x == 0.75)
    }
}

struct PacketTests {
    @Test func readsTheHeader() throws {
        let bytes: [UInt8] = [2, 3, 0, 0, 0x0A, 0x00, 0x06, 0x40, 0, 0, 1, 2, 0, 0, 0, 0, 0xAA]
        let packet = try #require(MediaPacket(Data(bytes)))
        #expect(packet.kind == .h264)
        #expect(packet.isKeyframe)
        #expect(packet.width == 2560)
        #expect(packet.height == 1600)
        #expect(packet.sequence == 258)
        #expect(Array(packet.payload) == [0xAA])
    }

    @Test func rejectsShortOrUnknownPackets() {
        #expect(MediaPacket(Data([1, 2, 3])) == nil)
        #expect(MediaPacket(Data(repeating: 9, count: 20)) == nil)
    }

    @Test func splitsUnitsAtStartCodes() {
        let stream = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 0, 0, 3, 1, 9])
        #expect(H264Assembler.units(in: stream) == [Data([0x67, 1, 2]), Data([0x68, 3]), Data([0x65, 0, 0, 3, 1, 9])])
    }
}

struct PairingTests {
    @Test func readsTheMacsCode() throws {
        let parsed = try #require(MacFinder.parse("https://studio.tail1234.ts.net/?pin=123456"))
        #expect(parsed.address.absoluteString == "https://studio.tail1234.ts.net")
        #expect(parsed.pin == "123456")
    }

    @Test func addsThePortToABareName() throws {
        #expect(try #require(MacFinder.parse(" 100.101.102.103 ")).address.absoluteString == "http://100.101.102.103:9455")
    }

    @Test func refusesOtherCodes() {
        #expect(MacFinder.parse("") == nil)
        #expect(MacFinder.parse("mailto://someone") == nil)
    }

    @Test func keysCarryShift() throws {
        #expect(try #require(KeyMap.key(for: "?")) == ("Slash", true))
        #expect(try #require(KeyMap.key(for: "c")) == ("KeyC", false))
        #expect(KeyMap.key(for: "é") == nil)
    }
}

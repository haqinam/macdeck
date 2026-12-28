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

    @Test func knowsParameterSetsFromPictures() {
        #expect(VideoAssembler.isParameterSet(Data([0x67]), isHEVC: false))
        #expect(!VideoAssembler.isParameterSet(Data([0x65]), isHEVC: false))
        // VPS, SPS and PPS, then a keyframe.
        #expect([0x40, 0x42, 0x44].allSatisfy { VideoAssembler.isParameterSet(Data([$0]), isHEVC: true) })
        #expect(!VideoAssembler.isParameterSet(Data([0x26]), isHEVC: true))
    }

    @Test func rejectsShortOrUnknownPackets() {
        #expect(MediaPacket(Data([1, 2, 3])) == nil)
        #expect(MediaPacket(Data(repeating: 9, count: 20)) == nil)
    }

    @Test func splitsUnitsAtStartCodes() {
        let stream = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 0, 0, 3, 1, 9])
        #expect(VideoAssembler.units(in: stream) == [Data([0x67, 1, 2]), Data([0x68, 3]), Data([0x65, 0, 0, 3, 1, 9])])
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

    @Test func readsIPv6Addresses() throws {
        #expect(try #require(MacFinder.parse("fd7a:115c:a1e0::1")).address.absoluteString == "http://[fd7a:115c:a1e0::1]:9455")
        #expect(try #require(MacFinder.parse("[fd7a:115c:a1e0::1]:80")).address.absoluteString == "http://[fd7a:115c:a1e0::1]:80")
    }

    private func health(tailscaleIP: String?) -> MacFinder.Health {
        .init(app: "MacDeck", hostname: "Studio", port: 9455, tailscaleIP: tailscaleIP, tailscaleDNS: nil, tailscaleUrl: nil, lanIP: nil)
    }

    @Test func keepsTailscaleAddressesWhileTheMacIsStillStarting() throws {
        let tailscale = try #require(URL(string: "http://100.1.2.3:9455")), local = try #require(URL(string: "http://192.168.1.5:9455"))
        let kept = MacFinder.addresses(from: health(tailscaleIP: ""), known: [tailscale, local], winner: local)
        #expect(kept == [tailscale, local])
        let moved = MacFinder.addresses(from: health(tailscaleIP: "100.9.9.9"), known: [tailscale, local], winner: local)
        #expect(moved.map(\.absoluteString) == ["http://100.9.9.9:9455", "http://192.168.1.5:9455"])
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

struct ConnectionTests {
    @Test @MainActor func retriesQuicklyAndKeepsTrying() {
        #expect(MacSession.retryDelay(failures: 1) == 0.25)
        #expect(MacSession.retryDelay(failures: 2) == 0.5)
        #expect(MacSession.retryDelay(failures: 500) == 2)
    }

    @Test @MainActor func waitsQuietlyForTheFirstKeyframe() throws {
        let feed = VideoFeed()
        var requests = 0
        func packet(isKeyframe: Bool) throws -> MediaPacket {
            let flags: UInt8 = isKeyframe ? 3 : 2
            let bytes: [UInt8] = [2, flags, 0, 0, 0, 16, 0, 16, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0x41, 9]
            return try #require(MediaPacket(Data(bytes)))
        }
        // The Mac already owes one, and asking again per frame would fill a slow link with keyframes.
        MacSocket.queue.sync { feed.begin { requests += 1 } }
        let late = try packet(isKeyframe: false), broken = try packet(isKeyframe: true)
        MacSocket.queue.sync {
            feed.receive(late)
            feed.receive(late)
            feed.receive(broken)
        }
        #expect(requests == 0)
    }

    @Test func survivesNumbersJSONCannotCarry() throws {
        let url = try #require(URL(string: "ws://127.0.0.1:1/ws"))
        MacSocket(url: url, token: "x").send(["t": "mouse.move", "dx": Double.nan])
    }
}

struct TypingTests {
    @Test func pressesReturnAndTab() {
        #expect(KeyMap.strokes(for: "a👩‍👧é") == [.text("a👩‍👧é")])
        #expect(KeyMap.strokes(for: "\n") == [.key("Enter")])
        #expect(KeyMap.strokes(for: "one\r\n\ttwo") == [.text("one"), .key("Enter"), .key("Tab"), .text("two")])
    }

    @Test func capsLockShiftsLettersOnly() {
        #expect(KeyMap.modifiers(for: "KeyA", flags: .alphaShift) == [.shift])
        #expect(KeyMap.modifiers(for: "Digit1", flags: .alphaShift).isEmpty)
        #expect(KeyMap.modifiers(for: "KeyC", flags: [.alphaShift, .command]) == [.cmd])
    }

    @Test func readsATaskThatAsksForPermission() throws {
        let json = #"{"places":[{"id":"s","name":"This Mac","isThisMac":true}],"task":{"id":"t","request":"Tidy up","place":{"id":"s","name":"This Mac","isThisMac":true},"state":"asking","steps":[{"id":"1","title":"Look","state":"done"}],"doing":"","ask":{"id":"r","question":"Approve?","actions":[{"title":"Click","detail":"","kind":"pointer"}]},"answer":"","unmet":[],"problem":"","isLost":false}}"#
        let status = try JSONDecoder().decode(AssistantStatus.self, from: Data(json.utf8))
        #expect(status.task?.state == .asking)
        #expect(status.task?.ask?.lastingPermission == "clicks and typing")
    }

    @Test func neverOffersLastingPermissionForCommands() {
        let click = AssistantStatus.Action(title: "Click", detail: "", kind: "pointer")
        let command = AssistantStatus.Action(title: "Run a command", detail: "ls", kind: nil)
        #expect(AssistantStatus.Ask(id: "r", question: "", actions: [click, command]).lastingPermission == nil)
        #expect(AssistantStatus.Ask(id: "r", question: "", actions: [command]).lastingPermission == nil)
    }
}

struct ReachabilityTests {
    @Test func readsTheMacsReportEvenWithALevelItDoesNotKnow() throws {
        let json = #"{"items":[{"id":"a","level":"warning","title":"T","detail":"D"},{"id":"b","level":"new","title":"T","detail":"D"}]}"#
        let items = try JSONDecoder().decode(Reachability.self, from: Data(json.utf8)).items
        #expect(items.map(\.id) == ["a", "b"])
        #expect(items[1].spokenLevel == "Good to know")
    }
}

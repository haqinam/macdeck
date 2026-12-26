import XCTest
@testable import MacDeckAgent

final class FlowControlTests: XCTestCase {
    func testWaitsForAKeyframeBeforeAdmittingFrames() {
        var flow = FlowControl()
        XCTAssertFalse(flow.admit(seq: 1, isKeyframe: false, now: 0))
        XCTAssertTrue(flow.admit(seq: 2, isKeyframe: true, now: 0))
        XCTAssertTrue(flow.admit(seq: 3, isKeyframe: false, now: 0))
    }

    func testClosesWhenTheWindowFillsAndReopensOnAck() {
        var flow = FlowControl()
        XCTAssertTrue(flow.admit(seq: 1, isKeyframe: true, now: 0))
        _ = flow.acknowledge(seq: 1, now: 0.01)
        let window = flow.window(fps: 60)
        for seq in 2..<(2 + UInt32(window)) { XCTAssertTrue(flow.admit(seq: seq, isKeyframe: false, now: 0.02)) }
        XCTAssertEqual(flow.state(now: 0.03, fps: 60), .full)
        _ = flow.acknowledge(seq: 2, now: 0.04)
        XCTAssertEqual(flow.state(now: 0.04, fps: 60), .ready)
    }

    func testClientThatNeverAcksIsPacedByTheNetwork() {
        var flow = FlowControl()
        var seq: UInt32 = 0
        while flow.state(now: 0, fps: 60) == .ready {
            seq += 1
            XCTAssertTrue(flow.admit(seq: seq, isKeyframe: seq == 1, now: 0))
        }
        XCTAssertEqual(flow.handedOff(seq: seq, now: 0.2), 0.2)
        XCTAssertEqual(flow.state(now: 0.2, fps: 60), .ready)
        XCTAssertFalse(flow.hasAcked)
    }

    func testAnAckedClientIsPacedByItsAcks() {
        var flow = FlowControl()
        _ = flow.admit(seq: 1, isKeyframe: true, now: 0)
        _ = flow.handedOff(seq: 1, now: 0.001)
        XCTAssertNil(flow.acknowledge(seq: 1, now: 0.03))
        XCTAssertTrue(flow.hasAcked)
        _ = flow.admit(seq: 2, isKeyframe: false, now: 0.04)
        XCTAssertNil(flow.handedOff(seq: 2, now: 0.041))
        XCTAssertEqual(flow.inFlightCount, 1)
    }

    /// The web client starts on JPEG, which it acks, and moves to H.264, which it doesn't.
    func testSwitchingFormatForgetsWhetherTheClientAcks() {
        var flow = FlowControl()
        _ = flow.admit(seq: 1, isKeyframe: true, kind: .jpeg, now: 0)
        _ = flow.acknowledge(seq: 1, now: 0.01)
        _ = flow.admit(seq: 2, isKeyframe: true, kind: .jpeg, now: 0.02)
        XCTAssertFalse(flow.admit(seq: 3, isKeyframe: false, kind: .h264, now: 0.03))
        XCTAssertTrue(flow.admit(seq: 4, isKeyframe: true, kind: .h264, now: 0.04))
        _ = flow.acknowledge(seq: 2, now: 0.05)
        XCTAssertFalse(flow.hasAcked, "a late JPEG ack says nothing about H.264")
        XCTAssertNotNil(flow.handedOff(seq: 4, now: 0.05))
        XCTAssertTrue(flow.admit(seq: 5, isKeyframe: false, kind: .h264, now: 10))
    }

    func testStalledClientResumesOnAKeyframe() {
        var flow = FlowControl()
        _ = flow.admit(seq: 1, isKeyframe: true, now: 0)
        _ = flow.acknowledge(seq: 1, now: 0.01)
        _ = flow.admit(seq: 2, isKeyframe: false, now: 0.02)
        XCTAssertEqual(flow.state(now: 3, fps: 60), .stalled)
        XCTAssertFalse(flow.admit(seq: 3, isKeyframe: false, now: 3))
        XCTAssertFalse(flow.awaitsKeyframe(now: 3), "a keyframe would only add to the queue")
        _ = flow.acknowledge(seq: 2, now: 3.1)
        XCTAssertTrue(flow.awaitsKeyframe(now: 3.1))
        XCTAssertFalse(flow.admit(seq: 4, isKeyframe: false, now: 3.2))
        XCTAssertTrue(flow.admit(seq: 5, isKeyframe: true, now: 3.2))
    }

    func testStartsOverWhenAcksNeverCome() {
        var flow = FlowControl()
        _ = flow.admit(seq: 1, isKeyframe: true, now: 0)
        XCTAssertEqual(flow.state(now: 7, fps: 60), .ready)
        XCTAssertFalse(flow.admit(seq: 2, isKeyframe: false, now: 7))
        XCTAssertTrue(flow.awaitsKeyframe(now: 7))
        XCTAssertTrue(flow.admit(seq: 3, isKeyframe: true, now: 7))
    }

    func testAStalledClientHoldsEncodingOnlyWhenAlone() {
        XCTAssertTrue(FlowControl.mayEncode([]))
        XCTAssertFalse(FlowControl.mayEncode([.stalled]))
        XCTAssertTrue(FlowControl.mayEncode([.stalled, .ready]))
        XCTAssertFalse(FlowControl.mayEncode([.ready, .full]))
    }

    func testReportsQueueingAboveTheBestRoundTrip() throws {
        var flow = FlowControl()
        _ = flow.admit(seq: 1, isKeyframe: true, now: 0)
        XCTAssertEqual(flow.acknowledge(seq: 1, now: 0.02), 0)
        _ = flow.admit(seq: 2, isKeyframe: false, now: 1)
        XCTAssertEqual(try XCTUnwrap(flow.acknowledge(seq: 2, now: 1.10)), 0.08, accuracy: 0.0001)
    }

    func testBitrateFallsOnQueueingAndRecovers() {
        var rate = BitrateController(ceiling: 12_000_000)
        let start = rate.current
        XCTAssertLessThan(rate.observe(queueDelay: 0.2, now: 1) ?? .max, start)
        XCTAssertNil(rate.observe(queueDelay: 0.2, now: 1.1), "cuts are rate limited")
        for second in 2...60 { _ = rate.observe(queueDelay: 0, now: Double(second)) }
        XCTAssertEqual(rate.current, 12_000_000)
        for second in 61...120 { _ = rate.observe(queueDelay: 1, now: Double(second)) }
        XCTAssertEqual(rate.current, rate.floor)
    }
}

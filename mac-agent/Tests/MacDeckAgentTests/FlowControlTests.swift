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
        XCTAssertFalse(flow.isOpen(now: 0.03, fps: 60))
        _ = flow.acknowledge(seq: 2, now: 0.04)
        XCTAssertTrue(flow.isOpen(now: 0.04, fps: 60))
    }

    func testClientThatNeverAcksNeverBlocksOthers() {
        var flow = FlowControl()
        for seq in 1...500 { _ = flow.admit(seq: UInt32(seq), isKeyframe: seq == 1, now: 0) }
        XCTAssertTrue(flow.isOpen(now: 60, fps: 60))
    }

    func testStalledClientStopsBlockingAndResumesOnAKeyframe() {
        var flow = FlowControl()
        _ = flow.admit(seq: 1, isKeyframe: true, now: 0)
        _ = flow.acknowledge(seq: 1, now: 0.01)
        _ = flow.admit(seq: 2, isKeyframe: false, now: 0.02)
        XCTAssertTrue(flow.isOpen(now: 3, fps: 60))
        XCTAssertFalse(flow.admit(seq: 3, isKeyframe: false, now: 3))
        _ = flow.acknowledge(seq: 2, now: 3.1)
        XCTAssertTrue(flow.needsKeyframe)
        XCTAssertFalse(flow.admit(seq: 4, isKeyframe: false, now: 3.2))
        XCTAssertTrue(flow.admit(seq: 5, isKeyframe: true, now: 3.2))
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

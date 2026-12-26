import Foundation

/// Tracks how one client is keeping up with the video stream, using its frame acks.
///
/// The host asks this *before* encoding. Skipping a capture costs nothing, while skipping an
/// encoded H.264 frame would break every frame after it, so back-pressure belongs here.
struct FlowControl {
    /// A client that hasn't acked its oldest frame for this long stops holding others back.
    static let stallInterval: TimeInterval = 1.5
    private static let baselineLifetime: TimeInterval = 10

    private var inFlight: [(seq: UInt32, sentAt: TimeInterval)] = []
    private var baseline: (delay: TimeInterval, at: TimeInterval)?
    private(set) var hasAcked = false
    private(set) var needsKeyframe = true

    var inFlightCount: Int { inFlight.count }

    /// Frames allowed on the wire: one round trip's worth plus a little slack.
    func window(fps: Int) -> Int {
        let roundTrip = baseline?.delay ?? 0.05
        return min(max(Int((roundTrip * Double(fps)).rounded(.up)) + 2, 3), 16)
    }

    func isStalled(now: TimeInterval) -> Bool {
        guard hasAcked, let oldest = inFlight.first else { return false }
        return now - oldest.sentAt > Self.stallInterval
    }

    /// Clients that never ack (older web clients on H.264) can't be measured, so they never block.
    func isOpen(now: TimeInterval, fps: Int) -> Bool {
        !hasAcked || isStalled(now: now) || inFlight.count < window(fps: fps)
    }

    /// Decides whether this client should receive an encoded frame.
    mutating func admit(seq: UInt32, isKeyframe: Bool, now: TimeInterval) -> Bool {
        if isStalled(now: now) {
            needsKeyframe = true
            return false
        }
        if needsKeyframe && !isKeyframe { return false }
        needsKeyframe = false
        inFlight.append((seq, now))
        // Only bounds memory for clients that never ack.
        if inFlight.count > 240 { inFlight.removeFirst(120) }
        return true
    }

    /// Returns how much longer than the best recent round trip this frame took.
    mutating func acknowledge(seq: UInt32, now: TimeInterval) -> TimeInterval? {
        guard let index = inFlight.lastIndex(where: { $0.seq == seq }) else { return nil }
        let delay = now - inFlight[index].sentAt
        inFlight.removeFirst(index + 1)
        hasAcked = true
        if let current = baseline, delay > current.delay, now - current.at < Self.baselineLifetime {
            return delay - current.delay
        }
        baseline = (delay, now)
        return 0
    }

    mutating func requireKeyframe() { needsKeyframe = true }
}

/// Moves the encoder bitrate to fit the link: down quickly when frames queue, up slowly when they don't.
struct BitrateController {
    let floor: Int
    let ceiling: Int
    private(set) var current: Int
    private var lastCut: TimeInterval = 0
    private var lastRaise: TimeInterval = 0

    init(floor: Int = 1_500_000, ceiling: Int) {
        self.floor = floor
        self.ceiling = max(floor, ceiling)
        self.current = max(floor, ceiling * 2 / 3)
    }

    /// Returns the new bitrate when it changed.
    mutating func observe(queueDelay: TimeInterval, now: TimeInterval) -> Int? {
        let before = current
        if queueDelay > 0.05 {
            guard now - lastCut > 0.3 else { return nil }
            lastCut = now
            lastRaise = now
            current = max(floor, Int(Double(current) * (queueDelay > 0.15 ? 0.6 : 0.8)))
        } else if queueDelay < 0.02, now - lastRaise > 0.8 {
            lastRaise = now
            current = min(ceiling, Int(Double(current) * 1.12))
        }
        return current == before ? nil : current
    }
}

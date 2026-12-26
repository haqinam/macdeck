import Foundation

/// Tracks how one client is keeping up with the video stream, using its frame acks.
///
/// The host asks this *before* encoding. Skipping a capture costs nothing, while skipping an
/// encoded H.264 frame would break every frame after it, so back-pressure belongs here.
struct FlowControl {
    enum State {
        case ready
        /// Has a full window on the way. Encoding waits for it.
        case full
        /// Its oldest frame has been on the way for too long to hold anyone else back.
        case stalled
    }

    static let stallInterval: TimeInterval = 1.5
    /// After this long the frames on the way are given up on, and the client starts over from a keyframe.
    static let lossInterval: TimeInterval = 6
    private static let baselineLifetime: TimeInterval = 10

    private var inFlight: [(seq: UInt32, sentAt: TimeInterval)] = []
    private var baseline: (delay: TimeInterval, at: TimeInterval)?
    private var kind: FramePacketType?
    private var firstOfKind: UInt32 = 0
    private(set) var hasAcked = false
    private(set) var needsKeyframe = true

    var inFlightCount: Int { inFlight.count }

    /// Frames allowed on the wire: one round trip's worth plus a little slack.
    func window(fps: Int) -> Int {
        let roundTrip = baseline?.delay ?? 0.05
        return min(max(Int((roundTrip * Double(fps)).rounded(.up)) + 2, 3), 16)
    }

    private func oldestAge(now: TimeInterval) -> TimeInterval {
        inFlight.first.map { now - $0.sentAt } ?? 0
    }

    private func isStalled(now: TimeInterval) -> Bool {
        let age = oldestAge(now: now)
        return age > Self.stallInterval && age <= Self.lossInterval
    }

    func state(now: TimeInterval, fps: Int) -> State {
        if isStalled(now: now) { return .stalled }
        return oldestAge(now: now) > Self.lossInterval || inFlight.count < window(fps: fps) ? .ready : .full
    }

    /// A stalled client doesn't slow the others down. When nobody else is watching, encoding waits
    /// for it instead, because then it misses nothing and needs no keyframe to carry on.
    static func mayEncode(_ clients: [State]) -> Bool {
        clients.isEmpty || (!clients.contains(.full) && clients.contains(.ready))
    }

    /// Decides whether this client should receive an encoded frame.
    mutating func admit(seq: UInt32, isKeyframe: Bool, kind: FramePacketType = .h264, now: TimeInterval) -> Bool {
        if kind != self.kind {
            // The web client acks JPEG but not H.264, so what it did before says nothing about now.
            self.kind = kind
            firstOfKind = seq
            inFlight.removeAll()
            hasAcked = false
            needsKeyframe = true
        }
        if isStalled(now: now) {
            needsKeyframe = true
            return false
        }
        if oldestAge(now: now) > Self.lossInterval {
            inFlight.removeAll()
            needsKeyframe = true
        }
        if needsKeyframe && !isKeyframe { return false }
        needsKeyframe = false
        inFlight.append((seq, now))
        return true
    }

    /// Whether a keyframe would get this client going again right now.
    func awaitsKeyframe(now: TimeInterval) -> Bool { needsKeyframe && !isStalled(now: now) }

    /// Returns how much longer than the best recent round trip this frame took.
    mutating func acknowledge(seq: UInt32, now: TimeInterval) -> TimeInterval? {
        guard let index = inFlight.lastIndex(where: { $0.seq == seq }) else {
            // Until the first ack, frames are let go of when the network takes them.
            if kind != nil, seq >= firstOfKind { hasAcked = true }
            return nil
        }
        let delay = now - inFlight[index].sentAt
        inFlight.removeFirst(index + 1)
        hasAcked = true
        if let current = baseline, delay > current.delay, now - current.at < Self.baselineLifetime {
            return delay - current.delay
        }
        baseline = (delay, now)
        return 0
    }

    /// Call when the network has taken a frame. For a client that never acks, that is the only
    /// sign of how the link is doing. Returns how long the frame waited.
    mutating func handedOff(seq: UInt32, now: TimeInterval) -> TimeInterval? {
        guard !hasAcked, let index = inFlight.lastIndex(where: { $0.seq == seq }) else { return nil }
        let delay = now - inFlight[index].sentAt
        inFlight.removeFirst(index + 1)
        return delay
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

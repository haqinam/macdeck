import XCTest
@testable import MacDeckAgent

final class KeeperTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Feeds one sighting every 15 seconds and returns what the keeper did each time.
    private func run(_ sightings: [Keeper.Sighting], memory: inout Keeper.Memory) -> [Keeper.Action] {
        var actions: [Keeper.Action] = []
        for (index, sighting) in sightings.enumerated() {
            actions.append(Keeper.decide(sighting, at: start + Double(index) * 15, memory: &memory))
        }
        return actions
    }

    func testOpensAMissingAppAfterHalfAMinute() {
        var memory = Keeper.Memory()
        XCTAssertEqual(run([.answering, .missing, .missing, .missing, .answering], memory: &memory), [.wait, .wait, .wait, .open, .wait])
    }

    func testAnUpdateDoesNotCountAsACrash() {
        var memory = Keeper.Memory()
        XCTAssertFalse(run([.answering, .missing, .answering, .missing, .missing, .answering], memory: &memory).contains(.open))
    }

    func testReplacesAFrozenAppOnlyAfterThreeMinutesAndNotAgainAtOnce() {
        var memory = Keeper.Memory()
        let actions = run(Array(repeating: .silent, count: 40), memory: &memory)
        XCTAssertEqual(actions.firstIndex(of: .replace), 12)
        XCTAssertEqual(actions.filter { $0 == .replace }.count, 1)
    }

    func testHoldsOffWhileTheMacIsOverloaded() {
        XCTAssertTrue(Keeper.isOverloaded(load: 87, cores: 16))
        XCTAssertFalse(Keeper.isOverloaded(load: 12, cores: 16))
    }

    func testForgetsWhatItSawBeforeSleep() {
        var memory = Keeper.Memory()
        XCTAssertEqual(Keeper.decide(.missing, at: start, memory: &memory), .wait)
        XCTAssertEqual(Keeper.decide(.missing, at: start + 3600, memory: &memory), .wait)
        XCTAssertEqual(Keeper.decide(.missing, at: start + 3630, memory: &memory), .open)
    }
}

final class ReachabilityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func levels(_ facts: Reachability.Facts) -> [String: Reachability.Item.Level] {
        Dictionary(uniqueKeysWithValues: Reachability(facts, now: now).items.map { ($0.id, $0.level) })
    }

    func testNamesWhatCanCutTheMacOff() {
        var facts = Reachability.Facts()
        facts.hasFileVault = true
        facts.installsUpdates = true
        facts.isOnPower = false
        facts.keyExpiry = now + 86_400 * 10
        XCTAssertEqual(levels(facts), ["login": .good, "restart": .warning, "updates": .warning, "tailscale": .warning, "power": .warning])
    }

    func testIsCalmWhenAllIsWell() {
        var facts = Reachability.Facts()
        facts.hasFileVault = false
        facts.logsInByItself = true
        facts.installsUpdates = false
        facts.keyExpiry = now + 86_400 * 90
        XCTAssertTrue(levels(facts).values.allSatisfy { $0 == .good })
    }

    func testReadsTailscalesExpiry() {
        let running: [String: Any] = ["BackendState": "Running", "Self": ["KeyExpiry": "2027-06-11T01:16:00Z"]]
        XCTAssertNotNil(TailscaleDiscovery.signIn(from: running)?.expiry)
        XCTAssertNotNil(TailscaleDiscovery.signIn(from: ["BackendState": "Running", "Self": [:] as [String: Any]]))
        XCTAssertNil(TailscaleDiscovery.signIn(from: ["BackendState": "Stopped"]))
    }

    func testTheCheckCountsAsOnOnlyWhileItRuns() {
        let now = Date()
        XCTAssertTrue(Keeper.isRunning(lastRun: now.addingTimeInterval(-20), now: now))
        XCTAssertFalse(Keeper.isRunning(lastRun: now.addingTimeInterval(-120), now: now))
        XCTAssertFalse(Keeper.isRunning(lastRun: nil, now: now))
    }
}

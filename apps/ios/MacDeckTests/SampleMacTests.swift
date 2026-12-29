import XCTest
@testable import MacDeck

/// The sample goes through the same code as a real Mac, so these also cover pairing-free requests end to end.
final class SampleMacTests: XCTestCase {
    private var sample: SampleMac!
    private var mac: SavedMac!
    private var address: URL!

    override func setUp() async throws {
        sample = SampleMac()
        let started = await sample.server.start()
        address = try XCTUnwrap(started)
        mac = SavedMac(name: SampleMac.name, token: sample.server.token, addresses: [address], lastWorking: address)
    }

    override func tearDown() { sample.server.stop() }

    private var remote: MacRemote { MacRemote(address: address, token: mac.token) }

    func testOnlyAnswersThisApp() async {
        let stranger = SavedMac(name: "", token: "guess", addresses: [], lastWorking: nil)
        let isRejected = await MacFinder.isTokenRejected(stranger, at: address)
        XCTAssertTrue(isRejected)
        let isKnown = await MacFinder.isTokenRejected(mac, at: address)
        XCTAssertFalse(isKnown)
        XCTAssertEqual(address.host(), "127.0.0.1")
    }

    func testFilesGoBothWays() async throws {
        let home = try await remote.folder(at: nil)
        XCTAssertEqual(home.entries.map(\.name), ["Desktop", "Documents", "Downloads", "Pictures"])
        let file = FileManager.default.temporaryDirectory.appending(path: "sent.txt")
        try Data("hello".utf8).write(to: file)
        let path = try await remote.upload(file, named: "sent.txt", to: home.path + "/Downloads") { _ in }
        let folder = try await remote.folder(at: home.path + "/Downloads")
        let sent = try XCTUnwrap(folder.entries.first { $0.path == path })
        let copy = try await remote.download(sent) { _ in }
        XCTAssertEqual(try Data(contentsOf: copy), Data("hello".utf8))
    }

    func testStaysInItsOwnFolder() async {
        for path in ["/", "/etc", "/Users/sample/../../etc", "/Users/sample/Documents/../../.."] {
            do {
                _ = try await remote.folder(at: path)
                XCTFail("Listed \(path)")
            } catch {}
        }
    }

    func testCommands() async throws {
        let known = try await remote.run("echo hi")
        XCTAssertEqual(known, .init(exitCode: 0, stdout: "hi", stderr: ""))
        let unknown = try await remote.run("rm -rf /")
        XCTAssertEqual(unknown.exitCode, 127)
    }

    func testDrawsQuickly() {
        let desktop = SampleDesktop()
        _ = desktop.picture()
        let start = Date.now
        for _ in 0..<5 { XCTAssertGreaterThan(desktop.picture().count, 50_000) }
        print("PICTURE took \(Int(Date.now.timeIntervalSince(start) * 200)) ms")
    }

    func testKeysTypeWhatTheyShow() {
        XCTAssertEqual(KeyMap.text(for: "KeyA", isShifted: false), "a")
        XCTAssertEqual(KeyMap.text(for: "KeyA", isShifted: true), "A")
        XCTAssertEqual(KeyMap.text(for: "Digit1", isShifted: true), "!")
        XCTAssertEqual(KeyMap.text(for: "Slash", isShifted: true), "?")
        XCTAssertNil(KeyMap.text(for: "ArrowUp", isShifted: false))
        XCTAssertNil(KeyMap.text(for: "Enter", isShifted: false))
    }
}

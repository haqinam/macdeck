import XCTest
@testable import MacDeckAgent

final class AuthManagerTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func isRateLimited(_ result: Result<ConnectedSession, PairError>) -> Bool {
        if case .failure(.rateLimited) = result { return true }
        return false
    }

    func testReconnectingFromANewPortDoesNotResetTheLimit() {
        let auth = AuthManager(customPin: "123456", storageDirectory: directory)
        for port in 1...8 { _ = auth.pair(pin: "wrong", deviceName: "x", remoteAddress: "100.64.0.9:\(50_000 + port)") }
        XCTAssertTrue(isRateLimited(auth.pair(pin: "123456", deviceName: "x", remoteAddress: "100.64.0.9:60000")))
    }

    func testAnotherDeviceCanStillPair() {
        let auth = AuthManager(customPin: "123456", storageDirectory: directory)
        for port in 1...8 { _ = auth.pair(pin: "wrong", deviceName: "x", remoteAddress: "100.64.0.9:\(50_000 + port)") }
        guard case .success = auth.pair(pin: "123456", deviceName: "Duo", remoteAddress: "100.64.0.10:50000") else {
            return XCTFail("expected pairing to succeed")
        }
    }

    func testPinWorksOnce() {
        let auth = AuthManager(storageDirectory: directory)
        let pin = auth.pairingPin
        guard case .success = auth.pair(pin: pin, deviceName: "Duo", remoteAddress: "100.64.0.9:1") else {
            return XCTFail("expected pairing to succeed")
        }
        guard case .failure = auth.pair(pin: pin, deviceName: "Other", remoteAddress: "100.64.0.10:1") else {
            return XCTFail("a used PIN must not pair a second device")
        }
    }

    func testHostKeyDropsThePort() {
        XCTAssertEqual(AuthManager.hostKey(from: "100.64.0.9:51234"), "100.64.0.9")
        XCTAssertEqual(AuthManager.hostKey(from: "fd7a:115c:a1e0::1.51234"), "fd7a:115c:a1e0::1")
    }
}

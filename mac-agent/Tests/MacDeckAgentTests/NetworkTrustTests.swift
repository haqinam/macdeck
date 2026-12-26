import Network
import XCTest
@testable import MacDeckAgent

final class NetworkTrustTests: XCTestCase {
    private func isPrivate(_ host: String) -> Bool {
        NetworkTrust.isPrivate(.hostPort(host: NWEndpoint.Host(host), port: 9455))
    }

    func testTrustsTailscaleAndThisMac() {
        for host in ["127.0.0.1", "::1", "100.64.0.1", "100.127.255.254", "fd7a:115c:a1e0::1"] {
            XCTAssertTrue(isPrivate(host), host)
        }
    }

    func testDoesNotTrustOtherNetworks() {
        for host in ["192.168.1.4", "10.0.0.2", "100.128.0.1", "100.63.0.1", "8.8.8.8", "fd00::1", "fe80::1"] {
            XCTAssertFalse(isPrivate(host), host)
        }
    }
}

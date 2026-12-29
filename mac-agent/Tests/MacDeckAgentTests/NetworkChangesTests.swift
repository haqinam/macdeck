import XCTest
@testable import MacDeckAgent

final class NetworkChangesTests: XCTestCase {
    private let home = NetworkChanges.Addresses(lan: "192.168.1.5", tailscale: "100.64.0.5")
    private let away = NetworkChanges.Addresses(lan: "10.0.0.7", tailscale: "100.64.0.5")

    /// Asking Tailscale makes macOS report a change. That report must not lead to asking again.
    func testItsOwnReportsAreIgnored() {
        var changes = NetworkChanges()
        XCTAssertEqual(changes.reported(home, at: 0), .check)
        changes.checked(home, at: 1)
        for second in 2..<1000 { XCTAssertEqual(changes.reported(home, at: Double(second)), .ignore) }
    }

    func testANewAddressIsChecked() {
        var changes = NetworkChanges()
        changes.checked(home, at: 0)
        XCTAssertEqual(changes.reported(away, at: 100), .check)
    }

    /// An address that flips with every check could start the same loop in another way.
    func testAFlickeringAddressIsCheckedOnceAMinute() {
        var changes = NetworkChanges()
        changes.checked(home, at: 0)
        XCTAssertEqual(changes.reported(away, at: 10), .lookAgain(after: 50))
        XCTAssertEqual(changes.reported(away, at: 11), .ignore)
        XCTAssertEqual(changes.reported(away, at: 60), .check)
    }
}

import XCTest

/// Answers a question from the Mac with a button on its notification, while MacDeck is closed.
/// `scripts/test-answering.sh` runs it next to a real Mac app and sends the notification.
final class AnswerFromNotificationTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    /// Only against a Mac app started for testing. The usual port may belong to someone's own MacDeck.
    func testAllowsFromANotification() throws {
        guard let mac = ProcessInfo.processInfo.environment["MACDECK_ADDRESS"] else { throw XCTSkip("Run scripts/test-answering.sh") }
        app.launch()
        app.buttons["Enter Address Instead"].tap()
        let address = app.textFields["Tailscale name or address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText(mac)
        let code = app.textFields["6-digit code"]
        code.tap()
        code.typeText("424242")
        app.buttons["Pair"].tap()

        // MacDeck asks for notifications once it is connected to a Mac that can send them.
        let permission = springboard.alerts.buttons["Allow"]
        // A simulator that was just started can take a minute and a half before it handles notifications at all.
        if !permission.waitForExistence(timeout: 120) {
            print("SCREEN app: \(app.debugDescription)")
            print("SCREEN springboard alerts: \(springboard.alerts.debugDescription)")
            XCTFail("MacDeck didn't ask to send notifications")
        }
        permission.tap()
        sleep(2)
        app.terminate()

        // The script waits for this line, and sends it now.
        print("READY FOR A NOTIFICATION")
        let notification = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'NotificationShortLookView' OR label CONTAINS 'microphone'")).firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 180), "No notification")
        notification.press(forDuration: 1.5)
        let allow = springboard.buttons["Allow"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The notification has no Allow button")
        XCTAssertTrue(springboard.buttons["Don't Allow"].firstMatch.exists)
        allow.tap()
        // The app answers in the background, without coming to the front. On a slow machine its start alone takes a while.
        // If something went wrong it says so in a second notification, which is also how a made-up question ends.
        let problem = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Not answered' OR label CONTAINS 'Already answered'")).firstMatch
        print("AFTER ALLOW: \(problem.waitForExistence(timeout: 40) ? problem.label : "no second notification")")
        XCTAssertNotEqual(app.state, .runningForeground)
    }
}

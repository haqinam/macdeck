import XCTest

/// Answers a question from the Mac with a button on its notification, while MacDeck is closed.
/// `scripts/test-answering.sh` runs it next to a real Mac app and sends the notification.
final class AnswerFromNotificationTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    func testAllowsFromANotification() {
        app.launch()
        app.buttons["Enter Address Instead"].tap()
        let address = app.textFields["Tailscale name or address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText("localhost:9455")
        let code = app.textFields["6-digit code"]
        code.tap()
        code.typeText("424242")
        app.buttons["Pair"].tap()

        // MacDeck asks for notifications once it is connected to a Mac that can send them.
        let permission = springboard.alerts.buttons["Allow"]
        XCTAssertTrue(permission.waitForExistence(timeout: 40), "MacDeck didn't ask to send notifications")
        permission.tap()
        sleep(2)
        app.terminate()

        // The script sends it now.
        let notification = springboard.otherElements["NotificationShortLookView"].firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 90), "No notification")
        notification.press(forDuration: 1.5)
        let allow = springboard.buttons["Allow"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The notification has no Allow button")
        XCTAssertTrue(springboard.buttons["Don't Allow"].firstMatch.exists)
        allow.tap()
        // The app answers in the background, without coming to the front.
        sleep(12)
        XCTAssertNotEqual(app.state, .runningForeground)
    }
}

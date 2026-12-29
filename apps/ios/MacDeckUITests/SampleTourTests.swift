import XCTest

/// Walks through the sample Mac and keeps a picture of each stop. `scripts/shots.sh` turns them into App Store screenshots.
final class SampleTourTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func press(_ label: String) {
        let button = app.buttons[label].firstMatch
        if !button.waitForExistence(timeout: 8) {
            keep("missing \(label)")
            print("SCREEN \(app.debugDescription)")
            XCTFail("No \(label)")
        }
        button.tap()
    }

    func testTour() throws {
        app.launch()
        sleep(3)
        keep("0-welcome")
        press("Try a Sample Mac")
        XCTAssertTrue(app.images["Your Mac's screen"].firstMatch.waitForExistence(timeout: 15) || app.otherElements["Your Mac's screen"].exists)
        sleep(9)
        keep("1-stage")
        print("SCREEN \(app.debugDescription)")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        keep("2-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
    }
}

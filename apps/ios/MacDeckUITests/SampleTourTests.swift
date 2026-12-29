import XCTest

/// Walks through the sample Mac and keeps a picture of each stop. `scripts/shots.sh` turns them into App Store screenshots.
final class SampleTourTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Goes on without it, so one missing button doesn't cost the pictures after it.
    @discardableResult private func press(_ label: String) -> Bool {
        let button = app.buttons[label].firstMatch
        guard button.waitForExistence(timeout: 8), button.isHittable else {
            print("SCREEN without \(label): \(app.debugDescription)")
            XCTFail("No \(label)")
            return false
        }
        button.tap()
        return true
    }

    func testTour() throws {
        app.launch()
        sleep(3)
        keep("0-welcome")
        guard press("Try a Sample Mac") else { return }
        sleep(9)
        keep("1-stage")

        if press("Keyboard") {
            sleep(2)
            keep("2-keyboard")
            press("Keyboard")
            sleep(2)
        }

        if press("Controls") {
            sleep(2)
            keep("3-controls")
            for _ in 0..<3 where !app.buttons["Files"].firstMatch.isHittable { app.swipeUp() }
            if press("Files") {
                sleep(2)
                app.staticTexts["Documents"].firstMatch.tap()
                sleep(2)
                keep("4-files")
                press("Close")
                sleep(2)
            }
            if app.buttons["Controls"].firstMatch.value as? String == "Showing" { press("Controls") }
            sleep(2)
        }

        if press("Ask Your Mac") {
            sleep(2)
            let request = app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@", [
                XCUIElement.ElementType.textView.rawValue, XCUIElement.ElementType.textField.rawValue
            ])).firstMatch
            if request.waitForExistence(timeout: 5) {
                request.tap()
                request.typeText("Put my screenshots in a folder")
                press("Send")
                if app.buttons["Allow"].firstMatch.waitForExistence(timeout: 20) {
                    sleep(1)
                    keep("5-ask")
                    press("Allow")
                }
                sleep(12)
                keep("6-done")
            }
        }

        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        keep("7-landscape")
        XCUIDevice.shared.orientation = .portrait
    }
}

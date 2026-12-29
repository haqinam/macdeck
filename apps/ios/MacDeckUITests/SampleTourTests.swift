import StoreKitTest
import XCTest

/// Walks through the sample Mac and keeps a picture of each stop. `scripts/shots.sh` turns them into App Store screenshots.
final class SampleTourTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    /// Every screen, because an iPhone Duo has two.
    private func keep(_ name: String) {
        for (index, screen) in XCUIScreen.screens.enumerated() {
            let picture = XCTAttachment(screenshot: screen.screenshot())
            picture.name = index == 0 ? name : "\(name)-screen\(index + 1)"
            picture.lifetime = .keepAlways
            add(picture)
        }
    }

    /// Folds an iPhone Duo, 180 degrees being flat. Looked up by name, because older Xcodes don't have it.
    private func fold(to degrees: Double) -> Bool {
        guard XCUIDevice.shared.responds(to: NSSelectorFromString("hinge")),
              let hinge = XCUIDevice.shared.value(forKey: "hinge") as? NSObject,
              hinge.responds(to: NSSelectorFromString("setAngle:")) else { return false }
        hinge.setValue(degrees * .pi / 180, forKey: "angle")
        sleep(3)
        return true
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

        if fold(to: 120) {
            keep("1-half")
            _ = fold(to: 0)
            keep("1-closed")
            _ = fold(to: 180)
        }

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
                app.navigationBars.buttons.firstMatch.tap()
                sleep(2)
                press("Close")
                sleep(2)
            }
            if app.buttons["Controls"].firstMatch.value as? String == "Showing" { press("Controls") }
            sleep(2)
        }

        if press("Ask Your Mac") {
            sleep(2)
            // By its hint, because the view that takes the Mac's typing is a text view too.
            let request = app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@ AND placeholderValue != nil AND placeholderValue != ''", [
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
        // The strip of buttons hides by itself after four seconds.
        sleep(8)
        keep("7-landscape")
        XCUIDevice.shared.orientation = .portrait
    }

    /// The purchase screen, which App Review wants to see for each purchase.
    func testUnlockPicture() throws {
        let products = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../MacDeckTests/MacDeck.storekit").standardized
        let store = try SKTestSession(contentsOf: products)
        store.disableDialogs = true
        store.clearTransactions()
        app.launch()
        guard press("Try a Sample Mac") else { return }
        sleep(6)
        guard press("Controls") else { return }
        sleep(2)
        for _ in 0..<4 where !app.buttons["Settings"].firstMatch.isHittable { app.swipeUp() }
        guard press("Settings") else { return }
        sleep(2)
        let unlock = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unlock MacDeck'")).firstMatch
        for _ in 0..<4 where !unlock.isHittable { app.swipeUp() }
        unlock.tap()
        XCTAssertTrue(app.buttons["Start 3-Day Trial"].firstMatch.waitForExistence(timeout: 20))
        sleep(1)
        keep("8-unlock")
    }
}

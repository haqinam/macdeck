import StoreKitTest
import XCTest

/// Walks through the sample Mac and keeps a picture of each stop. `scripts/shots.sh` turns them into App Store screenshots.
final class SampleTourTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    /// The app's own picture, because an iPhone Duo has two screens and refuses one of the screen that's off.
    private func keep(_ name: String) {
        let picture = XCUIScreen.screens.count > 1
            ? XCTAttachment(image: upright(app.screenshot().image), quality: .original)
            : XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// An open Duo's picture comes out on its side when the app is wider than it is tall.
    /// Asks the window, because the app itself still gives its upright size.
    private func upright(_ image: UIImage) -> UIImage {
        let frame = app.windows.firstMatch.frame.size
        let turn = (frame.width > frame.height) != (image.size.width > image.size.height)
        let size = turn ? CGSize(width: image.size.height, height: image.size.width) : image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            if turn {
                context.cgContext.translateBy(x: size.width, y: 0)
                context.cgContext.rotate(by: .pi / 2)
            }
            image.draw(at: .zero)
        }
    }

    /// The strip of buttons hides by itself after four seconds on an open screen. Waits for that and brings it back,
    /// so it can't go away halfway through a press.
    private func showStrip() {
        let show = app.buttons["Show controls"].firstMatch
        if show.waitForExistence(timeout: 6) { show.tap() }
    }

    /// 9:41 this morning on the sample Mac too, like the status bar in `scripts/shots.sh`.
    private func launch() {
        let time = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: .now) ?? .now
        app.launchEnvironment["MACDECK_SAMPLE_TIME"] = String(time.timeIntervalSince1970)
        app.launch()
    }

    /// Drags inside the list of controls, between two columns so it doesn't move a slider.
    private func scrollControls(to label: String) {
        let list = app.scrollViews.containing(NSPredicate(format: "label == 'Next'")).firstMatch
        for _ in 0..<8 where !app.buttons[label].firstMatch.isHittable {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.49, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.49, dy: 0.35)))
            usleep(400_000)
        }
    }

    /// Folds an iPhone Duo, 180 degrees being flat. Looked up by name, because older Xcodes don't have it.
    private func fold(to degrees: Double) -> Bool {
        guard XCUIDevice.shared.responds(to: NSSelectorFromString("hinge")),
              let hinge = XCUIDevice.shared.value(forKey: "hinge") as? NSObject,
              hinge.responds(to: NSSelectorFromString("setAngle:")) else {
            print("FOLD: no hinge")
            return false
        }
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
        launch()
        // A new Duo starts closed.
        if fold(to: 0) {
            keep("0-closed")
            _ = fold(to: 180)
        }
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

        showStrip()
        if press("Keyboard") {
            sleep(2)
            keep("2-keyboard")
            press("Keyboard")
            sleep(2)
        }

        showStrip()
        if press("Controls") {
            sleep(2)
            keep("3-controls")
            scrollControls(to: "Files")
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

        showStrip()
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
        launch()
        _ = fold(to: 180)
        guard press("Try a Sample Mac") else { return }
        sleep(6)
        showStrip()
        guard press("Controls") else { return }
        sleep(2)
        scrollControls(to: "Settings")
        sleep(1)
        guard press("Settings") else { return }
        // A tap while the list still moves only stops it.
        if !app.navigationBars["Settings"].waitForExistence(timeout: 5) { press("Settings") }
        // The first row, so there's nothing to scroll.
        let unlock = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Unlock MacDeck'")).firstMatch
        guard unlock.waitForExistence(timeout: 8) else {
            print("SCREEN without the unlock: \(app.debugDescription)")
            keep("8-settings")
            return XCTFail("No Unlock MacDeck")
        }
        unlock.tap()
        XCTAssertTrue(app.buttons["Start 3-Day Trial"].firstMatch.waitForExistence(timeout: 20))
        sleep(1)
        keep("8-unlock")
    }
}

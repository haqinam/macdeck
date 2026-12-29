import UserNotifications
import XCTest
@testable import MacDeck

final class AlertTests: XCTestCase {
    @MainActor func testOnlyYesNeedsTheOwner() throws {
        let question = try XCTUnwrap(Alerts.categories.first { $0.identifier == "dialog.yesno" })
        XCTAssertEqual(question.actions.map(\.title), ["Allow", "Don't Allow"])
        XCTAssertTrue(question.actions[0].options.contains(.authenticationRequired))
        XCTAssertFalse(question.actions[1].options.contains(.authenticationRequired))
        // Opening the app would lose the point of answering from the Lock Screen.
        XCTAssertTrue(question.actions.allSatisfy { !$0.options.contains(.foreground) })
        XCTAssertTrue(try XCTUnwrap(Alerts.categories.first { $0.identifier == "dialog.open" }).actions.isEmpty)
    }

    func testNeverHidesAnAnswerThatWasNotTaken() {
        XCTAssertNil(DialogAnswer.Outcome(status: 200).problem)
        for status in [0, 401, 404, 409, 410, 423, 500] { XCTAssertNotNil(DialogAnswer.Outcome(status: status).problem) }
    }

    func testReadsWhatTheMacSends() throws {
        let json = #"[{"id":"a","title":"“Terminal” would like to access files","detail":"","buttons":[{"id":0,"title":"Don’t Allow"},{"id":1,"title":"Allow"}],"canAnswer":true,"allow":1,"deny":0,"askedAt":1},{"id":"b","title":"Password","detail":"","buttons":[],"canAnswer":false,"askedAt":1}]"#
        let dialogs = try JSONDecoder().decode([MacDialog].self, from: Data(json.utf8))
        XCTAssertEqual(dialogs[0].allow, 1)
        XCTAssertNil(dialogs[1].allow)
    }
}

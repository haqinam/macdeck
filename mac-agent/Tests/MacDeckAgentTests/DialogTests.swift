import CryptoKit
import XCTest
@testable import MacDeckAgent

final class DialogTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func dialog(id: String = "1", _ buttons: [String], source: DialogSource = .permissions,
                        texts: [String] = ["“Terminal” would like to access files in your Documents folder."]) -> MacDialog {
        MacDialog(id: id, texts: texts, buttons: buttons, source: source, askedAt: start)
    }

    func testRecognizesAPlainQuestion() {
        for no in ["Don’t Allow", "Don't Allow", "Deny"] {
            let asked = dialog([no, "Allow"])
            XCTAssertTrue(asked.isYesOrNo)
            XCTAssertEqual(asked.deny, 0)
            XCTAssertEqual(asked.allow, 1)
        }
    }

    func testKeepsPositionsWhenAButtonHasNoName() {
        let asked = dialog(["", "Allow", "Deny"])
        XCTAssertEqual(asked.buttons.map(\.id), [1, 2])
        XCTAssertEqual(asked.allow, 1)
    }

    func testNeverGuessesWhatAButtonMeans() {
        XCTAssertFalse(dialog(["Nicht erlauben", "Erlauben"]).isYesOrNo)
        XCTAssertFalse(dialog(["Allow Once", "Allow", "Don’t Allow"]).isYesOrNo)
        XCTAssertFalse(dialog(["Open System Settings", "Deny"]).isYesOrNo)
        XCTAssertFalse(dialog(["OK"]).isYesOrNo)
        XCTAssertFalse(dialog(["Don’t Allow", "Allow"], texts: []).isYesOrNo)
    }

    func testPasswordsAreForPeople() {
        let asked = dialog(["Deny", "Allow"], source: .password)
        XCTAssertFalse(asked.canAnswer)
        XCTAssertFalse(asked.isYesOrNo)
    }

    func testLeavesOutAHeadingThatIsSaidAgain() {
        let asked = dialog(["Cancel", "OK"], source: .password, texts: ["osascript", "osascript wants to make changes."])
        XCTAssertEqual(asked.title, "osascript wants to make changes.")
        XCTAssertEqual(asked.detail, "")
    }

    func testOnlySystemProgramsAreBelieved() {
        XCTAssertEqual(DialogSource(path: "/System/Library/CoreServices/UserNotificationCenter.app/Contents/MacOS/UserNotificationCenter"), .permissions)
        XCTAssertNil(DialogSource(path: "/Applications/UserNotificationCenter.app/Contents/MacOS/UserNotificationCenter"))
    }

    func testWaitsLongerWhileSomeoneIsAtTheMac() {
        var alerts = DialogAlerts()
        let asked = [dialog(["Deny", "Allow"])]
        XCTAssertTrue(alerts.update(asked, idle: 5, now: start + 5).send.isEmpty)
        XCTAssertEqual(alerts.update(asked, idle: 5, now: start + 11).send.count, 1)
        XCTAssertTrue(alerts.update(asked, idle: 5, now: start + 12).send.isEmpty)
    }

    func testTellsAtOnceWhenNobodyIsThere() {
        var alerts = DialogAlerts()
        let asked = [dialog(["Deny", "Allow"])]
        XCTAssertTrue(alerts.update(asked, idle: 600, now: start + 1).send.isEmpty)
        XCTAssertEqual(alerts.update(asked, idle: 600, now: start + 2).send.count, 1)
    }

    func testTakesBackOnlyWhatItSent() {
        var alerts = DialogAlerts()
        _ = alerts.update([dialog(id: "a", ["Deny", "Allow"])], idle: 600, now: start + 2)
        XCTAssertEqual(alerts.update([], idle: 600, now: start + 3).withdraw, ["a"])
        XCTAssertTrue(alerts.update([], idle: 600, now: start + 4).withdraw.isEmpty)
        _ = alerts.update([dialog(id: "b", ["Deny", "Allow"])], idle: 600, now: start)
        XCTAssertTrue(alerts.update([], idle: 600, now: start + 1).withdraw.isEmpty)
    }
}

final class PushTests: XCTestCase {
    func testSignsLikeAppleAsks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertFalse(PushSender(directory: folder).isReady)

        let key = P256.Signing.PrivateKey()
        try key.pemRepresentation.write(to: folder.appendingPathComponent("key.p8"), atomically: true, encoding: .utf8)
        try JSONEncoder().encode(PushSender.Settings(keyFile: "key.p8", keyID: "K", teamID: "T", topic: "app"))
            .write(to: folder.appendingPathComponent("push.json"))
        let sender = PushSender(directory: folder)
        XCTAssertTrue(sender.isReady)

        let now = Date(timeIntervalSince1970: 1_000_000)
        let token = try XCTUnwrap(sender.authorization(now: now))
        XCTAssertEqual(sender.authorization(now: now + 60), token)
        XCTAssertNotEqual(sender.authorization(now: now + 3000), token)

        let parts = token.split(separator: ".").map(String.init)
        XCTAssertEqual(parts.count, 3)
        var signature = parts[2].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while signature.count % 4 != 0 { signature += "=" }
        let raw = try XCTUnwrap(Data(base64Encoded: signature))
        XCTAssertTrue(key.publicKey.isValidSignature(try .init(rawRepresentation: raw), for: Data("\(parts[0]).\(parts[1])".utf8)))
    }

    func testOnlyPlainQuestionsGetButtons() {
        func category(_ buttons: [String]) -> String? {
            let dialog = MacDialog(id: "1", texts: ["Question"], buttons: buttons, source: .permissions, askedAt: Date())
            return (PushSender.alert(for: dialog, on: "Mac")["aps"] as? [String: Any])?["category"] as? String
        }
        XCTAssertEqual(category(["Don’t Allow", "Allow"]), "dialog.yesno")
        XCTAssertEqual(category(["Open System Settings", "Deny"]), "dialog.open")
    }
}

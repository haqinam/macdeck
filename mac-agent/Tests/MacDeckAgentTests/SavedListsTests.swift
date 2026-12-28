import XCTest
@testable import MacDeckAgent

final class SavedListsTests: XCTestCase {
    func testKeepsListsPrivatelyAcrossRestarts() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertNil(SavedLists(directory: folder).load())

        let content = SavedLists.Content(replies: ["continue"], commands: [.init(name: "Disk", command: "df -h /")])
        try SavedLists(directory: folder).save(content)
        XCTAssertEqual(SavedLists(directory: folder).load(), content)

        let attributes = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("lists.json").path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }
}

import XCTest
@testable import MacDeckAgent

final class AssistantTests: XCTestCase {
    private func task() -> AssistantStatus.Task {
        .init(id: "t", request: "Tidy my desktop", place: .init(id: "s", name: "This Mac", isThisMac: true), state: .starting)
    }

    func testOffersOnlyDesktopsThatAreReady() {
        let output = #"{"vms":[{"id":"a","kind":"local","display_name":"local","linked_sandbox":"mine"},{"id":"b","kind":"multipass","display_name":"spare","linked_sandbox":""}]}"#
        XCTAssertEqual(NocaReport.places(from: output), [.init(id: "mine", name: "This Mac", isThisMac: true)])
        XCTAssertEqual(NocaReport.places(from: "no registered vms"), [])
    }

    func testReadsThePlanAndWhichStepIsNext() {
        var task = task()
        let output = #"{"status":"running","plan":{"steps":[{"id":"1","description":"Look"},{"id":"2","description":"Move"},{"id":"3","description":"Check"}]},"steps":[{"step_id":"1","status":"completed"}],"requests":[],"final":null}"#
        XCTAssertTrue(NocaReport.apply(output, workingOn: "2", to: &task))
        XCTAssertEqual(task.state, .working)
        XCTAssertEqual(task.steps.map(\.state), [.done, .working, .waiting])
    }

    func testShowsEverythingAnApprovalWouldAllow() {
        var task = task()
        let output = #"{"status":"awaiting_input","plan":null,"steps":[],"requests":[{"id":"old","kind":"input","status":"consumed","payload":{"question":"?"}},{"id":"r","kind":"input","status":"pending","payload":{"question":"Approve?","approvals":[{"tool":"terminal","args":{"command":"run","shell_command":"rm -r ~/Old","timeout":300}},{"tool":"computer_action","args":{"actions":[{"action":"type_text","text":"hello"},{"action":"hotkey","keys":["cmd","s"]}]}}]}}]}"#
        XCTAssertTrue(NocaReport.apply(output, workingOn: nil, to: &task))
        XCTAssertEqual(task.ask?.id, "r")
        let actions = task.ask?.actions ?? []
        XCTAssertEqual(actions.map(\.title), ["Run a command", "Type, then Press cmd + s"])
        XCTAssertTrue(actions[0].detail.hasPrefix("rm -r ~/Old"))
        XCTAssertTrue(actions[1].detail.contains("hello"))
        // Commands can never be allowed ahead of time.
        XCTAssertEqual(actions.map(\.kind), [nil, .pointer])
    }

    func testReportsWhatWasNotDone() {
        var task = task()
        let output = #"{"status":"failed","plan":{"steps":[]},"steps":[],"requests":[],"final":{"conclusion":"Two of three moved.","requirements":[{"status":"satisfied","reason":"Moved"},{"status":"unmet","reason":"One file was locked"}]}}"#
        XCTAssertTrue(NocaReport.apply(output, workingOn: nil, to: &task))
        XCTAssertTrue(task.isOver)
        XCTAssertEqual(task.answer, "Two of three moved.")
        XCTAssertEqual(task.unmet, ["One file was locked"])
    }

    func testIgnoresWhatIsNotAReport() {
        var task = task()
        XCTAssertFalse(NocaReport.apply("noca-agent: task_not_found", workingOn: nil, to: &task))
        XCTAssertFalse(NocaReport.apply(#"{"status":"something new"}"#, workingOn: nil, to: &task))
        XCTAssertEqual(task, self.task())
    }

    func testFollowsTheNewestEvent() {
        let output = #"{"events":[{"seq":4,"kind":"audit","data":{"event":"model_request","phase":"executor","step_id":"2"}},{"seq":9,"kind":"audit","data":{"event":"tool_started","tool":"browser","arguments":{"command":"navigate","url":"https://example.com"},"step_id":"2"}}]}"#
        let progress = NocaReport.progress(from: output, after: 3)
        XCTAssertEqual(progress.cursor, 9)
        XCTAssertEqual(progress.doing, "Open a web page")
        XCTAssertEqual(progress.stepID, "2")
        XCTAssertEqual(NocaReport.progress(from: "", after: 3).cursor, 3)
    }
}

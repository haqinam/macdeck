import Foundation

/// What devices show about "Ask Your Mac". Sent as it is, so its names are part of the protocol.
struct AssistantStatus: Codable, Equatable {
    /// A desktop NOCA is set up to work on: this Mac, or a separate virtual machine.
    struct Place: Codable, Equatable {
        let id: String
        let name: String
        let isThisMac: Bool
    }

    struct Step: Codable, Equatable {
        enum State: String, Codable { case waiting, working, done, failed }
        let id: String
        let title: String
        var state: State
    }

    struct Action: Codable, Equatable {
        /// The kinds a person may allow for the rest of a task. Everything else asks every time.
        enum Kind: String, Codable { case pointer, browser }
        let title: String
        let detail: String
        let kind: Kind?
    }

    /// Something NOCA waits for: an answer, or permission when there are actions.
    struct Ask: Codable, Equatable {
        let id: String
        let question: String
        let actions: [Action]
    }

    struct Task: Codable, Equatable {
        enum State: String, Codable { case starting, working, asking, pausing, paused, done, failed, stopped }
        let id: String
        let request: String
        let place: Place
        var state: State
        var steps: [Step] = []
        var doing = ""
        var ask: Ask?
        var answer = ""
        /// What it couldn't do or confirm, in its own words.
        var unmet: [String] = []
        var problem = ""
        /// NOCA stopped answering, so nobody can say whether it still works on this.
        var isLost = false

        var isOver: Bool { state == .done || state == .failed || state == .stopped }
    }

    var places: [Place] = []
    var task: Task?
}

/// Reads what the `noca` command prints.
enum NocaReport {
    static func places(from output: String) -> [AssistantStatus.Place] {
        let machines = object(output)?["vms"] as? [[String: Any]] ?? []
        return machines.compactMap { machine in
            guard let sandbox = machine["linked_sandbox"] as? String, !sandbox.isEmpty else { return nil }
            let isThisMac = machine["kind"] as? String == "local"
            let name = machine["display_name"] as? String ?? ""
            return .init(id: sandbox, name: isThisMac ? "This Mac" : name.isEmpty ? sandbox : name, isThisMac: isThisMac)
        }
    }

    /// Updates a task from `noca task status`. False if the output isn't a status.
    static func apply(_ output: String, workingOn stepID: String?, to task: inout AssistantStatus.Task) -> Bool {
        guard let report = object(output), let status = report["status"] as? String, let state = state(status) else { return false }
        task.state = state
        task.isLost = false
        task.problem = status == "interrupted" ? "Something interrupted it. It can pick up where it left off." : ""

        var results: [String: String] = [:]
        for result in report["steps"] as? [[String: Any]] ?? [] {
            if let id = result["step_id"] as? String { results[id] = result["status"] as? String }
        }
        let plan = (report["plan"] as? [String: Any])?["steps"] as? [[String: Any]] ?? []
        task.steps = plan.compactMap { step in
            guard let id = step["id"] as? String else { return nil }
            let title = step["description"] as? String ?? id
            switch results[id] {
            case "completed": return .init(id: id, title: title, state: .done)
            case "failed": return .init(id: id, title: title, state: .failed)
            default: return .init(id: id, title: title, state: id == stepID && !task.isOver ? .working : .waiting)
            }
        }

        let final = report["final"] as? [String: Any]
        task.answer = final?["conclusion"] as? String ?? ""
        task.unmet = (final?["requirements"] as? [[String: Any]] ?? [])
            .filter { $0["status"] as? String != "satisfied" }
            .compactMap { $0["reason"] as? String }
        task.ask = state == .asking ? ask(in: report) : nil
        return true
    }

    private static func state(_ status: String) -> AssistantStatus.Task.State? {
        switch status {
        case "planning": return .starting
        case "running": return .working
        case "awaiting_input": return .asking
        case "pausing": return .pausing
        case "paused", "interrupted": return .paused
        case "succeeded": return .done
        case "failed": return .failed
        case "stopped": return .stopped
        default: return nil
        }
    }

    private static func ask(in report: [String: Any]) -> AssistantStatus.Ask? {
        let requests = report["requests"] as? [[String: Any]] ?? []
        guard let request = requests.first(where: { $0["kind"] as? String == "input" && $0["status"] as? String == "pending" }),
              let id = request["id"] as? String, let payload = request["payload"] as? [String: Any] else { return nil }
        let calls = payload["approvals"] as? [[String: Any]] ?? []
        return .init(
            id: id,
            question: payload["question"] as? String ?? "",
            actions: calls.map { describe(tool: $0["tool"] as? String ?? "", arguments: $0["args"] as? [String: Any] ?? [:]) }
        )
    }

    /// What the newest events say is happening, and where to read from next.
    static func progress(from output: String, after cursor: Int) -> (cursor: Int, doing: String?, stepID: String?) {
        var newest = (cursor: cursor, doing: String?.none, stepID: String?.none)
        for event in object(output)?["events"] as? [[String: Any]] ?? [] {
            if let seq = event["seq"] as? Int { newest.cursor = max(newest.cursor, seq) }
            guard event["kind"] as? String == "audit", let data = event["data"] as? [String: Any] else { continue }
            if let step = data["step_id"] as? String { newest.stepID = step }
            switch data["event"] as? String {
            case "tool_started":
                newest.doing = describe(tool: data["tool"] as? String ?? "", arguments: data["arguments"] as? [String: Any] ?? [:]).title
            case "model_request":
                newest.doing = data["phase"] as? String == "assessment" ? "Checking the result" : "Thinking"
            default: break
            }
        }
        return newest
    }

    // MARK: - Actions in words

    /// The title is for reading at a glance. The detail holds every argument, because someone decides by it.
    static func describe(tool: String, arguments: [String: Any]) -> AssistantStatus.Action {
        switch tool {
        case "computer_action":
            let actions = arguments["actions"] as? [[String: Any]] ?? []
            let titles = actions.map { pointerTitle($0) }
            let details = zip(titles, actions).map { title, action in
                let detail = pointerDetail(action)
                return actions.count == 1 ? detail : detail.isEmpty ? title : "\(title): \(detail)"
            }
            guard !titles.isEmpty else { break }
            return .init(title: titles.count > 3 ? "\(titles[0]), then \(titles.count - 1) more actions" : titles.joined(separator: ", then "),
                         detail: details.joined(separator: "\n"), kind: .pointer)
        case "computer", "zoom_screenshot", "inspect_image":
            return .init(title: "Looking at the screen", detail: "", kind: nil)
        case "accessibility":
            return .init(title: "Reading the window", detail: "", kind: nil)
        case "browser":
            let command = arguments["command"] as? String ?? ""
            let title = command == "navigate" ? "Open a web page" : "Browser: \(words(command))"
            return .init(title: title, detail: text(arguments.filter { $0.key != "command" }), kind: .browser)
        case "terminal", "task_command":
            let command = arguments["command"] as? String ?? ""
            if let shell = arguments["shell_command"] as? String {
                let rest = arguments.filter { !["command", "shell_command"].contains($0.key) }
                return .init(title: "Run a command", detail: [shell, text(rest)].filter { !$0.isEmpty }.joined(separator: "\n"), kind: nil)
            }
            guard tool == "terminal" else { return .init(title: "Run a command", detail: command.isEmpty ? text(arguments) : command, kind: nil) }
            return .init(title: "Terminal: \(words(command))", detail: text(arguments.filter { $0.key != "command" }), kind: nil)
        default: break
        }
        return .init(title: tool.isEmpty ? "Unknown action" : words(tool).capitalizedFirst, detail: text(arguments), kind: nil)
    }

    private static func pointerTitle(_ action: [String: Any]) -> String {
        let name = action["action"] as? String ?? ""
        switch name {
        case "click":
            if action["button"] as? String == "right" { return "Right-click" }
            return (action["count"] as? Int ?? 1) > 1 ? "Double-click" : "Click"
        case "type_text", "set_text": return "Type"
        case "clipboard_write_and_paste": return "Paste"
        case "key_press", "hotkey", "hold_key": return "Press \(keys(action))"
        case "scroll", "scroll_delta": return "Scroll"
        case "move_pointer": return "Move the pointer"
        default: return words(name).capitalizedFirst
        }
    }

    private static func pointerDetail(_ action: [String: Any]) -> String {
        if let typed = action["text"] as? String { return "“\(typed)”" }
        let rest = action.filter { $0.key != "action" && !$0.key.hasSuffix("_ms") }
        return text(rest)
    }

    private static func keys(_ action: [String: Any]) -> String {
        (action["keys"] as? [String])?.joined(separator: " + ") ?? action["key"] as? String ?? "a key"
    }

    private static func words(_ name: String) -> String { name.replacingOccurrences(of: "_", with: " ") }

    private static func text(_ arguments: [String: Any]) -> String {
        arguments.filter { !($0.value is NSNull) }.sorted { $0.key < $1.key }.map { key, value in
            "\(words(key)): \(plain(value))"
        }.joined(separator: "\n")
    }

    private static func plain(_ value: Any) -> String {
        if let string = value as? String { return string }
        guard JSONSerialization.isValidJSONObject([value]),
              let data = try? JSONSerialization.data(withJSONObject: [value], options: [.sortedKeys, .withoutEscapingSlashes]) else { return "\(value)" }
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }

    private static func object(_ output: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

import Foundation

/// What NOCA is doing on the Mac, as the Mac reports it. See `AssistantStatus` in `mac-agent/`.
struct AssistantStatus: Decodable, Equatable {
    struct Place: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        let isThisMac: Bool
    }

    struct Step: Decodable, Equatable, Identifiable {
        enum State: String, Decodable { case waiting, working, done, failed }
        let id: String
        let title: String
        let state: State
    }

    struct Action: Decodable, Equatable {
        let title: String
        let detail: String
        /// Set when it may be allowed for the rest of the task.
        let kind: String?
    }

    struct Ask: Decodable, Equatable {
        let id: String
        let question: String
        let actions: [Action]

        var isPermission: Bool { !actions.isEmpty }
        /// What "for this task" would cover, or nil when some of it has to be asked each time.
        var lastingPermission: String? {
            let kinds = Set(actions.map(\.kind))
            if kinds == ["pointer"] { return "clicks and typing" }
            if kinds == ["browser"] { return "the web browser" }
            return kinds == ["pointer", "browser"] ? "clicks, typing and the web browser" : nil
        }
    }

    struct Task: Decodable, Equatable {
        enum State: String, Decodable { case starting, working, asking, pausing, paused, done, failed, stopped }
        let id: String
        let request: String
        let place: Place
        let state: State
        let steps: [Step]
        let doing: String
        let ask: Ask?
        let answer: String
        let unmet: [String]
        let problem: String
        let isLost: Bool

        var isOver: Bool { state == .done || state == .failed || state == .stopped }
        var isWorking: Bool { state == .starting || state == .working }
    }

    let places: [Place]
    let task: Task?
}

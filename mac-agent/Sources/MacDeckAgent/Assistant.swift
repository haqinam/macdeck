import Foundation

/// "Ask Your Mac": hands tasks to NVIDIA's NOCA, and keeps every device up to date on them.
///
/// NOCA is a separate install that runs its agent in a sandbox. MacDeck only uses its command line tool.
final class Assistant {
    typealias Status = AssistantStatus

    @Guarded private(set) var status = Status()
    /// Called on any queue.
    var onChange: ((Status) -> Void)?
    /// Whether anyone is looking, which decides how often to ask NOCA for news.
    var isWatched: () -> Bool = { false }

    /// Each call to the tool takes a moment, and starting a task takes several.
    private let controls = DispatchQueue(label: "com.macdeck.assistant", qos: .userInitiated)
    private let reports = DispatchQueue(label: "com.macdeck.assistant.reports", qos: .utility)
    /// Kept apart, so stopping never waits behind anything else.
    private let stops = DispatchQueue(label: "com.macdeck.assistant.stop", qos: .userInteractive)

    @Guarded private var allowed: Set<Status.Action.Kind> = []
    /// The request that was just answered. NOCA goes on listing it for a moment.
    @Guarded private var answered: String?
    @Guarded private var stopping: String?
    @Guarded private var isPausing = false
    /// NOCA is being told to begin or go on. Until it does, its reports are out of date.
    @Guarded private var isBeginning = false
    @Guarded private var isContinuing = false

    // Used on the reports queue only.
    private var cursor = 0
    private var stepID: String?
    private var doing = ""
    private var misses = 0

    private static let store = UserDefaults.standard
    private static let savedKey = "assistantTask"

    /// Finds a task that was running when MacDeck last quit.
    func start() {
        if let data = Self.store.data(forKey: Self.savedKey), let task = try? JSONDecoder().decode(Status.Task.self, from: data) {
            change { $0.task = task }
        }
        findPlaces()
        follow()
    }

    func findPlaces() {
        reports.async { [weak self] in
            let places = Self.run(["vm", "list", "--output", "json"], timeout: 15).map(NocaReport.places) ?? []
            self?.change { $0.places = places }
        }
    }

    // MARK: - What people can do

    func begin(_ request: String, placeID: String?) {
        let request = String(request.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8000))
        let places = status.places
        guard !request.isEmpty, let place = places.first(where: { $0.id == placeID }) ?? places.first else { return }
        let id = "macdeck-\(UUID().uuidString.prefix(8).lowercased())"
        var isFree = false
        change {
            guard $0.task?.isOver ?? true else { return }
            isFree = true
            $0.task = .init(id: id, request: request, place: place, state: .starting, doing: "Getting ready")
        }
        guard isFree else { return }
        allowed = []
        answered = nil
        isPausing = false
        isBeginning = true
        controls.async { [weak self] in
            guard let self else { return }
            defer { self.isBeginning = false }
            // The text follows an equals sign, so a request that starts with a dash can't be read as an option.
            let result = Self.runReporting(["task", "start", place.id, "--task-id", id, "--query=\(request)"], timeout: 180)
            if self.stopping == id {
                self.finishStopping(id, at: place)
            } else if let problem = result {
                self.changeTask(id) {
                    $0.state = .failed
                    $0.problem = problem
                }
            }
        }
    }

    func answer(_ requestID: String, with text: String) {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8000))
        guard !text.isEmpty else { return }
        respond(requestID, ["--message=\(text)"])
    }

    func decide(_ requestID: String, allows: Bool, forWholeTask: Bool) {
        if allows, forWholeTask, let ask = status.task?.ask, ask.id == requestID {
            _allowed.update { $0.formUnion(ask.actions.compactMap(\.kind)) }
        }
        respond(requestID, ["--decision", allows ? "approve" : "deny"])
    }

    private func respond(_ requestID: String, _ response: [String]) {
        guard let task = status.task, task.ask?.id == requestID, answered != requestID else { return }
        answered = requestID
        isContinuing = true
        changeTask(task.id) {
            $0.ask = nil
            $0.state = .working
        }
        controls.async { [weak self] in
            guard let self else { return }
            defer { self.isContinuing = false }
            guard self.stopping != task.id else { return }
            if let problem = Self.runReporting(["task", "respond", task.place.id, "--task-id", task.id, "--request-id", requestID] + response, timeout: 60) {
                // Nothing was decided, so the question comes back.
                self.answered = nil
                self.changeTask(task.id) { $0.problem = problem }
                return
            }
            self.carryOn(task)
        }
    }

    /// Adds advice. NOCA plans again with it in mind.
    func guide(_ text: String) {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8000))
        guard !text.isEmpty, let task = status.task, !task.isOver else { return }
        controls.async { [weak self] in
            if let problem = Self.runReporting(["task", "inject", task.place.id, "--task-id", task.id, "--message=\(text)"], timeout: 60) {
                self?.changeTask(task.id) { $0.problem = problem }
            }
        }
    }

    func pause() {
        guard let task = status.task, task.state == .working || task.state == .starting, !_isPausing.exchange(true) else { return }
        changeTask(task.id) { $0.state = .pausing }
        controls.async { [weak self] in
            guard let self, self.stopping != task.id else { return }
            if let problem = Self.runReporting(["task", "pause", task.place.id, "--task-id", task.id], timeout: 60) {
                self.isPausing = false
                self.changeTask(task.id) { $0.problem = problem }
            }
        }
    }

    /// Someone moved the pointer or typed on the desktop NOCA is using, so it gets out of the way.
    func personTookOver() {
        guard !isPausing, status.task?.place.isThisMac == true else { return }
        pause()
    }

    func resume() {
        guard let task = status.task, task.state == .paused else { return }
        isPausing = false
        isContinuing = true
        changeTask(task.id) { $0.state = .working }
        controls.async { [weak self] in
            self?.carryOn(task)
            self?.isContinuing = false
        }
    }

    func stop() {
        guard let task = status.task, !task.isOver else { return }
        stopping = task.id
        changeTask(task.id) { $0.doing = "Stopping" }
        // There is nothing to stop until it has begun. `begin` takes care of it then.
        guard !isBeginning else { return }
        stops.async { [weak self] in self?.finishStopping(task.id, at: task.place) }
    }

    private func finishStopping(_ id: String, at place: Status.Place) {
        if let problem = Self.runReporting(["task", "stop", place.id, "--task-id", id], timeout: 60) {
            stopping = nil
            changeTask(id) { $0.problem = "It didn't stop. \(problem)" }
        } else {
            changeTask(id) { $0.state = .stopped }
        }
    }

    func clear() {
        change { if let task = $0.task, task.isOver || task.isLost { $0.task = nil } }
    }

    /// NOCA leaves its process after a question or a pause. Starting the same task again continues it.
    private func carryOn(_ task: Status.Task) {
        guard stopping != task.id else { return }
        if let problem = Self.runReporting(["task", "start", task.place.id, "--task-id", task.id], timeout: 180) {
            changeTask(task.id) {
                $0.state = .paused
                $0.problem = problem
            }
        }
    }

    // MARK: - News from NOCA

    private func follow() {
        reports.async { [weak self] in
            guard let self else { return }
            self.readReport()
            let isQuiet = self.status.task.map { $0.isOver || $0.state == .paused } ?? true
            self.reports.asyncAfter(deadline: .now() + (isQuiet ? 3 : self.isWatched() ? 1 : 5)) { self.follow() }
        }
    }

    private func readReport() {
        guard let task = status.task, !task.isOver else {
            (cursor, stepID, doing, misses) = (0, nil, "", 0)
            return
        }
        let target = [task.place.id, "--task-id", task.id]
        if let events = Self.run(["task", "events"] + target + ["--after", String(cursor), "--limit", "200"], timeout: 30) {
            let progress = NocaReport.progress(from: events, after: cursor)
            cursor = progress.cursor
            stepID = progress.stepID ?? stepID
            doing = progress.doing ?? doing
        }
        var report = task
        guard let output = Self.run(["task", "status"] + target, timeout: 30), NocaReport.apply(output, workingOn: stepID, to: &report) else {
            misses += 1
            if misses >= 5, !isBeginning, !task.isLost {
                changeTask(task.id) {
                    $0.isLost = true
                    $0.problem = "NOCA isn't answering, so the task may still be running. MacDeck keeps checking."
                }
            }
            return
        }
        misses = 0
        if report.state != .pausing, report.state != .working, report.state != .starting { isPausing = false }
        report.doing = stopping == task.id ? "Stopping" : report.state == .starting && doing.isEmpty ? "Making a plan" : doing
        if isContinuing, !report.isOver {
            report.state = .working
            report.ask = nil
        }
        if isPausing, !report.isOver { report.state = .pausing }

        if let ask = report.ask {
            if ask.id == answered {
                report.ask = nil
                report.state = .working
            } else if !ask.actions.isEmpty, ask.actions.allSatisfy({ $0.kind.map(allowed.contains) ?? false }) {
                changeTask(task.id) { $0 = report }
                decide(ask.id, allows: true, forWholeTask: false)
                return
            }
        }
        // Someone may have acted while NOCA was answering. Their change is newer than this report.
        changeTask(task.id) { if $0 == task || report.isOver { $0 = report } }
    }

    // MARK: - Keeping track

    private func changeTask(_ id: String, _ edit: (inout Status.Task) -> Void) {
        change {
            guard var task = $0.task, task.id == id, !task.isOver else { return }
            edit(&task)
            $0.task = task
        }
    }

    private func change(_ edit: (inout Status) -> Void) {
        var old = Status(), new = Status()
        _status.update {
            old = $0
            edit(&$0)
            new = $0
        }
        guard new != old else { return }
        if new.task != old.task { Self.store.set(try? JSONEncoder().encode(new.task), forKey: Self.savedKey) }
        onChange?(new)
    }

    // MARK: - The noca command

    private static var tool: String? {
        [NSHomeDirectory() + "/.local/bin/noca", "/opt/homebrew/bin/noca", "/usr/local/bin/noca"]
            .first(where: FileManager.default.isExecutableFile)
    }

    private static func run(_ arguments: [String], timeout: TimeInterval) -> String? {
        guard let tool, let result = CommandLineTool.run(tool, arguments, timeout: timeout), result.status == 0 else { return nil }
        return result.output
    }

    /// Runs a command that only matters when it fails, and returns why it did.
    private static func runReporting(_ arguments: [String], timeout: TimeInterval) -> String? {
        guard let tool else { return "NOCA isn't installed on your Mac anymore." }
        guard let result = CommandLineTool.run(tool, arguments, timeout: timeout, includesErrors: true) else { return "NOCA couldn't be opened." }
        guard result.status != 0 else { return nil }
        let reason = result.output.split(separator: "\n").last.map(String.init) ?? ""
        return reason.isEmpty ? "NOCA didn't answer in time." : String(reason.prefix(300))
    }
}

import AppKit
import ApplicationServices

/// Notices the questions macOS asks on this Mac's screen, and presses the button a person chose on their phone.
///
/// It never answers by itself. An answer names one dialog, and counts only while that same dialog is still there.
final class DialogWatcher {
    enum Outcome: Equatable { case done, gone, refused }

    /// Called on the watcher's queue.
    var onChange: (([MacDialog]) -> Void)?
    var onAlert: ((_ send: [MacDialog], _ withdraw: [String]) -> Void)?

    @Guarded private(set) var dialogs: [MacDialog] = []
    /// The dialogs people have been notified about, in a fixed order.
    @Guarded private(set) var alertedIDs: [String] = []

    private struct Sighting {
        let dialog: MacDialog
        let window: AXUIElement
        let content: Content
    }

    /// Everything in a dialog that says what a button would do.
    private struct Content: Equatable {
        let texts: [String]
        let buttons: [String]
    }

    private let queue = DispatchQueue(label: "com.macdeck.dialogs", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var sightings: [Sighting] = []
    private var alerts = DialogAlerts()

    func start() {
        queue.async {
            guard self.timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
            timer.setEventHandler { [weak self] in self?.look() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer = nil
        }
    }

    func answer(_ id: String, button: Int, completion: @escaping (Outcome) -> Void) {
        queue.async {
            guard let sighting = self.sightings.first(where: { $0.dialog.id == id }), sighting.dialog.canAnswer,
                  sighting.dialog.buttons.contains(where: { $0.id == button }) else {
                completion(.gone)
                return
            }
            // Read it again: what is on the screen now has to be what the person was shown.
            let (content, buttons) = Self.read(sighting.window)
            guard content == sighting.content, buttons.indices.contains(button) else {
                self.look()
                completion(.gone)
                return
            }
            AXUIElementPerformAction(buttons[button], kAXPressAction as CFString)
            // macOS can ignore a press without saying so. Only the dialog going away proves it was taken.
            for _ in 0..<20 {
                usleep(100_000)
                if Self.read(sighting.window).content != content {
                    self.look()
                    completion(.done)
                    return
                }
            }
            completion(.refused)
        }
    }

    // MARK: - Looking

    private func look() {
        guard AXIsProcessTrusted() else { return }
        var found: [Sighting] = []
        for (pid, source) in Self.askers() {
            print("asker \(pid) \(source) windows \(Self.windows(of: pid).count)")
            for window in Self.windows(of: pid) {
                let (content, _) = Self.read(window)
                guard !content.buttons.isEmpty || !content.texts.isEmpty else { continue }
                if let known = sightings.first(where: { CFEqual($0.window, window) && $0.content == content }) {
                    found.append(known)
                } else {
                    let dialog = MacDialog(id: UUID().uuidString, texts: content.texts, buttons: content.buttons, source: source, askedAt: Date())
                    found.append(Sighting(dialog: dialog, window: window, content: content))
                }
            }
        }
        sightings = found
        let current = found.map(\.dialog)
        if current != dialogs {
            dialogs = current
            onChange?(current)
        }
        let (send, withdraw) = alerts.update(current, idle: Self.idleTime, now: Date())
        alertedIDs = alerts.sent.sorted()
        if !send.isEmpty || !withdraw.isEmpty { onAlert?(send, withdraw) }
    }

    private static var idleTime: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// The programs that have a question on screen. Listing windows is cheap enough to do every second.
    private static func askers() -> [(pid_t, DialogSource)] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let owners = Set(windows.compactMap { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value })
        return owners.sorted().compactMap { pid in
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
            return DialogSource(path: String(cString: buffer)).map { (pid, $0) }
        }
    }

    private static func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        return children(app, kAXWindowsAttribute)
    }

    private static func read(_ window: AXUIElement) -> (content: Content, buttons: [AXUIElement]) {
        var texts: [String] = [], titles: [String] = [], buttons: [AXUIElement] = []
        var budget = 200
        func visit(_ element: AXUIElement, depth: Int) {
            guard depth < 8, budget > 0 else { return }
            budget -= 1
            switch string(element, kAXRoleAttribute) {
            case kAXStaticTextRole:
                texts.append(string(element, kAXValueAttribute))
            case kAXButtonRole:
                titles.append(string(element, kAXTitleAttribute))
                buttons.append(element)
            default:
                children(element, kAXChildrenAttribute).forEach { visit($0, depth: depth + 1) }
            }
        }
        visit(window, depth: 0)
        return (Content(texts: texts, buttons: titles), buttons)
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? String ?? ""
    }

    private static func children(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        let began = Date()
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if error != .success { print("AX \(attribute): error \(error.rawValue) after \(Date().timeIntervalSince(began))") }
        return value as? [AXUIElement] ?? []
    }
}

extension DialogWatcher {
    /// Waits up to 20 seconds for a dialog, prints it, and presses the button with this title, if any.
    static func runFromCommandLine(pressing title: String?) -> Never {
        let watcher = DialogWatcher()
        print("trusted: \(AXIsProcessTrusted())")
        watcher.start()
        for _ in 0..<200 where watcher.dialogs.isEmpty { usleep(100_000) }
        for dialog in watcher.dialogs {
            print("dialog: \(String(decoding: (try? JSONEncoder().encode(dialog)) ?? Data(), as: UTF8.self))")
        }
        guard let title, let dialog = watcher.dialogs.first, let button = dialog.buttons.first(where: { $0.title == title }) else {
            exit(watcher.dialogs.isEmpty ? 1 : 0)
        }
        let done = DispatchSemaphore(value: 0)
        watcher.answer(dialog.id, button: button.id) {
            print("pressed \(title): \($0)")
            done.signal()
        }
        done.wait()
        exit(0)
    }
}

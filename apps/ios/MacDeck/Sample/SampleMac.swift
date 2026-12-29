import UIKit

/// A pretend Mac inside the app, to try MacDeck before setting up a real one. Nothing it does leaves this device.
final class SampleMac: @unchecked Sendable {
    static let name = "Sample Mac"

    let server = SampleServer()
    private let desktop = SampleDesktop()
    private let disk = SampleDisk()
    private var pointer = CGPoint(x: 900, y: 420)
    private var pressed = false
    private var dragged: CGPoint?
    private var sequence: UInt32 = 0
    private var isDrawing = false
    private var needsDrawing = false
    private var clock: DispatchSourceTimer?
    private var keepsAwake = true
    private var task: Task?

    private struct Task {
        let id = UUID().uuidString
        let request: String
        var state = "starting"
        var doing = "Making a plan"
        var step = 0
        var asks = false
        var isAllowed = false
        var answer = ""
        var unmet: [String] = []
        var isOver: Bool { ["done", "failed", "stopped"].contains(state) }
    }

    private static let steps = ["Look at the desktop", "Make a folder called Screenshots", "Move the screenshots into it", "Check that nothing was missed"]

    init() {
        server.onRequest = { [weak self] in self?.answer($0) ?? .json([:], status: 404) }
        server.onOpen = { [weak self] in self?.greet($0) }
        server.onMessage = { [weak self] in self?.handle($0, from: $1) }
        server.onClose = { [weak self] in self?.clock?.cancel() }
    }

    // MARK: - Out

    private func greet(_ client: SampleServer.Client) {
        if let arrow = SampleDesktop.arrow.pngData() {
            client.send(["t": "cursor.image", "png": arrow.base64EncodedString(), "w": 18, "h": 24, "hx": 2, "hy": 2])
        }
        client.send(["t": "glow", "c": SampleDesktop.glow(isDark: desktop.isDark)])
        client.send(["t": "route", "direct": true, "relay": ""])
        client.send(["t": "assistant", "data": assistant])
        report(0, to: client)
        sendState()
        draw()
        let clock = DispatchSource.makeTimerSource(queue: server.queue)
        clock.schedule(deadline: .now() + 1, repeating: 1)
        clock.setEventHandler { [weak self] in self?.tick() }
        clock.resume()
        self.clock?.cancel()
        self.clock = clock
    }

    private func tick() {
        advanceTask()
        if desktop.tick() { draw() }
    }

    private func report(_ number: Int, to client: SampleServer.Client) {
        client.send(["t": "cursor", "x": pointer.x / SampleDesktop.size.width, "y": pointer.y / SampleDesktop.size.height, "n": number])
    }

    private func say(_ text: String) { server.broadcast(["t": "toast", "level": "info", "message": text]) }

    private func sendState() { server.broadcast(["t": "state", "data": state]) }

    /// Draws at most one picture at a time, and always ends with the newest.
    private func draw() {
        guard server.hasClients else { return }
        guard !isDrawing else {
            needsDrawing = true
            return
        }
        isDrawing = true
        needsDrawing = false
        let picture = desktop.picture()
        sequence &+= 1
        let width = Int(SampleDesktop.size.width * SampleDesktop.scale), height = Int(SampleDesktop.size.height * SampleDesktop.scale)
        var packet = Data([1, 3, 0, 0, UInt8(width >> 8), UInt8(width & 255), UInt8(height >> 8), UInt8(height & 255)])
        packet.append(contentsOf: (0..<4).reversed().map { UInt8(truncatingIfNeeded: sequence >> ($0 * 8)) })
        packet.append(contentsOf: [0, 0, 0, 0])
        packet.append(picture)
        server.broadcast(packet)
        // Leaves the queue free for pointer moves between two pictures.
        server.queue.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self else { return }
            self.isDrawing = false
            if self.needsDrawing { self.draw() }
        }
    }

    private var state: [String: Any] {
        [
            "hostname": Self.name, "paused": false, "activeDisplayIndex": 0,
            "displays": [["index": 0, "name": "Built-in Display", "scale": SampleDesktop.scale,
                          "width": SampleDesktop.size.width * SampleDesktop.scale, "height": SampleDesktop.size.height * SampleDesktop.scale]],
            "volume": desktop.volume, "muted": false, "brightness": desktop.brightness, "darkMode": desktop.isDark, "caffeinate": keepsAwake,
            "battery": ["present": true, "percent": 82, "charging": true],
            "activeApp": desktop.front?.name ?? "Files",
            "runningApps": SampleApp.allCases.filter(desktop.isRunning).map {
                ["name": $0.name, "bundleId": $0.rawValue, "isActive": $0 == desktop.front, "isHidden": desktop.isHidden($0)]
            },
            "installedApps": SampleApp.allCases.map { ["name": $0.name, "path": $0.rawValue] },
            "permissions": ["screenRecording": true, "accessibility": true]
        ]
    }

    // MARK: - In

    private func handle(_ message: [String: Any], from client: SampleServer.Client) {
        func number(_ key: String) -> Double { (message[key] as? NSNumber)?.doubleValue ?? 0 }
        let name = message["name"] as? String ?? ""
        let type = message["t"] as? String ?? ""
        if type.hasPrefix("mouse.") || type.hasPrefix("key."), task?.state == "working" { change { $0.state = "paused" } }
        switch type {
        case "ping":
            client.send(["t": "pong", "ts": number("ts")])
            return
        case "stream.ack": return
        case "stream.keyframe": break
        case "mouse.move": move(to: CGPoint(x: pointer.x + number("dx"), y: pointer.y + number("dy")))
        case "mouse.abs": move(to: CGPoint(x: number("x") * SampleDesktop.size.width, y: number("y") * SampleDesktop.size.height))
        case "mouse.down":
            pressed = message["button"] as? String == "left"
            if pressed { dragged = desktop.press(at: pointer) }
        case "mouse.up":
            if pressed, dragged == nil { click(client) }
            pressed = false
            dragged = nil
        case "mouse.click":
            if message["button"] as? String == "right" {
                say("Right-click")
            } else {
                click(client, isDouble: number("count") > 1)
            }
        case "mouse.scroll": desktop.scroll(by: number("dy"), at: pointer)
        case "gesture":
            switch name {
            case "mission_control", "app_expose": desktop.showsOverview.toggle()
            case "space_left", "space_right": desktop.switchApp(forward: name == "space_right")
            case "show_desktop": desktop.hideAll()
            default: break
            }
        case "shortcut": say(name == "spotlight" ? "Spotlight opens on a real Mac" : "Works on a real Mac")
        case "key.tap", "key.down":
            key(message["code"] as? String ?? "", Set(message["modifiers"] as? [String] ?? []))
        case "key.text": enter(message["text"] as? String ?? "")
        case "sys.volume":
            desktop.volume = min(max(Int(number("value")), 0), 100)
            desktop.showLevel("speaker.wave.2.fill", desktop.volume)
        case "sys.brightness":
            desktop.brightness = min(max(Int(number("value")), 0), 100)
            desktop.showLevel("sun.max.fill", desktop.brightness)
        case "sys.media": desktop.media(message["action"] as? String ?? "")
        case "sys.toggle":
            let value = message["value"] as? Bool
            if name == "dark_mode" {
                desktop.isDark = value ?? !desktop.isDark
                server.broadcast(["t": "glow", "c": SampleDesktop.glow(isDark: desktop.isDark)])
            } else {
                keepsAwake = value ?? !keepsAwake
            }
        case "sys.power": say("Your own Mac would lock now")
        case "app.activate", "app.launch":
            if let app = SampleApp(rawValue: message["bundleId"] as? String ?? message["nameOrPath"] as? String ?? "") { desktop.open(app) }
        case "app.hide": if let app = SampleApp(rawValue: message["bundleId"] as? String ?? "") { desktop.hide(app) }
        case "app.quit": if let app = SampleApp(rawValue: message["bundleId"] as? String ?? "") { desktop.quit(app) }
        case "window.tile": desktop.tile(message["layout"] as? String ?? "")
        case "clipboard.get": client.send(["t": "clipboard", "text": desktop.note])
        case "clipboard.set":
            enter(message["text"] as? String ?? "")
            say("Pasted")
        case "assistant.start":
            guard task?.isOver ?? true, let text = message["text"] as? String else { return }
            task = Task(request: text)
            sendAssistant()
        case "assistant.pause": if task?.state == "working" { change { $0.state = "paused" } }
        case "assistant.resume": if task?.state == "paused" { change { $0.state = "working" } }
        case "assistant.guide": say("Note added")
        case "assistant.stop":
            if task?.isOver == false { change { $0.state = "stopped"; $0.asks = false } }
        case "assistant.clear":
            if task?.isOver == true { task = nil }
            sendAssistant()
        case "assistant.decide":
            guard task?.asks == true else { return }
            if message["allow"] as? Bool == true {
                change { $0.asks = false; $0.isAllowed = true; $0.state = "working"; $0.doing = "Moving the files" }
            } else {
                change {
                    $0.asks = false
                    $0.state = "failed"
                    $0.answer = "Nothing was moved."
                    $0.unmet = ["You didn't allow the files to be moved."]
                }
            }
        default: return
        }
        if type.hasPrefix("mouse."), message["n"] != nil { report(Int(number("n")), to: client) }
        // A pointer that only moves changes neither the picture nor the state. The app draws it.
        if ["mouse.move", "mouse.abs"].contains(type), dragged == nil { return }
        if !type.hasPrefix("assistant."), !type.hasPrefix("mouse.move") { sendState() }
        draw()
    }

    private func move(to point: CGPoint) {
        let next = CGPoint(x: min(max(point.x, 0), SampleDesktop.size.width - 1), y: min(max(point.y, 0), SampleDesktop.size.height - 1))
        if dragged != nil { desktop.dragFront(by: CGVector(dx: next.x - pointer.x, dy: next.y - pointer.y)) }
        pointer = next
    }

    private func click(_ client: SampleServer.Client, isDouble: Bool = false) {
        client.send(["t": "focus", "text": desktop.click(at: pointer, isDouble: isDouble)])
    }

    private func key(_ code: String, _ modifiers: Set<String>) {
        if modifiers.contains("cmd") {
            switch code {
            case "KeyW", "KeyQ": if let front = desktop.front { desktop.quit(front) }
            case "KeyM", "KeyH": if let front = desktop.front { desktop.hide(front) }
            case "Tab": desktop.switchApp(forward: !modifiers.contains("shift"))
            default: break
            }
            return
        }
        guard modifiers.isDisjoint(with: ["ctrl", "opt"]) else { return }
        switch code {
        case "Backspace": desktop.erase()
        case "Enter", "NumpadEnter": enter("\n")
        case "Escape": desktop.showsOverview = false
        default: if let text = KeyMap.text(for: code, isShifted: modifiers.contains("shift")) { enter(text) }
        }
    }

    private func enter(_ text: String) {
        desktop.type(text) { [disk] in disk.run($0).output }
    }

    // MARK: - Ask Your Mac

    private func change(_ edit: (inout Task) -> Void) {
        guard var next = task else { return }
        edit(&next)
        task = next
        sendAssistant()
    }

    private func sendAssistant() { server.broadcast(["t": "assistant", "data": assistant]) }

    /// Acts out one task, so its plan, questions and controls can be seen.
    private func advanceTask() {
        guard let task else { return }
        if task.state == "starting" {
            change { $0.state = "working"; $0.doing = "Looking at the screen" }
        } else if task.state == "working" {
            if task.step == 2, !task.isAllowed {
                change { $0.state = "asking"; $0.asks = true }
            } else if task.step >= Self.steps.count - 1 {
                change {
                    $0.state = "done"
                    $0.step = Self.steps.count
                    $0.answer = "This is how a finished task looks. On your own Mac, it does what you ask."
                }
            } else {
                change { $0.step += 1; $0.doing = "Working in Files" }
            }
        }
    }

    private var assistant: [String: Any] {
        let place: [String: Any] = ["id": "sample", "name": "This Mac", "isThisMac": true]
        guard let task else { return ["places": [place]] }
        var data: [String: Any] = [
            "id": task.id, "request": task.request, "place": place, "state": task.state, "doing": task.doing,
            "answer": task.answer, "unmet": task.unmet, "problem": "", "isLost": false,
            "steps": task.state == "starting" ? [] : Self.steps.enumerated().map { index, title in
                ["id": "\(index)", "title": title, "state": index < task.step ? "done" : index == task.step && !task.isOver ? "working" : "waiting"]
            }
        ]
        if task.asks {
            data["ask"] = ["id": task.id, "question": "Approve this action?",
                           "actions": [["title": "Run a command", "detail": "mv ~/Desktop/Screenshot*.png ~/Desktop/Screenshots/"]]]
        }
        return ["places": [place], "task": data]
    }

    // MARK: - HTTP

    private func answer(_ request: SampleServer.Request) -> SampleServer.Response {
        switch (request.method, request.path) {
        case ("GET", "/api/health"): return .json(["app": "MacDeck", "hostname": Self.name])
        case ("GET", "/api/state"): return .json(state)
        case ("GET", "/api/lists"): return .json([:])
        case ("GET", "/api/push"): return .json(["ready": false])
        case ("GET", "/api/icon"):
            guard let app = SampleApp(rawValue: request.query["bundle"] ?? request.query["path"] ?? ""),
                  let png = app.icon(side: 128).pngData() else { return .json([:], status: 404) }
            return .init(type: "image/png", body: png)
        case ("GET", "/api/reachability"):
            return .json(["items": [
                ["id": "login", "level": "good", "title": "Opens by itself", "detail": "At login, and again if it ever crashes or freezes."],
                ["id": "restart", "level": "warning", "title": "A restart needs you at the Mac", "detail": "FileVault keeps a Mac locked, and off Tailscale, until someone enters the password on it."],
                ["id": "tailscale", "level": "good", "title": "Tailscale is on", "detail": "On your own Mac, this shows how long you stay signed in."],
                ["id": "power", "level": "good", "title": "Stays awake", "detail": "While it's plugged in and the lid is open."]
            ]])
        case ("GET", "/api/files"): return disk.list(request.query["path"])
        case ("GET", "/api/files/download"): return disk.read(request.query["path"] ?? "")
        case ("POST", "/api/files/upload"):
            return disk.write(request.body, named: request.query["name"] ?? "File", in: request.query["dir"])
        case ("POST", "/api/files/reveal"):
            desktop.open(.files)
            sendState()
            draw()
            return .json(["ok": true])
        case ("POST", "/api/terminal/exec"):
            let result = disk.run(request.json["command"] as? String ?? "")
            return .json(["exitCode": result.code, "stdout": result.code == 0 ? result.output : "", "stderr": result.code == 0 ? "" : result.output])
        default: return .json(["error": "Not found"], status: 404)
        }
    }
}

/// The sample's home folder: a real folder in this app's own temporary files.
final class SampleDisk {
    private static let home = "/Users/sample"
    private let root = FileManager.default.temporaryDirectory.appending(path: "Sample Mac").standardizedFileURL
    private let files = FileManager.default

    init() {
        try? files.removeItem(at: root)
        let contents: [String: Data] = [
            "Desktop/Ideas.txt": Data("Fold the phone, keep the Mac.\n".utf8),
            "Documents/Packing list.txt": Data("Charger\nHeadphones\nPassport\n".utf8),
            "Documents/Invoice 042.txt": Data("Invoice 042\nPaid in full.\n".utf8),
            "Documents/Budget.csv": Data("Item,Cost\nCabin,320\nTrain,86\nFood,140\n".utf8),
            "Documents/Book club.md": Data("# Book club\n\nNext: something short.\n".utf8),
            "Documents/Letter to Maya.txt": Data("Dear Maya,\n\nThe photos are lovely. See you soon.\n".utf8),
            "Documents/Recipe.md": Data("# Tomato soup\n\n- Tomatoes\n- Basil\n- Patience\n".utf8),
            "Documents/Slides outline.md": Data("# Slides\n\n1. Why\n2. How\n3. What next\n".utf8),
            "Downloads/Read me.txt": Data("Files you send to the sample Mac stay on this device.\n".utf8),
            "Pictures/Dusk.jpg": SampleDesktop.wallpaper(isDark: true).jpegData(compressionQuality: 0.85) ?? Data(),
            "Pictures/Morning.jpg": SampleDesktop.wallpaper(isDark: false).jpegData(compressionQuality: 0.85) ?? Data()
        ]
        // Fixed ages, so the newest files don't all say "just now".
        for (index, (path, data)) in contents.sorted(by: { $0.key < $1.key }).enumerated() {
            let file = root.appending(path: path)
            try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file)
            let age = TimeInterval(3 + index * 19) * 3600
            try? files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: file.path)
        }
    }

    /// Nil for anything outside the sample's home folder.
    private func place(_ path: String?) -> URL? {
        guard let path, !path.isEmpty, path != Self.home else { return root }
        guard path.hasPrefix(Self.home + "/") else { return nil }
        let file = root.appending(path: String(path.dropFirst(Self.home.count + 1))).standardizedFileURL
        return file.path == root.path || file.path.hasPrefix(root.path + "/") ? file : nil
    }

    func list(_ path: String?) -> SampleServer.Response {
        guard let folder = place(path), let items = try? files.contentsOfDirectory(atPath: folder.path) else {
            return .json(["error": "That folder isn't on the sample Mac."], status: 404)
        }
        let shown = path.flatMap { $0.isEmpty ? nil : $0 } ?? Self.home
        let dates = ISO8601DateFormatter()
        let entries: [[String: Any]] = items.sorted().map { name in
            let details = try? files.attributesOfItem(atPath: folder.appending(path: name).path)
            return ["name": name, "path": shown + "/" + name,
                    "isDirectory": details?[.type] as? FileAttributeType == .typeDirectory,
                    "size": details?[.size] as? Int ?? 0,
                    "modifiedAt": dates.string(from: details?[.modificationDate] as? Date ?? .now)]
        }
        return .json(["path": shown, "home": Self.home, "entries": entries])
    }

    func read(_ path: String) -> SampleServer.Response {
        guard let file = place(path), let data = try? Data(contentsOf: file) else {
            return .json(["error": "That file isn't on the sample Mac."], status: 404)
        }
        return .init(type: "application/octet-stream", body: data)
    }

    func write(_ data: Data, named name: String, in folder: String?) -> SampleServer.Response {
        let folder = folder ?? Self.home + "/Downloads"
        guard !name.contains("/"), let file = place(folder + "/" + name), (try? data.write(to: file)) != nil else {
            return .json(["error": "The sample Mac couldn't save that."], status: 400)
        }
        return .json(["ok": true, "path": folder + "/" + name])
    }

    /// Knows a few harmless commands, and only acts them out.
    func run(_ command: String) -> (code: Int, output: String) {
        let words = command.split(separator: " ").map(String.init)
        switch words.first {
        case nil: return (0, "")
        case "ls": return (0, "Desktop\nDocuments\nDownloads\nPictures")
        case "pwd": return (0, Self.home)
        case "whoami": return (0, "sample")
        case "date": return (0, Date.now.formatted(date: .complete, time: .standard))
        case "echo": return (0, words.dropFirst().joined(separator: " "))
        case "uptime": return (0, "up 12 days, 3:07, 1 user, load averages: 1.42 1.38 1.31")
        case "df": return (0, "Filesystem     Size   Used  Avail Capacity  Mounted on\n/dev/disk3s1  994Gi  412Gi  561Gi    43%    /")
        case "ps" where command.contains("awk"): return (0, "  PID     ELAPSED  %CPU COMM\n 4127       18:42  12.4 claude")
        case "ps": return (0, "  PID  %CPU %MEM COMM\n  612  14.2  2.1 WindowServer\n 4127  12.4  1.8 claude\n  988   3.1  0.9 MacDeck")
        default: return (127, "The sample Mac doesn't know \(words[0]). Try ls, date or uptime. Your own Mac runs any command.")
        }
    }
}

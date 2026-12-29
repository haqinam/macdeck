import Foundation
import AppKit
import Network
import CryptoKit

final class WebServer {
    let port: UInt16
    let webRoot: URL
    let auth: AuthManager
    let input: InputController
    let system: SystemController
    let streamer: ScreenStreamer

    /// Everything about clients and their input happens here, so nothing slow may run on it.
    private let queue = DispatchQueue(label: "com.macdeck.server", qos: .userInteractive)
    private var listener: NWListener?
    private var isStopped = false
    private var clients: [UUID: WSClient] = [:]
    private let clientsLock = NSLock()
    private var stateTimer: DispatchSourceTimer?
    private var pointerTimer: DispatchSourceTimer?
    private var lastPointer: CGPoint?
    private let cursor = CursorTracker()
    private let pathMonitor = NWPathMonitor()
    let wakefulness = Wakefulness()
    let assistant = Assistant()
    let dialogs = DialogWatcher()
    private let push = PushSender()
    /// Devices holding a request open until there is something to say about a dialog. Used on the server queue.
    private var dialogWaits: [UUID: DialogWait] = [:]
    private let lists = SavedLists()
    /// State snapshots and system controls run AppleScript and command line tools.
    /// Off the server queue, they can't hold up a pointer move.
    private let systemQueue = DispatchQueue(label: "com.macdeck.system", qos: .userInitiated)
    /// Tailscale's tool can take seconds to answer while the network is changing.
    private let networkQueue = DispatchQueue(label: "com.macdeck.network", qos: .utility)
    /// Reading a folder can wait on a permission dialog, and big files take a while.
    private let fileQueue = DispatchQueue(label: "com.macdeck.files", qos: .userInitiated, attributes: .concurrent)

    // Changed on the server queue, read anywhere.
    @Guarded private(set) var isPaused = false
    @Guarded private(set) var streamConfig = StreamConfig()
    @Guarded private(set) var networkInfo: NetworkInfo
    @Guarded private var lastGlow: [Int]?
    @Guarded private var volumeTarget: Int?
    @Guarded private var stateIsQueued = false
    @Guarded private var networkCheckIsQueued = false
    /// Used on the network queue.
    private var networkChanges = NetworkChanges()

    /// Called on any queue when the Mac's addresses change.
    var onNetworkChange: ((NetworkInfo) -> Void)?
    /// Called on any queue with what keeps devices from connecting, or nil once they can.
    var onProblem: ((String?) -> Void)?

    init(port: UInt16, webRoot: URL, auth: AuthManager, input: InputController, system: SystemController, streamer: ScreenStreamer) {
        self.port = port
        self.webRoot = webRoot
        self.auth = auth
        self.input = input
        self.system = system
        self.streamer = streamer
        self._networkInfo = Guarded(wrappedValue: TailscaleDiscovery.glance(port: Int(port)))

        self.streamer.onPacket = { [weak self] packet, type, seq, isKeyframe in
            self?.broadcastBinary(packet: packet, type: type, seq: seq, isKeyframe: isKeyframe)
        }
        self.streamer.mayEncode = { [weak self] in
            guard let self else { return false }
            let fps = self.streamConfig.fps
            return FlowControl.mayEncode(self.activeClients().map { $0.flowState(fps: fps) })
        }
        self.streamer.onGlow = { [weak self] colors in
            guard let self else { return }
            self.lastGlow = colors
            self.activeClients().filter(\.drawsCursor).forEach { $0.sendJSON(["t": "glow", "c": colors]) }
        }
        self.cursor.onImage = { [weak self] message in
            self?.activeClients().filter(\.drawsCursor).forEach { $0.sendJSON(message) }
        }
        self.streamer.onError = { [weak self] message in
            self?.broadcastToast(level: "warn", message: message)
        }
        self.streamer.onDisplaysChanged = { [weak self] requested, shown in
            guard let self else { return }
            self.queue.async {
                if self.streamConfig.displayIndex == requested { self.streamConfig.displayIndex = shown }
                self.broadcastState()
            }
        }

        self.dialogs.onChange = { [weak self] _ in self?.broadcastDialogs() }
        self.dialogs.onAlert = { [weak self] send, withdraw in
            guard let self else { return }
            self.queue.async {
                self.answerDialogWaits()
                self.notify(send, withdraw: withdraw)
            }
        }
        self.assistant.isWatched = { [weak self] in self?.activeClients().isEmpty == false }

        let wsNC = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ] {
            wsNC.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.broadcastState()
            }
        }
        // Lets phones say why the Mac went away. It comes for a restart, a shutdown and a logout alike.
        wsNC.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil) { [weak self] _ in
            self?.activeClients().filter(\.drawsCursor).forEach { $0.sendJSON(["t": "leaving"]) }
        }
    }

    private func broadcastToast(level: String, message: String) {
        for c in activeClients() {
            c.sendJSON(["t": "toast", "level": level, "message": message])
        }
    }

    private func activeClients() -> [WSClient] {
        clientsLock.lock()
        defer { clientsLock.unlock() }
        return Array(clients.values)
    }

    func refreshNetworkInfo(after delay: TimeInterval = 0) {
        // Network changes come in bursts. One check at the end covers them all.
        guard !_networkCheckIsQueued.exchange(true) else { return }
        networkQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.networkCheckIsQueued = false
            self.networkChanges.checked(TailscaleDiscovery.addresses(), at: ProcessInfo.processInfo.systemUptime)
            self.networkInfo = TailscaleDiscovery.discover(port: Int(self.port))
            self.onNetworkChange?(self.networkInfo)
            self.broadcastState()
        }
    }

    /// Runs on the network queue. Tailscale's tool saves the VPN settings again each time it runs, which macOS reports
    /// as another network change. Checking on every report would go on forever, and grow macOS's own processes with it.
    private func networkMayHaveChanged() {
        switch networkChanges.reported(TailscaleDiscovery.addresses(), at: ProcessInfo.processInfo.systemUptime) {
        case .ignore: break
        case .check: refreshNetworkInfo(after: 1)
        case .lookAgain(let wait):
            networkQueue.asyncAfter(deadline: .now() + wait) { [weak self] in self?.networkMayHaveChanged() }
        }
    }

    func setPaused(_ paused: Bool) {
        queue.async {
            self.isPaused = paused
            if paused {
                self.assistant.pause()
                self.activeClients().forEach(self.releaseHeldInput(of:))
                self.streamer.stop()
            } else if !self.activeClients().isEmpty {
                self.streamer.start()
            }
            self.broadcastDialogs()
            self.broadcastState()
        }
    }

    func start() {
        queue.async { self.startListener() }
        startStateTimer()
        refreshNetworkInfo()
        assistant.start()
        dialogs.start()
        // Tailscale can come up, move or go away long after launch.
        pathMonitor.pathUpdateHandler = { [weak self] _ in self?.networkMayHaveChanged() }
        pathMonitor.start(queue: networkQueue)
    }

    private func startListener() {
        guard !isStopped else { return }
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        tcpOptions.enableKeepalive = true
        tcpOptions.keepaliveIdle = 10
        tcpOptions.keepaliveInterval = 5
        tcpOptions.keepaliveCount = 3
        let params = NWParameters(tls: nil, tcp: tcpOptions)
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port), let made = try? NWListener(using: params, on: nwPort) else {
            retryListener(because: "MacDeck can't open port \(port). It keeps trying.")
            return
        }
        made.newConnectionHandler = { [weak self] connection in
            self?.handleNewConnection(connection)
        }
        made.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onProblem?(nil)
            case .failed(let error):
                print("[MacDeck] Listener failed, restarting: \(error)")
                self.listener?.cancel()
                self.listener = nil
                if case .posix(let code) = error, code == .EADDRINUSE {
                    self.retryListener(because: "Another app is using port \(self.port). Quit it, and MacDeck connects by itself.")
                } else {
                    self.retryListener(because: "MacDeck can't open port \(self.port). It keeps trying.")
                }
            default:
                break
            }
        }
        listener = made
        made.start(queue: queue)
    }

    private func retryListener(because problem: String) {
        onProblem?(problem)
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.listener == nil else { return }
            self.startListener()
        }
    }

    private func startStateTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 3.0, leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in
            self?.dropSilentClients()
            self?.broadcastState()
            self?.reportRoutes()
        }
        timer.resume()
        self.stateTimer = timer
    }

    /// Catches pointer movement made at the Mac itself. Remote moves are answered at once.
    /// Runs only while someone draws the pointer, so an idle Mac isn't woken 30 times a second.
    private func updatePointerTimer() {
        let isNeeded = activeClients().contains(where: \.drawsCursor)
        if isNeeded, pointerTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 1.0 / 30)
            timer.setEventHandler { [weak self] in self?.reportPointerIfMoved() }
            timer.resume()
            pointerTimer = timer
        } else if !isNeeded, let timer = pointerTimer {
            timer.cancel()
            pointerTimer = nil
        }
    }

    // MARK: - Pointer reporting

    private func reportPointerIfMoved() {
        let watchers = activeClients().filter(\.drawsCursor)
        guard !watchers.isEmpty else { return }
        let position = input.cursorPosition(on: streamConfig.displayIndex)
        guard position != lastPointer else { return }
        lastPointer = position
        watchers.forEach { sendPointer(position, to: $0) }
    }

    private func sendPointer(_ position: CGPoint, to client: WSClient) {
        client.sendJSON(["t": "cursor", "x": position.x, "y": position.y, "n": client.lastPointerInput])
    }

    /// Answers a remote pointer input with the resulting position, so the client can settle its prediction.
    private func acknowledgePointer(from client: WSClient, message: [String: Any]) {
        if let n = message["n"] as? Int { client.lastPointerInput = n }
        guard client.drawsCursor else { return }
        let position = input.cursorPosition(on: streamConfig.displayIndex)
        lastPointer = position
        activeClients().filter(\.drawsCursor).forEach { sendPointer(position, to: $0) }
    }

    /// After a click, tells the client whether it landed in text, so its keyboard can rise.
    private func reportTextFocus(to client: WSClient) {
        for delay in [0.12, 0.45] {
            systemQueue.asyncAfter(deadline: .now() + delay) { [weak self, weak client] in
                guard let self, let client, !client.toldTextFocus else { return }
                let isText = self.system.isTextFocused()
                client.toldTextFocus = isText
                client.sendJSON(["t": "focus", "text": isText])
            }
        }
        systemQueue.async { client.toldTextFocus = false }
    }

    // MARK: - Connection health

    private func dropSilentClients() {
        let now = ProcessInfo.processInfo.systemUptime
        // The web client pings too, but browsers slow that down in the background. One that is silent
        // for this long is a suspended tab, which would keep the Mac awake and capturing for nobody.
        for client in activeClients() where now - client.lastHeardAt > (client.drawsCursor ? 10 : 90) {
            client.close()
        }
    }

    private func reportRoutes() {
        let now = ProcessInfo.processInfo.systemUptime
        for client in activeClients() where client.drawsCursor && now >= client.nextRouteCheck {
            // A connection usually starts on a relay and goes direct within seconds. After that it rarely changes,
            // and every check has a cost: see networkMayHaveChanged.
            client.routeChecks += 1
            client.nextRouteCheck = now + (client.routeChecks < 3 ? 15 : 300)
            networkQueue.async { [weak client] in
                guard let client, let route = TailscaleDiscovery.route(to: client.remoteHost) else { return }
                client.sendJSON(["t": "route", "direct": route.direct, "relay": route.relay])
            }
        }
    }

    /// Goes back to the best shared format when the one client that couldn't play it leaves.
    private func updateSharedCodec() {
        let codec = SharedCodec.choose(activeClients().map(\.codec))
        guard !activeClients().isEmpty, streamConfig.codec != codec else { return }
        streamConfig.codec = codec
        streamer.updateConfig(streamConfig)
    }

    /// The pointer is left out of the video only when every connected client draws its own.
    private func updateCursorCapture() {
        let everyoneDraws = activeClients().allSatisfy(\.drawsCursor)
        guard streamConfig.showsCursor == everyoneDraws else { return }
        streamConfig.showsCursor = !everyoneDraws
        streamer.updateConfig(streamConfig)
    }

    /// Waits until everything is let go of, because the app quits right after.
    func stop() {
        queue.sync {
            isStopped = true
            stateTimer?.cancel()
            stateTimer = nil
            pointerTimer?.cancel()
            pointerTimer = nil
            pathMonitor.cancel()
            dialogs.stop()
            cursor.stop()
            listener?.cancel()
            listener = nil
            streamer.stop()
            for client in activeClients() {
                releaseHeldInput(of: client)
                client.close()
            }
        }
    }

    func disconnectToken(_ token: String) {
        // 1008 tells the web client that its pairing is gone, rather than its connection.
        for client in activeClients() where client.token == token { client.close(code: 1008) }
    }

    // MARK: - Connection Handling

    private func handleNewConnection(_ connection: NWConnection) {
        // Tailscale encrypts what it carries. Plain Wi-Fi doesn't, so it has to be switched on.
        guard HostSettings.allowsLocalNetwork(hasTailscale: TailscaleDiscovery.isInstalled)
                || NetworkTrust.isPrivate(connection.endpoint) else {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        // A caller that never finishes asking would otherwise be kept forever.
        let deadline = DispatchWorkItem { connection.cancel() }
        queue.asyncAfter(deadline: .now() + 15, execute: deadline)
        readHTTPRequest(on: connection, buffer: Data(), deadline: deadline)
    }

    private func readHTTPRequest(on connection: NWConnection, buffer: Data, deadline: DispatchWorkItem) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil {
                connection.cancel()
                return
            }
            var acc = buffer
            if let d = data { acc.append(d) }

            let separator = Data("\r\n\r\n".utf8)
            if let headerRange = acc.range(of: separator) {
                let headerData = acc[..<headerRange.lowerBound]
                let bodyStart = headerRange.upperBound
                guard let headerStr = String(data: headerData, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                let lines = headerStr.components(separatedBy: "\r\n")
                guard let requestLine = lines.first else {
                    connection.cancel()
                    return
                }
                let parts = requestLine.split(separator: " ", maxSplits: 2)
                guard parts.count >= 2 else {
                    connection.cancel()
                    return
                }
                let method = String(parts[0])
                let rawTarget = String(parts[1])
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[k] = v
                    }
                }

                let contentLength = Int(headers["content-length"] ?? "0") ?? 0
                let currentBody = Data(acc[bodyStart...])
                // Only a paired device may make the Mac hold a large upload in memory.
                let mayUpload = self.auth.validate(token: self.extractBearer(headers["authorization"])) != nil
                guard contentLength >= 0, contentLength <= (mayUpload ? 100_000_000 : 65_536) else {
                    self.sendJSONObject(connection, status: "413 Content Too Large", object: ["error": "Too large"])
                    return
                }
                if mayUpload || currentBody.count >= contentLength { deadline.cancel() }
                if currentBody.count >= contentLength {
                    self.routeHTTP(connection: connection, method: method, rawTarget: rawTarget, headers: headers, body: Data(currentBody.prefix(contentLength)))
                } else if isComplete {
                    connection.cancel()
                } else {
                    let body = BodyBuffer(currentBody)
                    self.readHTTPBody(on: connection, into: body, expectedLength: contentLength) {
                        deadline.cancel()
                        self.routeHTTP(connection: connection, method: method, rawTarget: rawTarget, headers: headers, body: Data(body.data.prefix(contentLength)))
                    }
                }
            } else if isComplete || acc.count > 1_048_576 {
                connection.cancel()
            } else {
                self.readHTTPRequest(on: connection, buffer: acc, deadline: deadline)
            }
        }
    }

    /// Holds an upload as it arrives. Passing the bytes from read to read would copy all of them each time.
    private final class BodyBuffer {
        var data: Data
        init(_ data: Data) { self.data = data }
    }

    private func readHTTPBody(on connection: NWConnection, into body: BodyBuffer, expectedLength: Int, then finish: @escaping () -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262144) { [weak self] data, _, isComplete, error in
            if let data { body.data.append(data) }
            if body.data.count >= expectedLength {
                finish()
            } else if error != nil || isComplete {
                // The upload was cut off. Saving half a file would look like success.
                connection.cancel()
            } else {
                self?.readHTTPBody(on: connection, into: body, expectedLength: expectedLength, then: finish)
            }
        }
    }

    // MARK: - HTTP & WebSocket Routing

    private func routeHTTP(connection: NWConnection, method: String, rawTarget: String, headers: [String: String], body: Data) {
        let components = URLComponents(string: "http://localhost" + rawTarget)
        let path = components?.path ?? "/"
        var query: [String: String] = [:]
        components?.queryItems?.forEach { query[$0.name] = $0.value ?? "" }

        let remoteAddr = "\(connection.endpoint)"

        // WebSocket Upgrade
        if path == "/ws", headers["upgrade"]?.lowercased() == "websocket", let wsKey = headers["sec-websocket-key"] {
            let token = query["token"] ?? extractBearer(headers["authorization"])
            guard let session = auth.validate(token: token, remoteAddress: remoteAddr) else {
                sendHTTPResponse(connection, status: "401 Unauthorized", contentType: "application/json", body: Data("{\"error\":\"unauthorized\"}".utf8))
                return
            }
            upgradeToWebSocket(connection: connection, key: wsKey, session: session, query: query)
            return
        }

        // Public API
        if method == "GET" && path == "/api/health" {
            let payload: [String: Any] = [
                "ok": true,
                "app": "MacDeck",
                "version": "1.0.0",
                "mode": "macos-native",
                "hostname": networkInfo.hostname,
                "tailscaleUrl": networkInfo.tailscaleUrl ?? "",
                "lanUrl": networkInfo.lanUrl ?? "",
                "requiresPairing": true,
                "protocol": 2,
                "port": Int(port),
                "tailscaleIP": networkInfo.tailscaleIP ?? "",
                "tailscaleDNS": networkInfo.tailscaleDNS ?? "",
                "lanIP": networkInfo.lanIP ?? ""
            ]
            sendJSONObject(connection, status: "200 OK", object: payload)
            return
        }

        if method == "POST" && path == "/api/pair" {
            guard let req = try? JSONDecoder().decode(PairRequest.self, from: body) else {
                sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Invalid JSON body"])
                return
            }
            switch auth.pair(pin: req.pin, deviceName: req.deviceName ?? "Mobile Device", remoteAddress: remoteAddr) {
            case .success(let session):
                let resp = PairResponse(token: session.token, sessionId: session.id, deviceName: session.deviceName, hostname: networkInfo.hostname)
                sendEncodable(connection, status: "200 OK", value: resp)
            case .failure(.invalidPin):
                sendJSONObject(connection, status: "401 Unauthorized", object: ["error": "Incorrect pairing PIN"])
            case .failure(.rateLimited):
                sendJSONObject(connection, status: "429 Too Many Requests", object: ["error": "Too many PIN attempts. Wait 5 minutes."])
            }
            return
        }

        // Authenticated API
        if path.hasPrefix("/api/") {
            let token = extractBearer(headers["authorization"]) ?? query["token"]
            guard auth.validate(token: token, remoteAddress: remoteAddr) != nil else {
                sendJSONObject(connection, status: "401 Unauthorized", object: ["error": "Unauthorized"])
                return
            }

            if method == "GET" && path == "/api/state" {
                systemQueue.async {
                    self.sendEncodable(connection, status: "200 OK", value: self.snapshot())
                }
                return
            }

            if method == "GET" && path == "/api/icon" {
                systemQueue.async {
                    if let png = self.system.appIcon(bundleId: query["bundle"], path: query["path"]) {
                        self.sendHTTPResponse(connection, status: "200 OK", contentType: "image/png", extraHeaders: ["Cache-Control": "private, max-age=86400"], body: png)
                    } else {
                        self.sendJSONObject(connection, status: "404 Not Found", object: ["error": "No icon"])
                    }
                }
                return
            }

            if method == "GET" && path == "/api/push" {
                sendJSONObject(connection, status: "200 OK", object: ["ready": push.isReady])
                return
            }

            if method == "POST" && path == "/api/push" {
                guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let token else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Invalid JSON"])
                    return
                }
                let device = json["device"] as? String
                // Hex only, because it becomes part of an address.
                guard device.map({ (1...200).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isHexDigit } }) ?? true else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Not a push token"])
                    return
                }
                auth.setPushToken(device, for: token)
                sendJSONObject(connection, status: "200 OK", object: ["ok": true, "ready": push.isReady])
                return
            }

            if method == "GET" && path == "/api/reachability" {
                networkQueue.async {
                    self.sendEncodable(connection, status: "200 OK", value: Reachability.check(port: Int(self.port)))
                }
                return
            }

            if path == "/api/lists" && method == "GET" {
                sendEncodable(connection, status: "200 OK", value: SavedLists.Answer(lists: lists.load()))
                return
            }

            if path == "/api/lists" && method == "POST" {
                guard let new = try? JSONDecoder().decode(SavedLists.Content.self, from: body) else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Invalid JSON"])
                    return
                }
                do {
                    try lists.save(new)
                    sendJSONObject(connection, status: "200 OK", object: ["ok": true])
                } catch {
                    sendJSONObject(connection, status: "500 Internal Server Error", object: ["error": error.localizedDescription])
                }
                return
            }

            guard !isPaused else {
                sendJSONObject(connection, status: "423 Locked", object: ["error": "MacDeck is paused on your Mac"])
                return
            }

            if method == "GET" && path == "/api/dialogs" {
                let wait = min(max(query["wait"].flatMap(Double.init) ?? 0, 0), 50)
                let known = query["known"] ?? ""
                guard wait > 0, known == dialogs.alertedIDs.joined(separator: ",") else {
                    sendDialogs(on: connection)
                    return
                }
                let id = UUID()
                dialogWaits[id] = DialogWait(connection: connection, known: known)
                queue.asyncAfter(deadline: .now() + wait) { [weak self] in
                    guard let self, let over = self.dialogWaits.removeValue(forKey: id) else { return }
                    self.sendDialogs(on: over.connection)
                }
                return
            }

            if method == "POST" && path == "/api/dialogs/answer" {
                guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let id = json["id"] as? String else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Invalid JSON"])
                    return
                }
                answerDialog(id, json) { [weak self] outcome in
                    switch outcome {
                    case .done: self?.sendJSONObject(connection, status: "200 OK", object: ["ok": true])
                    case .gone: self?.sendJSONObject(connection, status: "410 Gone", object: ["error": "Your Mac isn't asking this anymore"])
                    case .refused: self?.sendJSONObject(connection, status: "409 Conflict", object: ["error": "macOS didn't accept the answer"])
                    }
                }
                return
            }

            if method == "GET" && path == "/api/files" {
                fileQueue.async {
                    self.sendEncodable(connection, status: "200 OK", value: self.system.listDirectory(path: query["path"]))
                }
                return
            }

            if method == "GET" && path == "/api/files/download" {
                guard let reqPath = query["path"], !reqPath.isEmpty else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Missing path"])
                    return
                }
                fileQueue.async { self.sendFile(at: URL(fileURLWithPath: (reqPath as NSString).expandingTildeInPath), on: connection) }
                return
            }

            if method == "POST" && path == "/api/files/upload" {
                let name = query["name"] ?? "upload.bin"
                let dir = query["dir"]
                fileQueue.async {
                    do {
                        let saved = try self.system.saveUploadedFile(data: body, directory: dir, fileName: name)
                        self.sendJSONObject(connection, status: "200 OK", object: ["ok": true, "path": saved.path, "size": body.count])
                    } catch {
                        self.sendJSONObject(connection, status: "500 Internal Server Error", object: ["error": error.localizedDescription])
                    }
                }
                return
            }

            if method == "POST" && path == "/api/files/reveal" {
                if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let p = json["path"] as? String {
                    system.revealInFinder(path: p)
                    sendJSONObject(connection, status: "200 OK", object: ["ok": true])
                } else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Missing path"])
                }
                return
            }

            if method == "POST" && path == "/api/terminal/exec" {
                guard let req = try? JSONDecoder().decode(TerminalExecRequest.self, from: body) else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Invalid JSON"])
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    self.sendEncodable(connection, status: "200 OK", value: self.system.executeShell(command: req.command, cwd: req.cwd))
                }
                return
            }

            sendJSONObject(connection, status: "404 Not Found", object: ["error": "Not found"])
            return
        }

        // Static PWA files
        serveStaticFile(connection: connection, requestPath: path)
    }

    private func serveStaticFile(connection: NWConnection, requestPath: String) {
        var rel = requestPath == "/" ? "/index.html" : requestPath
        if rel.contains("..") {
            sendHTTPResponse(connection, status: "403 Forbidden", contentType: "text/plain", body: Data("Forbidden".utf8))
            return
        }
        if rel.hasPrefix("/") { rel.removeFirst() }
        var fileURL = webRoot.appendingPathComponent(rel)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            fileURL = webRoot.appendingPathComponent("index.html")
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            sendHTTPResponse(connection, status: "404 Not Found", contentType: "text/plain", body: Data("PWA assets not found at \(webRoot.path)".utf8))
            return
        }
        let mime = Self.mimeType(for: fileURL.pathExtension)
        sendHTTPResponse(connection, status: "200 OK", contentType: mime, extraHeaders: ["Cache-Control": "no-cache"], body: data)
    }

    // MARK: - WebSocket Handling

    private func upgradeToWebSocket(connection: NWConnection, key: String, session: ConnectedSession, query: [String: String]) {
        let deviceHint = query["device"]
        let magic = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data(magic.utf8))
        let accept = Data(digest).base64EncodedString()

        let handshake = [
            "HTTP/1.1 101 Switching Protocols",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Accept: \(accept)",
            "", ""
        ].joined(separator: "\r\n")

        let client = WSClient(connection: connection, token: session.token, deviceName: deviceHint ?? session.deviceName)
        // Native clients declare what they want up front, so the first capture already matches
        // and doesn't have to restart for a config message.
        client.drawsCursor = query["cursor"] == "client"
        client.codec = query["codec"] ?? "auto"
        client.onHandedOff = { [weak self] queueDelay in
            self?.streamer.report(queueDelay: queueDelay)
            self?.streamer.pump()
        }
        client.onText = { [weak self, weak client] text in
            guard let self = self, let client = client else { return }
            self.handleWSMessage(client: client, text: text)
        }
        client.onClose = { [weak self, weak client] in
            guard let self = self, let client = client else { return }
            self.queue.async { self.removeClient(client) }
        }

        connection.send(content: Data(handshake.utf8), completion: .contentProcessed { [weak self] err in
            guard let self = self, err == nil else {
                connection.cancel()
                return
            }
            self.addClient(client, session: session, query: query)
        })
    }

    private func addClient(_ client: WSClient, session: ConnectedSession, query: [String: String]) {
        // The device may have been removed while it was connecting.
        guard !isStopped, auth.validate(token: client.token) != nil else {
            client.close()
            return
        }
        // A device that lost its connection is back before the old one was seen to be gone.
        for old in activeClients() where client.drawsCursor && old.drawsCursor && old.token == client.token {
            old.close()
        }
        clientsLock.lock()
        clients = clients.filter { !$0.value.isClosed }
        let isAlone = clients.isEmpty
        clients[client.id] = client
        clientsLock.unlock()

        auth.setConnected(token: session.token, connected: true, deviceName: query["device"])
        wakefulness.clientsChanged(anyConnected: true)
        client.startReading()
        sendState(to: client)
        if client.drawsCursor {
            sendAssistant(assistant.status, to: [client])
            assistant.findPlaces()
            sendDialogs(to: [client])
        }

        // What the last device asked for, such as sound, isn't meant for this one.
        var config = isAlone ? StreamConfig(displayIndex: streamConfig.displayIndex) : streamConfig
        config.codec = SharedCodec.choose(activeClients().map(\.codec))
        if let fps = query["fps"].flatMap(Int.init) { config.fps = max(5, min(120, fps)) }
        if let quality = query["quality"].flatMap(Int.init) { config.quality = max(30, min(95, quality)) }
        if let scale = query["scale"].flatMap(Double.init) { config.scale = max(0.5, min(2.0, scale)) }
        config.showsCursor = !activeClients().allSatisfy(\.drawsCursor)
        streamConfig = config
        streamer.updateConfig(config)
        updatePointerTimer()
        if client.drawsCursor {
            cursor.start()
            if let image = cursor.lastMessage { client.sendJSON(image) }
            if let glow = lastGlow { client.sendJSON(["t": "glow", "c": glow]) }
            sendPointer(input.cursorPosition(on: config.displayIndex), to: client)
        }
        guard !isPaused else { return }
        streamer.requestKeyFrame()
        streamer.start()
    }

    private func removeClient(_ client: WSClient) {
        clientsLock.lock()
        clients.removeValue(forKey: client.id)
        let nowEmpty = clients.isEmpty
        let otherCursorClients = clients.values.contains(where: \.drawsCursor)
        let stillHasToken = clients.values.contains { $0.token == client.token }
        clientsLock.unlock()

        if !stillHasToken {
            auth.setConnected(token: client.token, connected: false)
        }
        releaseHeldInput(of: client)
        updatePointerTimer()
        if !otherCursorClients { cursor.stop() }
        if nowEmpty {
            wakefulness.clientsChanged(anyConnected: false)
            streamer.stop()
            lastGlow = nil
        } else {
            updateSharedCodec()
            updateCursorCapture()
            // Whoever left may have been the one holding frames back.
            streamer.pump()
        }
    }

    /// Lets go of what one device was holding, so a dropped connection can't leave a stuck drag or key.
    private func releaseHeldInput(of client: WSClient) {
        input.release(keys: client.heldKeys, buttons: client.heldButtons)
        client.heldKeys = []
        client.heldButtons = []
    }

    private func handleWSMessage(client: WSClient, text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["t"] as? String else { return }

        if type == "ping" {
            let ts = json["ts"] ?? 0
            let hostTs = Int64(Date().timeIntervalSince1970 * 1000)
            client.sendJSON(["t": "pong", "ts": ts, "hostTs": hostTs])
            return
        }

        if type == "stream.ack" {
            if let num = json["seq"] as? NSNumber {
                if let queueDelay = client.acknowledgeFrame(seq: num.uint32Value) {
                    streamer.report(queueDelay: queueDelay)
                }
                if client.awaitsKeyframe { streamer.requestKeyFrame() }
                streamer.pump()
            }
            return
        }

        if type == "stream.keyframe" {
            client.requireKeyframe()
            streamer.requestKeyFrame()
            return
        }

        if type == "stream.config" {
            var cfg = streamConfig
            if let d = json["displayIndex"] as? Int { cfg.displayIndex = max(0, min(15, d)) }
            if let f = json["fps"] as? Int { cfg.fps = max(5, min(120, f)) }
            if let q = json["quality"] as? Int { cfg.quality = max(30, min(95, q)) }
            if let s = json["scale"] as? Double { cfg.scale = max(0.5, min(2.0, s)) }
            if let c = json["codec"] as? String {
                client.codec = c
                cfg.codec = SharedCodec.choose(activeClients().map(\.codec))
            }
            if let a = json["audio"] as? Bool { cfg.audio = a }
            streamConfig = cfg
            streamer.updateConfig(cfg)
            streamer.requestKeyFrame()
            broadcastState()
            return
        }

        // Stopping the assistant is always allowed.
        if type == "assistant.stop" {
            assistant.stop()
            return
        }

        // Paused from the menu bar: nothing on this Mac may be read or touched.
        guard !isPaused else {
            let now = ProcessInfo.processInfo.systemUptime
            if now - client.lastPausedNotice > 3 {
                client.lastPausedNotice = now
                client.sendJSON(["t": "toast", "level": "warn", "message": "MacDeck is paused on your Mac"])
            }
            return
        }

        if type == "clipboard.get" {
            // The app that owns the clipboard may take its time to hand it over.
            systemQueue.async { [weak self, weak client] in
                guard let self, let client else { return }
                client.sendJSON(["t": "clipboard", "text": self.system.getClipboard(), "updatedAt": Int64(Date().timeIntervalSince1970 * 1000)])
            }
            return
        }

        let activeDisplay = streamConfig.displayIndex
        if type.hasPrefix("mouse.") || type.hasPrefix("key.") || type == "gesture" || type == "shortcut" { assistant.personTookOver() }

        switch type {
        case "assistant.start":
            assistant.begin(json["text"] as? String ?? "", placeID: json["place"] as? String)
        case "assistant.guide":
            assistant.guide(json["text"] as? String ?? "")
        case "assistant.pause":
            assistant.pause()
        case "assistant.resume":
            assistant.resume()
        case "assistant.answer":
            assistant.answer(json["id"] as? String ?? "", with: json["text"] as? String ?? "")
        case "assistant.decide":
            // Anything but a clear yes is a no.
            assistant.decide(json["id"] as? String ?? "", allows: json["allow"] as? Bool ?? false, forWholeTask: json["always"] as? Bool ?? false)
        case "dialog.answer":
            guard let id = json["id"] as? String else { return }
            answerDialog(id, json) { [weak client] outcome in
                guard outcome != .done else { return }
                client?.sendJSON(["t": "toast", "level": "warn", "message": outcome == .gone
                    ? "Your Mac isn't asking this anymore" : "macOS didn't accept that. Click the button on your Mac's screen."])
            }
        case "assistant.clear":
            assistant.clear()
        case "mouse.move":
            let dx = json["dx"] as? Double ?? 0
            let dy = json["dy"] as? Double ?? 0
            let confined = json["confine"] as? Bool ?? false
            input.mouseMoveRelative(dx: dx, dy: dy, confinedTo: confined ? activeDisplay : nil)
            acknowledgePointer(from: client, message: json)
        case "mouse.abs":
            if let x = json["x"] as? Double, let y = json["y"] as? Double {
                input.mouseMoveAbsolute(normX: x, normY: y, displayIndex: activeDisplay)
                acknowledgePointer(from: client, message: json)
            }
        case "mouse.down":
            let btn = json["button"] as? String ?? "left"
            client.heldButtons.insert(btn)
            input.mouseButton(button: btn, down: true, count: json["count"] as? Int ?? 1, normX: json["x"] as? Double, normY: json["y"] as? Double, displayIndex: activeDisplay)
        case "mouse.up":
            let btn = json["button"] as? String ?? "left"
            client.heldButtons.remove(btn)
            input.mouseButton(button: btn, down: false, normX: json["x"] as? Double, normY: json["y"] as? Double, displayIndex: activeDisplay)
        case "mouse.click":
            let btn = json["button"] as? String ?? "left"
            let count = json["count"] as? Int ?? 1
            input.mouseClick(button: btn, count: count, onlyLast: json["onlyLast"] as? Bool ?? false, normX: json["x"] as? Double, normY: json["y"] as? Double, displayIndex: activeDisplay)
            if json["x"] != nil { acknowledgePointer(from: client, message: json) }
            if client.drawsCursor, btn == "left" { reportTextFocus(to: client) }
        case "mouse.scroll":
            let dx = json["dx"] as? Double ?? 0
            let dy = json["dy"] as? Double ?? 0
            input.mouseScroll(dx: dx, dy: dy)
        case "gesture":
            if let name = json["name"] as? String { input.triggerGesture(name) }
        case "key.down":
            if let code = json["code"] as? String {
                client.heldKeys.insert(code)
                input.keyEvent(code: code, down: true, modifiers: json["modifiers"] as? [String] ?? [])
            }
        case "key.up":
            if let code = json["code"] as? String {
                client.heldKeys.remove(code)
                input.keyEvent(code: code, down: false, modifiers: json["modifiers"] as? [String] ?? [])
            }
        case "key.tap":
            if let code = json["code"] as? String {
                input.keyTap(code: code, modifiers: json["modifiers"] as? [String] ?? [])
            }
        case "key.text":
            if let str = json["text"] as? String {
                input.typeUnicodeText(str)
            }
        case "shortcut":
            if let name = json["name"] as? String { input.triggerShortcut(name) }
        case "sys.volume":
            // A slider sends values faster than the Mac can take them. Only the newest matters.
            guard let value = json["value"] as? Int else { return }
            volumeTarget = value
            systemQueue.async { [weak self] in
                guard let self, let target = self._volumeTarget.exchange(nil) else { return }
                self.system.setVolume(target)
                self.broadcastState()
            }
        case let name where name.hasPrefix("sys.") || name.hasPrefix("app.") || name.hasPrefix("window.") || name == "clipboard.set":
            systemQueue.async { [weak self, weak client] in
                guard let self, let client else { return }
                self.handleSystemMessage(client: client, type: name, json: json)
            }
        case "files.list":
            let reqId = json["reqId"] as? String ?? ""
            fileQueue.async { [weak self, weak client] in
                guard let self, let client else { return }
                let listing = self.system.listDirectory(path: json["path"] as? String)
                if let encoded = try? JSONEncoder().encode(listing),
                   let obj = try? JSONSerialization.jsonObject(with: encoded) {
                    client.sendJSON(["t": "rpc.res", "reqId": reqId, "ok": true, "data": obj])
                }
            }
        case "files.reveal":
            let reqId = json["reqId"] as? String ?? ""
            if let p = json["path"] as? String {
                system.revealInFinder(path: p)
            }
            client.sendJSON(["t": "rpc.res", "reqId": reqId, "ok": true, "data": ["ok": true]])
        case "terminal.exec":
            let reqId = json["reqId"] as? String ?? ""
            let cmd = json["command"] as? String ?? ""
            let cwd = json["cwd"] as? String
            DispatchQueue.global(qos: .userInitiated).async { [weak self, weak client] in
                guard let self = self, let client = client else { return }
                let result = self.system.executeShell(command: cmd, cwd: cwd)
                if let encoded = try? JSONEncoder().encode(result),
                   let obj = try? JSONSerialization.jsonObject(with: encoded) {
                    client.sendJSON(["t": "rpc.res", "reqId": reqId, "ok": true, "data": obj])
                }
            }
        default:
            break
        }
    }

    private func handleSystemMessage(client: WSClient, type: String, json: [String: Any]) {
        switch type {
        case "sys.mute":
            if let m = json["muted"] as? Bool {
                system.setMuted(m)
                broadcastState()
            }
        case "sys.brightness":
            if let v = json["value"] as? Int {
                system.setBrightness(v)
                broadcastState()
            }
        case "sys.media":
            if let action = json["action"] as? String { system.mediaAction(action) }
        case "sys.power":
            if let action = json["action"] as? String {
                let confirmed = json["confirm"] as? Bool ?? false
                _ = system.powerAction(action, confirmed: confirmed)
            }
        case "sys.toggle":
            if let name = json["name"] as? String {
                let explicit = json["value"] as? Bool
                if name == "dark_mode" {
                    system.toggleDarkMode(to: explicit)
                } else if name == "caffeinate" {
                    system.setCaffeinate(explicit ?? !system.isCaffeinateActive())
                }
                broadcastState()
            }
        case "sys.display":
            if let idx = json["index"] as? Int {
                queue.async {
                    self.streamConfig.displayIndex = max(0, min(15, idx))
                    self.streamer.updateConfig(self.streamConfig)
                    self.broadcastState()
                }
            }
        case "app.activate":
            if let id = json["bundleId"] as? String {
                system.activateApp(bundleId: id)
                broadcastState()
            }
        case "app.hide":
            if let id = json["bundleId"] as? String {
                system.hideApp(bundleId: id)
                broadcastState()
            }
        case "app.quit":
            if let id = json["bundleId"] as? String {
                system.quitApp(bundleId: id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.broadcastState() }
            }
        case "app.launch":
            if let target = json["nameOrPath"] as? String {
                system.launchApp(nameOrPath: target)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.broadcastState() }
            }
        case "window.tile":
            if let layout = json["layout"] as? String {
                system.tileFocusedWindow(layout: layout)
            }
        case "clipboard.set":
            if let str = json["text"] as? String {
                let paste = json["paste"] as? Bool ?? false
                system.setClipboard(str, andPaste: paste)
                client.sendJSON(["t": "toast", "level": "success", "message": paste ? "Pasted to Mac" : "Copied to Mac clipboard"])
                broadcastState()
            }
        case "sys.update" where SystemController.isDownload:
            SystemController.openDownloadPage()
            broadcastToast(level: "info", message: "The download page is open on your Mac.")
        case "sys.update":
            broadcastToast(level: "info", message: "Updating MacDeck on Mac (~15s)… reconnecting automatically.")
            system.triggerSelfUpdate { [weak self] in
                self?.broadcastToast(level: "error", message: "The update didn't finish. Your Mac is still running the version it had.")
            }
        default:
            break
        }
    }

    private func broadcastBinary(packet: Data, type: FramePacketType, seq: UInt32, isKeyframe: Bool) {
        var needsKeyframe = false
        for client in activeClients() {
            if type == .pcmAudio {
                // Sound that arrives late is worse than a gap, and it would delay the picture too.
                if !client.isBacklogged { client.sendBinary(packet) }
            } else if client.admitFrame(seq: seq, isKeyframe: isKeyframe, kind: type) {
                client.sendVideo(packet, seq: seq)
            } else if client.awaitsKeyframe {
                needsKeyframe = true
            }
        }
        if needsKeyframe { streamer.requestKeyFrame() }
    }

    private func snapshot() -> SystemStateSnapshot {
        system.snapshot(paused: isPaused, network: networkInfo, streamConfig: streamConfig)
    }

    private func broadcastState() {
        // A snapshot takes a while, so requests that pile up behind one share the next.
        guard !activeClients().isEmpty, !_stateIsQueued.exchange(true) else { return }
        systemQueue.async { [weak self] in
            guard let self else { return }
            self.stateIsQueued = false
            self.sendState(to: self.activeClients())
        }
    }

    // MARK: - Dialogs

    private struct DialogWait {
        let connection: NWConnection
        let known: String
    }

    /// `button` names one of the dialog's buttons. `allow` picks the yes or no of a plain question.
    private func answerDialog(_ id: String, _ json: [String: Any], completion: @escaping (DialogWatcher.Outcome) -> Void) {
        let dialog = dialogs.dialogs.first { $0.id == id }
        let button = json["button"] as? Int ?? (json["allow"] as? Bool).flatMap { $0 ? dialog?.allow : dialog?.deny }
        guard dialog != nil, let button else {
            completion(.gone)
            return
        }
        dialogs.answer(id, button: button, completion: completion)
    }

    /// While paused, nothing on this Mac's screen may be seen.
    private var visibleDialogs: [MacDialog] { isPaused ? [] : dialogs.dialogs }

    private func broadcastDialogs() { sendDialogs(to: activeClients().filter(\.drawsCursor)) }

    private func sendDialogs(to targets: [WSClient]) {
        guard !targets.isEmpty, let data = try? JSONEncoder().encode(visibleDialogs),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        targets.forEach { $0.sendJSON(["t": "dialogs", "data": object]) }
    }

    private func sendDialogs(on connection: NWConnection) {
        struct Answer: Encodable {
            let dialogs: [MacDialog]
            let alerts: [String]
        }
        sendEncodable(connection, status: "200 OK", value: Answer(dialogs: visibleDialogs, alerts: isPaused ? [] : dialogs.alertedIDs))
    }

    private func answerDialogWaits() {
        let current = dialogs.alertedIDs.joined(separator: ",")
        for (id, wait) in dialogWaits where wait.known != current {
            dialogWaits[id] = nil
            sendDialogs(on: wait.connection)
        }
    }

    private func notify(_ new: [MacDialog], withdraw: [String]) {
        guard push.isReady else { return }
        let mac = networkInfo.hostname
        for device in auth.pushTokens {
            if !isPaused {
                // An old question is worse than none, so Apple drops it if the phone stays off for ten minutes.
                for dialog in new { send(PushSender.alert(for: dialog, on: mac), to: device, id: dialog.id, lifetime: 600) }
            }
            if !withdraw.isEmpty { send(PushSender.withdrawal(of: withdraw), to: device, id: nil, lifetime: 600) }
        }
    }

    private func send(_ payload: [String: Any], to device: (token: String, pushToken: String), id: String?, lifetime: TimeInterval) {
        push.send(payload, to: device.pushToken, id: id, expiresIn: lifetime) { [weak self] result in
            switch result {
            case .sent: break
            // Unless the phone has registered a newer one meanwhile.
            case .tokenIsDead: self?.auth.removePushToken(device.pushToken, for: device.token)
            case .failed(let reason): print("[MacDeck] Notification not sent: \(reason)")
            }
        }
    }

    func broadcast(_ status: AssistantStatus) {
        sendAssistant(status, to: activeClients().filter(\.drawsCursor))
    }

    private func sendAssistant(_ status: AssistantStatus, to targets: [WSClient]) {
        guard !targets.isEmpty, let data = try? JSONEncoder().encode(status),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        targets.forEach { $0.sendJSON(["t": "assistant", "data": object]) }
    }

    private func sendState(to client: WSClient) {
        systemQueue.async { [weak self] in self?.sendState(to: [client]) }
    }

    private func sendState(to targets: [WSClient]) {
        guard !targets.isEmpty,
              let encoded = try? JSONEncoder().encode(snapshot()),
              let object = try? JSONSerialization.jsonObject(with: encoded) else { return }
        targets.forEach { $0.sendJSON(["t": "state", "data": object]) }
    }

    // MARK: - HTTP Helpers

    private func extractBearer(_ header: String?) -> String? {
        guard let h = header, h.lowercased().hasPrefix("bearer ") else { return nil }
        return String(h.dropFirst(7)).trimmingCharacters(in: .whitespaces)
    }

    private func sendEncodable<T: Encodable>(_ connection: NWConnection, status: String, value: T) {
        if let data = try? JSONEncoder().encode(value) {
            sendHTTPResponse(connection, status: status, contentType: "application/json", body: data)
        } else {
            sendHTTPResponse(connection, status: "500 Internal Server Error", contentType: "application/json", body: Data("{\"error\":\"encode\"}".utf8))
        }
    }

    private func sendJSONObject(_ connection: NWConnection, status: String, object: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        sendHTTPResponse(connection, status: status, contentType: "application/json", body: data)
    }

    private func sendHTTPResponse(_ connection: NWConnection, status: String, contentType: String, extraHeaders: [String: String] = [:], body: Data) {
        var headerLines = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Connection: close"
        ]
        for (k, v) in extraHeaders {
            headerLines.append("\(k): \(v)")
        }
        var response = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    /// Sends a file a piece at a time, so a large one never has to fit in memory.
    private func sendFile(at url: URL, on connection: NWConnection) {
        let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, let size = values?.fileSize,
              let file = try? FileHandle(forReadingFrom: url) else {
            sendJSONObject(connection, status: "404 Not Found", object: ["error": "File not readable"])
            return
        }
        // A file name may hold line breaks, which would end the header early.
        let name = String(url.lastPathComponent.unicodeScalars.map { $0 == "\"" || $0.value < 32 ? "_" : Character($0) })
        let header = [
            "HTTP/1.1 200 OK",
            "Content-Type: application/octet-stream",
            "Content-Length: \(size)",
            "Content-Disposition: attachment; filename=\"\(name)\"",
            "Connection: close",
            "", ""
        ].joined(separator: "\r\n")
        sendPieces(of: file, remaining: size, after: Data(header.utf8), on: connection)
    }

    private func sendPieces(of file: FileHandle, remaining: Int, after piece: Data, on connection: NWConnection) {
        connection.send(content: piece, completion: .contentProcessed { [weak self] error in
            guard let self, error == nil, remaining > 0 else {
                try? file.close()
                connection.cancel()
                return
            }
            self.fileQueue.async {
                let next = (try? file.read(upToCount: min(remaining, 1 << 20))) ?? Data()
                guard !next.isEmpty else {
                    try? file.close()
                    connection.cancel()
                    return
                }
                self.sendPieces(of: file, remaining: remaining - next.count, after: next, on: connection)
            }
        })
    }

    private static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "json", "webmanifest": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - RFC 6455 WebSocket Client

final class WSClient {
    let id = UUID()
    let token: String
    let deviceName: String
    private let connection: NWConnection
    private var reader = WebSocketReader()
    private let sendLock = NSLock()
    // Guarded by sendLock.
    private var closed = false
    private var flow = FlowControl()
    private var pendingBytes = 0

    /// Used on the system queue only.
    var toldTextFocus = false

    // Used on the server queue only.
    var drawsCursor = false
    /// The video format it asked for.
    var codec = "auto"
    var lastPointerInput = 0
    var nextRouteCheck: TimeInterval = 0
    var routeChecks = 0
    var lastPausedNotice: TimeInterval = 0
    var heldKeys: Set<String> = []
    var heldButtons: Set<String> = []
    private(set) var lastHeardAt = ProcessInfo.processInfo.systemUptime

    /// The peer's IP address without port or interface.
    var remoteHost: String {
        guard case .hostPort(let host, _) = connection.endpoint else { return "" }
        return String("\(host)".split(separator: "%")[0])
    }

    var onText: ((String) -> Void)?
    var onClose: (() -> Void)?
    /// The network took a frame for a client that doesn't ack, after this long.
    var onHandedOff: ((TimeInterval) -> Void)?

    init(connection: NWConnection, token: String, deviceName: String) {
        self.connection = connection
        self.token = token
        self.deviceName = deviceName
    }

    private func withFlow<T>(_ body: (inout FlowControl) -> T) -> T {
        sendLock.lock()
        defer { sendLock.unlock() }
        return body(&flow)
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func flowState(fps: Int) -> FlowControl.State { withFlow { $0.state(now: now, fps: fps) } }
    func admitFrame(seq: UInt32, isKeyframe: Bool, kind: FramePacketType) -> Bool {
        withFlow { $0.admit(seq: seq, isKeyframe: isKeyframe, kind: kind, now: now) }
    }
    func acknowledgeFrame(seq: UInt32) -> TimeInterval? { withFlow { $0.acknowledge(seq: seq, now: now) } }
    func requireKeyframe() { withFlow { $0.requireKeyframe() } }
    var awaitsKeyframe: Bool { withFlow { $0.awaitsKeyframe(now: now) } }

    var isClosed: Bool {
        sendLock.lock()
        defer { sendLock.unlock() }
        return closed
    }

    /// Whether more is waiting to be sent than a good link ever leaves waiting.
    var isBacklogged: Bool {
        sendLock.lock()
        defer { sendLock.unlock() }
        return pendingBytes > 512_000
    }

    func startReading() {
        receiveLoop()
    }

    func sendJSON(_ obj: [String: Any]) {
        // Checked first, because an unusual number throws an exception that `try` can't catch.
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        sendFrame(opcode: 0x01, payload: data)
    }

    func sendBinary(_ data: Data) {
        sendFrame(opcode: 0x02, payload: data)
    }

    func sendVideo(_ packet: Data, seq: UInt32) {
        sendFrame(opcode: 0x02, payload: packet) { [weak self] in
            guard let self, let delay = self.withFlow({ $0.handedOff(seq: seq, now: self.now) }) else { return }
            self.onHandedOff?(delay)
        }
    }

    /// `code` tells the client why, for the cases where it should do something other than reconnect.
    func close(code: UInt16? = nil) {
        sendLock.lock()
        let alreadyClosed = closed
        closed = true
        sendLock.unlock()
        guard !alreadyClosed else { return }
        let connection = connection
        if let code {
            let reason = Data([UInt8(code >> 8), UInt8(code & 0xFF)])
            connection.send(content: Self.frame(opcode: 0x08, payload: reason), completion: .contentProcessed { _ in connection.cancel() })
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { connection.cancel() }
        } else {
            connection.cancel()
        }
        onClose?()
    }

    private func sendFrame(opcode: UInt8, payload: Data, onHandedOff: (() -> Void)? = nil) {
        let frame = Self.frame(opcode: opcode, payload: payload)
        sendLock.lock()
        let isOpen = !closed
        if isOpen { pendingBytes += frame.count }
        let isHopeless = pendingBytes > 64_000_000
        sendLock.unlock()
        guard isOpen else { return }
        guard !isHopeless else {
            close()
            return
        }

        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            self.sendLock.lock()
            self.pendingBytes -= frame.count
            self.sendLock.unlock()
            if error != nil {
                self.close()
            } else {
                onHandedOff?()
            }
        })
    }

    private static func frame(opcode: UInt8, payload: Data) -> Data {
        var frame = Data(capacity: payload.count + 10)
        frame.append(0x80 | opcode)
        let len = payload.count
        if len < 126 {
            frame.append(UInt8(len))
        } else if len <= 65535 {
            frame.append(126)
            withUnsafeBytes(of: UInt16(len).bigEndian) { frame.append(contentsOf: $0) }
        } else {
            frame.append(127)
            withUnsafeBytes(of: UInt64(len).bigEndian) { frame.append(contentsOf: $0) }
        }
        frame.append(payload)
        return frame
    }

    private func receiveLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isClosed else { return }
            if let data, !data.isEmpty {
                self.lastHeardAt = self.now
                self.reader.append(data)
                self.readMessages()
            }
            if isComplete || error != nil {
                self.close()
            } else {
                self.receiveLoop()
            }
        }
    }

    private func readMessages() {
        do {
            while !isClosed, let message = try reader.next() {
                switch message {
                case .text(let text): onText?(text)
                case .ping(let payload): sendFrame(opcode: 0x0A, payload: Data(payload))
                case .close: close(code: 1000)
                }
            }
        } catch {
            close(code: 1002)
        }
    }
}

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

    private let queue = DispatchQueue(label: "com.macdeck.server", qos: .userInteractive)
    private var listener: NWListener?
    private var clients: [UUID: WSClient] = [:]
    private let clientsLock = NSLock()
    private var stateTimer: DispatchSourceTimer?
    private var pointerTimer: DispatchSourceTimer?
    private var lastPointer: CGPoint?
    private let cursor = CursorTracker()
    private let pathMonitor = NWPathMonitor()
    let wakefulness = Wakefulness()
    /// State snapshots and system controls run AppleScript and command line tools.
    /// Off the server queue, they can't hold up a pointer move.
    private let systemQueue = DispatchQueue(label: "com.macdeck.system", qos: .userInitiated)

    var isPaused: Bool = false {
        didSet { broadcastState() }
    }
    var streamConfig = StreamConfig()
    var networkInfo: NetworkInfo

    init(port: UInt16, webRoot: URL, auth: AuthManager, input: InputController, system: SystemController, streamer: ScreenStreamer) {
        self.port = port
        self.webRoot = webRoot
        self.auth = auth
        self.input = input
        self.system = system
        self.streamer = streamer
        self.networkInfo = TailscaleDiscovery.discover(port: Int(port))

        self.streamer.onPacket = { [weak self] packet, type, seq, isKeyframe in
            self?.broadcastBinary(packet: packet, type: type, seq: seq, isKeyframe: isKeyframe)
        }
        self.streamer.mayEncode = { [weak self] in
            guard let self else { return false }
            let fps = self.streamConfig.fps
            return self.activeClients().allSatisfy { $0.canTakeFrame(fps: fps) }
        }
        self.streamer.onGlow = { [weak self] colors in
            self?.activeClients().filter(\.drawsCursor).forEach { $0.sendJSON(["t": "glow", "c": colors]) }
        }
        self.cursor.onImage = { [weak self] message in
            self?.activeClients().filter(\.drawsCursor).forEach { $0.sendJSON(message) }
        }
        self.streamer.onError = { [weak self] message in
            self?.broadcastToast(level: "warn", message: message)
        }
        self.streamer.onDisplaysChanged = { [weak self] newIndex in
            guard let self = self else { return }
            self.streamConfig.displayIndex = newIndex
            self.broadcastState()
        }

        let wsNC = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ] {
            wsNC.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.queue.async { self?.broadcastState() }
            }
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

    func refreshNetworkInfo() {
        networkInfo = TailscaleDiscovery.discover(port: Int(port))
        broadcastState()
    }

    func start() throws {
        try startListener()
        startTimers()
        // Tailscale can come up, move or go away long after launch.
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            self?.systemQueue.asyncAfter(deadline: .now() + 1) { self?.refreshNetworkInfo() }
        }
        pathMonitor.start(queue: systemQueue)
    }

    private func startListener() throws {
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        tcpOptions.enableKeepalive = true
        tcpOptions.keepaliveIdle = 10
        tcpOptions.keepaliveInterval = 5
        tcpOptions.keepaliveCount = 3
        let params = NWParameters(tls: nil, tcp: tcpOptions)
        params.allowLocalEndpointReuse = true
        let nwPort = NWEndpoint.Port(rawValue: port)!
        let listener = try NWListener(using: params, on: nwPort)

        listener.newConnectionHandler = { [weak self] connection in
            self?.handleNewConnection(connection)
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            if case .failed(let err) = state {
                print("[MacDeck] Listener failed, restarting: \(err)")
                listener?.cancel()
                self?.queue.asyncAfter(deadline: .now() + 1) {
                    guard let self, self.listener === listener else { return }
                    try? self.startListener()
                }
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func startTimers() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 3.0)
        timer.setEventHandler { [weak self] in
            self?.dropSilentClients()
            self?.broadcastState()
            self?.reportRoutes()
        }
        timer.resume()
        self.stateTimer = timer

        // Catches pointer movement made at the Mac itself. Remote moves are answered at once.
        let pointer = DispatchSource.makeTimerSource(queue: queue)
        pointer.schedule(deadline: .now() + 1, repeating: 1.0 / 30)
        pointer.setEventHandler { [weak self] in self?.reportPointerIfMoved() }
        pointer.resume()
        self.pointerTimer = pointer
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
        for client in activeClients() where client.sendsHeartbeat && now - client.lastHeardAt > 10 {
            client.close()
        }
    }

    private func reportRoutes() {
        let now = ProcessInfo.processInfo.systemUptime
        for client in activeClients() where client.drawsCursor && now - client.lastRouteCheck > 12 {
            client.lastRouteCheck = now
            systemQueue.async { [weak client] in
                guard let client, let route = TailscaleDiscovery.route(to: client.remoteHost) else { return }
                client.sendJSON(["t": "route", "direct": route.direct, "relay": route.relay])
            }
        }
    }

    /// The pointer is left out of the video only when every connected client draws its own.
    private func updateCursorCapture() {
        let everyoneDraws = activeClients().allSatisfy(\.drawsCursor)
        guard streamConfig.showsCursor == everyoneDraws else { return }
        streamConfig.showsCursor = !everyoneDraws
        streamer.updateConfig(streamConfig)
    }

    func stop() {
        stateTimer?.cancel()
        stateTimer = nil
        pointerTimer?.cancel()
        pointerTimer = nil
        pathMonitor.cancel()
        cursor.stop()
        listener?.cancel()
        listener = nil
        Task { await streamer.stop() }
        clientsLock.lock()
        let all = Array(clients.values)
        clients.removeAll()
        clientsLock.unlock()
        all.forEach { $0.close() }
    }

    func disconnectToken(_ token: String) {
        clientsLock.lock()
        let targets = clients.values.filter { $0.token == token }
        clientsLock.unlock()
        targets.forEach { $0.close() }
    }

    // MARK: - Connection Handling

    private func handleNewConnection(_ connection: NWConnection) {
        // Tailscale encrypts what it carries. Plain Wi-Fi doesn't, so it has to be switched on.
        guard HostSettings.allowsLocalNetwork(hasTailscale: networkInfo.tailscaleIP != nil)
                || NetworkTrust.isPrivate(connection.endpoint) else {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        readHTTPRequest(on: connection, buffer: Data())
    }

    private func readHTTPRequest(on connection: NWConnection, buffer: Data) {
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
                if currentBody.count < contentLength && !isComplete {
                    self.readHTTPBody(on: connection, method: method, rawTarget: rawTarget, headers: headers, body: currentBody, expectedLength: contentLength)
                } else {
                    self.routeHTTP(connection: connection, method: method, rawTarget: rawTarget, headers: headers, body: currentBody)
                }
            } else if isComplete || acc.count > 1_048_576 {
                connection.cancel()
            } else {
                self.readHTTPRequest(on: connection, buffer: acc)
            }
        }
    }

    private func readHTTPBody(on connection: NWConnection, method: String, rawTarget: String, headers: [String: String], body: Data, expectedLength: Int) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262144) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil {
                connection.cancel()
                return
            }
            var acc = body
            if let d = data { acc.append(d) }
            if acc.count >= expectedLength {
                self.routeHTTP(connection: connection, method: method, rawTarget: rawTarget, headers: headers, body: acc)
            } else if isComplete {
                // The upload was cut off. Saving half a file would look like success.
                connection.cancel()
            } else {
                self.readHTTPBody(on: connection, method: method, rawTarget: rawTarget, headers: headers, body: acc, expectedLength: expectedLength)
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

            if method == "GET" && path == "/api/files" {
                let listing = system.listDirectory(path: query["path"])
                sendEncodable(connection, status: "200 OK", value: listing)
                return
            }

            if method == "GET" && path == "/api/files/download" {
                guard let reqPath = query["path"], !reqPath.isEmpty else {
                    sendJSONObject(connection, status: "400 Bad Request", object: ["error": "Missing path"])
                    return
                }
                let fileURL = URL(fileURLWithPath: (reqPath as NSString).expandingTildeInPath)
                guard let data = try? Data(contentsOf: fileURL) else {
                    sendJSONObject(connection, status: "404 Not Found", object: ["error": "File not readable"])
                    return
                }
                let fileName = fileURL.lastPathComponent.replacingOccurrences(of: "\"", with: "_")
                sendHTTPResponse(
                    connection,
                    status: "200 OK",
                    contentType: "application/octet-stream",
                    extraHeaders: ["Content-Disposition": "attachment; filename=\"\(fileName)\""],
                    body: data
                )
                return
            }

            if method == "POST" && path == "/api/files/upload" {
                let name = query["name"] ?? "upload.bin"
                let dir = query["dir"]
                do {
                    let saved = try system.saveUploadedFile(data: body, directory: dir, fileName: name)
                    sendJSONObject(connection, status: "200 OK", object: ["ok": true, "path": saved.path, "size": body.count])
                } catch {
                    sendJSONObject(connection, status: "500 Internal Server Error", object: ["error": error.localizedDescription])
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
                guard !isPaused else {
                    sendJSONObject(connection, status: "423 Locked", object: ["error": "Remote control is paused on Mac"])
                    return
                }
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
        client.sendsHeartbeat = client.drawsCursor
        client.onText = { [weak self, weak client] text in
            guard let self = self, let client = client else { return }
            self.handleWSMessage(client: client, text: text)
        }
        client.onClose = { [weak self, weak client] in
            guard let self = self, let client = client else { return }
            self.removeClient(client)
        }

        connection.send(content: Data(handshake.utf8), completion: .contentProcessed { [weak self] err in
            guard let self = self, err == nil else {
                connection.cancel()
                return
            }
            self.clientsLock.lock()
            self.clients[client.id] = client
            self.clientsLock.unlock()

            self.auth.setConnected(token: session.token, connected: true, deviceName: deviceHint)
            self.wakefulness.clientsChanged(anyConnected: true)
            client.startReading()
            self.sendState(to: client)
            if let codec = query["codec"] { self.streamConfig.codec = codec }
            if let fps = query["fps"].flatMap(Int.init) { self.streamConfig.fps = max(5, min(120, fps)) }
            if let quality = query["quality"].flatMap(Int.init) { self.streamConfig.quality = max(30, min(95, quality)) }
            if let scale = query["scale"].flatMap(Double.init) { self.streamConfig.scale = max(0.5, min(2.0, scale)) }
            self.streamConfig.showsCursor = !self.activeClients().allSatisfy(\.drawsCursor)
            self.streamer.updateConfig(self.streamConfig)
            if client.drawsCursor {
                self.cursor.start()
                if let image = self.cursor.lastMessage { client.sendJSON(image) }
                self.sendPointer(self.input.cursorPosition(on: self.streamConfig.displayIndex), to: client)
            }
            if self.streamConfig.codec != "h264", let cached = self.streamer.lastJpegPacket {
                client.sendBinary(cached)
            }
            self.streamer.requestKeyFrame()

            Task { await self.streamer.start() }
        })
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
        input.releaseAll()
        if !otherCursorClients { cursor.stop() }
        if nowEmpty {
            wakefulness.clientsChanged(anyConnected: false)
            Task { await streamer.stop() }
        } else {
            updateCursorCapture()
            // Whoever left may have been the one holding frames back.
            streamer.pump()
        }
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
                if client.needsKeyframe { streamer.requestKeyFrame() }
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
            if let d = json["displayIndex"] as? Int { cfg.displayIndex = d }
            if let f = json["fps"] as? Int { cfg.fps = max(5, min(120, f)) }
            if let q = json["quality"] as? Int { cfg.quality = max(30, min(95, q)) }
            if let s = json["scale"] as? Double { cfg.scale = max(0.5, min(2.0, s)) }
            if let c = json["codec"] as? String { cfg.codec = c }
            if let a = json["audio"] as? Bool { cfg.audio = a }
            streamConfig = cfg
            streamer.updateConfig(cfg)
            streamer.requestKeyFrame()
            broadcastState()
            return
        }

        if type == "clipboard.get" {
            let text = system.getClipboard()
            client.sendJSON(["t": "clipboard", "text": text, "updatedAt": Int64(Date().timeIntervalSince1970 * 1000)])
            return
        }

        // Guard input & system actions if paused from Mac Menu Bar
        guard !isPaused else {
            client.sendJSON(["t": "toast", "level": "warn", "message": "Remote control is paused on your Mac"])
            return
        }

        let activeDisplay = streamConfig.displayIndex

        switch type {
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
            input.mouseButton(button: btn, down: true, count: json["count"] as? Int ?? 1, normX: json["x"] as? Double, normY: json["y"] as? Double, displayIndex: activeDisplay)
        case "mouse.up":
            let btn = json["button"] as? String ?? "left"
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
                input.keyEvent(code: code, down: true, modifiers: json["modifiers"] as? [String] ?? [])
            }
        case "key.up":
            if let code = json["code"] as? String {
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
        case let name where name.hasPrefix("sys.") || name.hasPrefix("app.") || name.hasPrefix("window.") || name == "clipboard.set":
            systemQueue.async { [weak self, weak client] in
                guard let self, let client else { return }
                self.handleSystemMessage(client: client, type: name, json: json)
            }
        case "files.list":
            let reqId = json["reqId"] as? String ?? ""
            let listing = system.listDirectory(path: json["path"] as? String)
            if let encoded = try? JSONEncoder().encode(listing),
               let obj = try? JSONSerialization.jsonObject(with: encoded) {
                client.sendJSON(["t": "rpc.res", "reqId": reqId, "ok": true, "data": obj])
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
        case "sys.volume":
            if let v = json["value"] as? Int {
                system.setVolume(v)
                broadcastState()
            }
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
                    self.streamConfig.displayIndex = max(0, idx)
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
        case "sys.update":
            broadcastToast(level: "info", message: "Updating MacDeck on Mac (~15s)… reconnecting automatically.")
            system.triggerSelfUpdate()
        default:
            break
        }
    }

    private func broadcastBinary(packet: Data, type: FramePacketType, seq: UInt32, isKeyframe: Bool) {
        for client in activeClients() {
            if type != .pcmAudio, !client.admitFrame(seq: seq, isKeyframe: isKeyframe) { continue }
            client.sendBinary(packet)
        }
    }

    private func snapshot() -> SystemStateSnapshot {
        system.snapshot(paused: isPaused, network: networkInfo, streamConfig: streamConfig)
    }

    private func broadcastState() {
        guard !activeClients().isEmpty else { return }
        systemQueue.async { [weak self] in
            guard let self else { return }
            self.sendState(to: self.activeClients())
        }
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
    private var readBuffer = Data()
    private var closed = false
    private let sendLock = NSLock()
    private var flow = FlowControl()

    /// Used on the system queue only.
    var toldTextFocus = false

    // Used on the server queue only.
    var drawsCursor = false
    var sendsHeartbeat = false
    var lastPointerInput = 0
    var lastRouteCheck: TimeInterval = 0
    private(set) var lastHeardAt = ProcessInfo.processInfo.systemUptime

    /// The peer's IP address without port or interface.
    var remoteHost: String {
        guard case .hostPort(let host, _) = connection.endpoint else { return "" }
        return String("\(host)".split(separator: "%")[0])
    }

    var onText: ((String) -> Void)?
    var onClose: (() -> Void)?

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

    func canTakeFrame(fps: Int) -> Bool { withFlow { $0.isOpen(now: now, fps: fps) } }
    func admitFrame(seq: UInt32, isKeyframe: Bool) -> Bool { withFlow { $0.admit(seq: seq, isKeyframe: isKeyframe, now: now) } }
    func acknowledgeFrame(seq: UInt32) -> TimeInterval? { withFlow { $0.acknowledge(seq: seq, now: now) } }
    func requireKeyframe() { withFlow { $0.requireKeyframe() } }
    var needsKeyframe: Bool { withFlow { $0.needsKeyframe } }

    func startReading() {
        receiveLoop()
    }

    func sendJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        sendFrame(opcode: 0x01, payload: data)
    }

    func sendBinary(_ data: Data) {
        sendFrame(opcode: 0x02, payload: data)
    }

    func close() {
        sendLock.lock()
        let alreadyClosed = closed
        closed = true
        sendLock.unlock()
        guard !alreadyClosed else { return }
        connection.cancel()
        onClose?()
    }

    private func sendFrame(opcode: UInt8, payload: Data) {
        sendLock.lock()
        if closed {
            sendLock.unlock()
            return
        }
        sendLock.unlock()

        var frame = Data(capacity: payload.count + 10)
        frame.append(0x80 | opcode)
        let len = payload.count
        if len < 126 {
            frame.append(UInt8(len))
        } else if len <= 65535 {
            frame.append(126)
            var u16 = UInt16(len).bigEndian
            withUnsafeBytes(of: &u16) { frame.append(contentsOf: $0) }
        } else {
            frame.append(127)
            var u64 = UInt64(len).bigEndian
            withUnsafeBytes(of: &u64) { frame.append(contentsOf: $0) }
        }
        frame.append(payload)

        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            if error != nil {
                self?.close()
            }
        })
    }

    private func receiveLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil {
                self.close()
                return
            }
            if let d = data, !d.isEmpty {
                self.lastHeardAt = ProcessInfo.processInfo.systemUptime
                self.readBuffer.append(d)
                self.parseFrames()
            }
            if isComplete {
                self.close()
            } else {
                self.receiveLoop()
            }
        }
    }

    private func parseFrames() {
        while readBuffer.count >= 2 {
            let b0 = readBuffer[readBuffer.startIndex]
            let b1 = readBuffer[readBuffer.startIndex + 1]
            let opcode = b0 & 0x0F
            let masked = (b1 & 0x80) != 0
            var payloadLen = UInt64(b1 & 0x7F)
            var offset = 2

            if payloadLen == 126 {
                guard readBuffer.count >= 4 else { return }
                payloadLen = (UInt64(readBuffer[readBuffer.startIndex + 2]) << 8) | UInt64(readBuffer[readBuffer.startIndex + 3])
                offset = 4
            } else if payloadLen == 127 {
                guard readBuffer.count >= 10 else { return }
                payloadLen = 0
                for i in 0..<8 {
                    payloadLen = (payloadLen << 8) | UInt64(readBuffer[readBuffer.startIndex + 2 + i])
                }
                offset = 10
            }

            // Control messages are small. Anything this big is a broken or hostile client.
            guard payloadLen <= 32_000_000 else {
                close()
                return
            }

            let maskLen = masked ? 4 : 0
            let totalLen = offset + maskLen + Int(payloadLen)
            guard readBuffer.count >= totalLen else { return }

            var payload = Data(readBuffer[(readBuffer.startIndex + offset + maskLen)..<(readBuffer.startIndex + totalLen)])
            if masked {
                let mask = Array(readBuffer[(readBuffer.startIndex + offset)..<(readBuffer.startIndex + offset + 4)])
                for i in 0..<payload.count {
                    payload[i] ^= mask[i % 4]
                }
            }
            readBuffer.removeFirst(totalLen)

            switch opcode {
            case 0x01: // Text
                if let str = String(data: payload, encoding: .utf8) {
                    onText?(str)
                }
            case 0x08: // Close
                close()
                return
            case 0x09: // Ping
                sendFrame(opcode: 0x0A, payload: payload)
            default:
                break
            }
        }
    }
}

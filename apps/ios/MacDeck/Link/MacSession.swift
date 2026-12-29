import Network
import Observation
import SwiftUI
import UIKit

/// The live connection to the Mac: finds it, stays connected, and turns intent into messages.
@MainActor @Observable
final class MacSession {
    enum Phase: Equatable {
        case unpaired, connecting, live, lost(since: Date), rejected
    }

    struct Route: Equatable {
        let isDirect: Bool
        let relay: String
    }

    struct PointerImage: Equatable {
        let image: UIImage
        let hotSpot: CGPoint
    }

    private(set) var mac: SavedMac?
    private(set) var phase: Phase
    private(set) var state: MacState?
    private(set) var latency: Double?
    private(set) var route: Route?
    private(set) var glow: [Color] = Array(repeating: .black, count: 8)
    private(set) var pictureSize = CGSize(width: 16, height: 10)
    private(set) var pointerImage: PointerImage?
    private(set) var notice: String?
    /// Nil until the Mac has said, and on Macs with an older MacDeck.
    private(set) var assistant: AssistantStatus?
    /// What macOS is asking on the Mac's screen right now.
    private(set) var dialogs: [MacDialog] = []
    /// When the Mac said it was restarting, shutting down or logging out. Someone can still cancel that.
    @ObservationIgnored private var saidLeaving: Date?
    /// Whether that is why it can't be reached now.
    private(set) var hasLeft = false
    /// Goes up each time a click lands in a text field on the Mac.
    private(set) var textFocusCount = 0
    /// Whether this is the pretend Mac inside the app. It's never saved, so opening the app again starts over.
    private(set) var isSample = false
    var playsSound = false {
        didSet {
            audio.setEnabled(playsSound)
            send("stream.config", ["audio": playsSound])
        }
    }

    let video = VideoFeed()
    let preferences: Preferences
    let lists = SavedLists()

    /// Called on every pointer change, outside observation, so a move doesn't rebuild any views.
    @ObservationIgnored var onPointer: ((CGPoint) -> Void)?
    @ObservationIgnored private(set) var pointer = PointerPredictor()

    @ObservationIgnored private let audio = AudioFeed()
    @ObservationIgnored private var socket: MacSocket?
    @ObservationIgnored private var sample: SampleMac?
    @ObservationIgnored private(set) var address: URL?
    @ObservationIgnored private var supervisor: Task<Void, Never>?
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored private var lastClick = Date.distantPast
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var lastPath: NWPath?
    @ObservationIgnored private var sentFrameRate = 0
    @ObservationIgnored private var pressed: Set<MouseButton> = []
    @ObservationIgnored private var heldForPress: Set<Modifier> = []
    @ObservationIgnored private var icons: [String: UIImage] = [:]

    init(preferences: Preferences) {
        self.preferences = preferences
        let saved = MacStore.load()
        mac = saved
        phase = saved == nil ? .unpaired : .connecting
        video.onSizeChange = { [weak self] size in
            MainActor.assumeIsolated { self?.pictureSize = size }
        }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated { self?.pathChanged(to: path) }
        }
        pathMonitor.start(queue: .main)
    }

    // MARK: - Pairing

    func pair(address: URL, pin: String) async throws {
        let mac = try await MacFinder.pair(address: address, pin: pin, deviceName: UIDevice.current.model)
        MacStore.save(mac)
        isSample = false
        self.mac = mac
        lists.meetNewMac()
        // It may be a different Mac, and after a rejection the old phase would keep the pairing screen up.
        state = nil
        assistant = nil
        icons = [:]
        hasLeft = false
        phase = .connecting
        failures = 0
        connect(after: 0)
    }

    func visitSample() {
        let sample = SampleMac()
        self.sample = sample
        isSample = true
        mac = SavedMac(name: SampleMac.name, token: sample.server.token, addresses: [], lastWorking: nil)
        phase = .connecting
        failures = 0
        connect(after: 0)
        show("This is a sample. Pair your own Mac in Settings.", for: 6)
    }

    func forgetMac() {
        disconnect()
        if isSample {
            sample?.server.stop()
            sample = nil
            isSample = false
            pointerImage = nil
        } else {
            MacStore.save(nil)
        }
        mac = nil
        state = nil
        assistant = nil
        icons = [:]
        hasLeft = false
        phase = .unpaired
    }

    // MARK: - Staying connected

    func becomeActive() {
        guard !isActive else { return }
        isActive = true
        // The Keychain can't be read before the first unlock after a restart, and iOS may start the app before that.
        if mac == nil, let saved = MacStore.load() {
            mac = saved
            phase = .connecting
        }
        if playsSound { audio.setEnabled(true) }
        failures = 0
        connect(after: 0)
    }

    func resignActive() {
        isActive = false
        audio.setEnabled(false)
        disconnect()
        sample?.server.stop()
    }

    func retryNow() {
        failures = 0
        connect(after: 0)
    }

    private func pathChanged(to path: NWPath) {
        // The first report only describes the network the app started on.
        let isNews = lastPath != nil && lastPath != path
        lastPath = path
        if isNews, path.status == .satisfied { networkChanged() }
    }

    private func networkChanged() {
        // Moving from Wi-Fi to cellular leaves the old socket open but silent. Check it now, not after a timeout.
        guard isActive, mac != nil, !isSample else { return }
        if phase == .live, let socket {
            ping()
            let asked = ProcessInfo.processInfo.systemUptime
            Task {
                try? await Task.sleep(for: .seconds(2))
                if self.socket === socket, phase == .live, socket.lastHeardAt < asked { connectionLost() }
            }
        } else if phase != .rejected {
            retryNow()
        }
    }

    private func disconnect() {
        supervisor?.cancel()
        heartbeat?.cancel()
        socket?.close()
        socket = nil
        // The Mac lets go of everything itself when a connection ends.
        pressed = []
        heldForPress = []
    }

    private func connect(after delay: Double) {
        disconnect()
        guard isActive, mac != nil else { return }
        if phase == .live { phase = .lost(since: .now) }
        if state == nil, phase != .rejected { phase = .connecting }
        supervisor = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await openSocket()
        }
    }

    private func openSocket() async {
        guard var mac else { return }
        if let sample {
            // iOS closes the sample's port while the app is in the background, so each connection gets a new one.
            guard let address = await sample.server.start(), !Task.isCancelled else {
                if !Task.isCancelled { connectionLost() }
                return
            }
            mac.addresses = [address]
            mac.lastWorking = address
        }
        // The address that worked last time is almost always right. Ask all of them only after it fails.
        var target = mac.lastWorking
        var answered = false
        if !isSample, target == nil || failures > 0 {
            if let (winner, health) = await MacFinder.firstToAnswer(mac.candidates) {
                target = winner
                answered = true
                mac.name = health.hostname
                mac.addresses = MacFinder.addresses(from: health, known: mac.addresses, winner: winner)
            }
            guard !Task.isCancelled else { return }
        }
        guard let target, let url = socketURL(for: target) else {
            connectionLost()
            return
        }

        let found = mac
        let mayBeRejected = answered
        // Give up early on a remembered address when there are others to ask.
        let deadline = failures == 0 && found.candidates.count > 1 ? 2.5 : 8
        let socket = MacSocket(url: url, token: found.token)
        let video = video, audio = audio
        socket.onOpen = { [weak self, weak socket] in
            video.begin { [weak socket] in socket?.send(["t": "stream.keyframe"]) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let socket, self.socket === socket else { return }
                    self.opened(mac: found, address: target)
                }
            }
        }
        socket.onClose = { [weak self, weak socket] in
            Task { @MainActor in
                guard let self, let socket, self.socket === socket else { return }
                await self.closed(socket, address: target, mayBeRejected: mayBeRejected)
            }
        }
        // Runs on the socket's queue: a frame is acknowledged and shown without waiting for the UI.
        socket.onBinary = { [weak socket] data in
            guard let packet = MediaPacket(data) else { return }
            if packet.kind == .audio {
                audio.receive(packet.payload)
            } else {
                socket?.send(["t": "stream.ack", "seq": Int(packet.sequence)])
                video.receive(packet)
            }
        }
        socket.onText = { [weak self, weak socket] data in
            guard let message = IncomingMessage(data) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // A message from the last connection must not confirm this one's pointer moves.
                    guard let self, let socket, self.socket === socket else { return }
                    self.handle(message)
                }
            }
        }
        self.socket = socket
        socket.open(deadline: deadline)
    }

    private func socketURL(for address: URL) -> URL? {
        var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
        parts?.scheme = address.scheme == "https" ? "wss" : "ws"
        parts?.path = "/ws"
        parts?.queryItems = [
            URLQueryItem(name: "device", value: UIDevice.current.model),
            URLQueryItem(name: "cursor", value: "client"),
            URLQueryItem(name: "codec", value: "hevc"),
            URLQueryItem(name: "fps", value: String(frameRate)),
            URLQueryItem(name: "quality", value: "90"),
            URLQueryItem(name: "scale", value: "2")
        ]
        return parts?.url
    }

    /// More frames than the screen can show would only slow the link down.
    private var frameRate: Int {
        guard preferences.smoothMotion else { return 60 }
        let screens = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.maximumFramesPerSecond }
        return min(max(screens.max() ?? 60, 60), 120)
    }

    private func opened(mac: SavedMac, address: URL) {
        var mac = mac
        mac.lastWorking = address
        if mac != self.mac {
            self.mac = mac
            if !isSample { MacStore.save(mac) }
        }
        self.address = address
        saidLeaving = nil
        hasLeft = false
        latency = nil
        sentFrameRate = frameRate
        pointer.reset()
        route = nil
        dialogs = []
        phase = .live
        refreshLists()
        if playsSound { send("stream.config", ["audio": true]) }
        heartbeat = Task {
            while !Task.isCancelled {
                ping()
                if frameRate != sentFrameRate {
                    sentFrameRate = frameRate
                    send("stream.config", ["fps": sentFrameRate])
                }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                // The first picture is big. Until it is through, silence is more likely a slow link than a dead one.
                let limit: TimeInterval = latency == nil ? 10 : 5
                if let socket, ProcessInfo.processInfo.systemUptime - socket.lastHeardAt > limit {
                    connectionLost()
                    return
                }
            }
        }
    }

    private func closed(_ socket: MacSocket, address: URL, mayBeRejected: Bool) async {
        // Only worth asking an address that just answered. A silent one would hold up the next try.
        if mayBeRejected, phase != .live, let mac {
            let isRejected = await MacFinder.isTokenRejected(mac, at: address)
            // Something else may have started a new connection meanwhile.
            guard self.socket === socket else { return }
            if isRejected {
                disconnect()
                phase = .rejected
                return
            }
        }
        connectionLost()
    }

    private func connectionLost() {
        switch phase {
        case .lost, .rejected: break
        default: phase = .lost(since: .now)
        }
        if let saidLeaving, Date.now.timeIntervalSince(saidLeaving) < 120 { hasLeft = true }
        saidLeaving = nil
        latency = nil
        failures += 1
        connect(after: Self.retryDelay(failures: failures))
    }

    /// Stays short: this only runs while someone is looking at the screen, waiting for the Mac to wake.
    static func retryDelay(failures: Int) -> Double {
        min(2, 0.25 * pow(2, Double(max(failures, 1) - 1)))
    }

    // MARK: - Messages in

    private func handle(_ message: IncomingMessage) {
        switch message {
        case .state(let new):
            if new != state { state = new }
        case .pong(let sentAt):
            // Only now has the connection proved itself. One that opens and drops at once keeps backing off.
            failures = 0
            let sample = (Self.clock - sentAt) * 1000
            latency = latency.map { $0 * 0.7 + sample * 0.3 } ?? sample
        case .pointer(let point, let number):
            pointer.confirm(point, through: number)
            onPointer?(pointer.position)
        case .pointerImage(let image):
            pointerImage = image
        case .glow(let colors):
            withAnimation(.easeOut(duration: 0.5)) { glow = colors }
        case .route(let new):
            route = new
        case .textFocus(let isText):
            // Only answer the person's own click. A window that opens by itself shouldn't raise a keyboard.
            if isText, Date.now.timeIntervalSince(lastClick) < 1.2 { textFocusCount += 1 }
        case .clipboard(let text):
            guard !text.isEmpty else {
                show("There is no text to copy on your Mac")
                return
            }
            UIPasteboard.general.string = text
            show("Copied from your Mac")
        case .notice(let text):
            show(text)
        case .assistant(let new):
            assistant = new
        case .dialogs(let new):
            dialogs = new
        case .leaving:
            saidLeaving = .now
        }
    }

    func show(_ text: String, for seconds: Double = 2.5) {
        notice = text
        noticeTimer?.cancel()
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: - Messages out

    private func send(_ type: String, _ fields: [String: Any] = [:]) {
        guard phase == .live else { return }
        var message = fields
        message["t"] = type
        socket?.send(message)
    }

    /// Seconds since the app started counting. How long the device has been on is nobody else's business.
    private static let clockStart = ProcessInfo.processInfo.systemUptime
    private static var clock: Double { ProcessInfo.processInfo.systemUptime - clockStart }

    private func ping() {
        send("ping", ["ts": Self.clock])
    }

    /// The Mac ignores input while it is paused, so predicting a move then would only drift.
    private var canPoint: Bool { phase == .live && state?.paused != true }

    /// `delta` is in the Mac's points.
    func movePointer(by delta: CGVector) {
        guard canPoint else { return }
        let size = state?.activeDisplay?.pointSize ?? CGSize(width: 1512, height: 982)
        let number = pointer.move(by: CGVector(dx: delta.dx / max(size.width, 1), dy: delta.dy / max(size.height, 1)))
        onPointer?(pointer.position)
        send("mouse.move", ["dx": delta.dx, "dy": delta.dy, "n": number, "confine": true])
    }

    /// `point` is normalized to the display.
    func placePointer(at point: CGPoint) {
        guard canPoint else { return }
        let number = pointer.place(at: point)
        onPointer?(pointer.position)
        send("mouse.abs", ["x": point.x, "y": point.y, "n": number])
    }

    enum MouseButton: String { case left, right, middle }

    /// Sends the `count`th click of a multi-click. Earlier clicks were already sent as they happened.
    func click(_ button: MouseButton = .left, count: Int = 1) {
        if button == .left { lastClick = .now }
        withModifiers { send("mouse.click", ["button": button.rawValue, "count": count, "onlyLast": true]) }
    }

    /// Modifiers held on screen stay down until the release, for an ⌥-drag or a ⇧-drag.
    func press(_ button: MouseButton = .left, count: Int = 1) {
        guard phase == .live, !pressed.contains(button) else { return }
        if pressed.isEmpty {
            heldForPress = activeModifiers
            heldForPress.forEach { send("key.down", ["code": $0.code, "modifiers": [$0.rawValue]]) }
            if !latched.isEmpty { latched = [] }
        }
        pressed.insert(button)
        send("mouse.down", ["button": button.rawValue, "count": count])
    }

    /// Does nothing if the press was on a connection that has since dropped.
    func release(_ button: MouseButton = .left, count: Int = 1) {
        guard pressed.remove(button) != nil else { return }
        send("mouse.up", ["button": button.rawValue, "count": count])
        if pressed.isEmpty {
            heldForPress.forEach { send("key.up", ["code": $0.code]) }
            heldForPress = []
        }
    }

    func scroll(by delta: CGVector) {
        guard canPoint else { return }
        let sign = preferences.naturalScrolling ? 1.0 : -1.0
        send("mouse.scroll", ["dx": delta.dx * sign, "dy": delta.dy * sign])
    }

    func gesture(_ name: String) { send("gesture", ["name": name]) }
    func shortcut(_ name: String) { send("shortcut", ["name": name]) }

    // MARK: - Keyboard

    /// Modifiers held on screen. One tap applies to the next key, two taps stay on.
    private(set) var latched: Set<Modifier> = []
    private(set) var locked: Set<Modifier> = []

    func toggle(_ modifier: Modifier) {
        if locked.contains(modifier) {
            locked.remove(modifier)
        } else if latched.contains(modifier) {
            latched.remove(modifier)
            locked.insert(modifier)
        } else {
            latched.insert(modifier)
        }
    }

    var activeModifiers: Set<Modifier> { latched.union(locked) }

    private func takeModifiers() -> [String] {
        defer { if !latched.isEmpty { latched = [] } }
        return activeModifiers.map(\.rawValue)
    }

    /// Holds modifier keys around an action that can't carry them itself, such as a ⌘-click.
    private func withModifiers(_ action: () -> Void) {
        let held = activeModifiers
        held.forEach { send("key.down", ["code": $0.code, "modifiers": [$0.rawValue]]) }
        action()
        held.forEach { send("key.up", ["code": $0.code]) }
        if !latched.isEmpty { latched = [] }
    }

    func tapKey(_ code: String, extra: [Modifier] = []) {
        let modifiers = Set(takeModifiers()).union(extra.map(\.rawValue))
        send("key.tap", ["code": code, "modifiers": Array(modifiers)])
    }

    func hardwareKey(_ code: String, isDown: Bool, modifiers: Set<Modifier>) {
        send(isDown ? "key.down" : "key.up", ["code": code, "modifiers": modifiers.map(\.rawValue)])
    }

    func type(_ text: String) {
        if !activeModifiers.isEmpty, text.count == 1, let key = KeyMap.key(for: text) {
            tapKey(key.code, extra: key.needsShift ? [.shift] : [])
            return
        }
        for stroke in KeyMap.strokes(for: text) {
            switch stroke {
            case .key(let code):
                tapKey(code)
            case .text(let text):
                // No key types this, so there is nothing for a modifier to apply to.
                if !latched.isEmpty { latched = [] }
                send("key.text", ["text": text])
            }
        }
    }

    /// Types into whatever the Mac has in front, then presses Return.
    func reply(_ text: String) {
        guard typeAsIs(text) else { return }
        let socket = socket
        Task {
            // Terminal apps take text and Return that arrive together for something pasted, and don't send it.
            try? await Task.sleep(for: .milliseconds(200))
            if self.socket === socket { send("key.tap", ["code": "Enter", "modifiers": [String]()]) }
        }
    }

    func typePath(_ path: String) {
        guard let text = MacRemote.typedPath(path), typeAsIs(text + " ") else { return }
        show("Typed into \(state?.activeApp ?? "your Mac")")
    }

    /// Leaves out held modifiers, which would turn a short reply into a shortcut.
    private func typeAsIs(_ text: String) -> Bool {
        guard canPoint else { return false }
        latched = []
        locked = []
        send("key.text", ["text": text])
        return true
    }

    // MARK: - Ask Your Mac

    func startTask(_ text: String, on place: AssistantStatus.Place?) {
        send("assistant.start", place.map { ["text": text, "place": $0.id] } ?? ["text": text])
    }

    func guideTask(_ text: String) { send("assistant.guide", ["text": text]) }
    func pauseTask() { send("assistant.pause") }
    func resumeTask() { send("assistant.resume") }
    func stopTask() { send("assistant.stop") }
    func clearTask() { send("assistant.clear") }
    func answer(_ ask: AssistantStatus.Ask, with text: String) { send("assistant.answer", ["id": ask.id, "text": text]) }

    func decide(_ ask: AssistantStatus.Ask, allows: Bool, forWholeTask: Bool = false) {
        send("assistant.decide", ["id": ask.id, "allow": allows, "always": forWholeTask])
    }

    func answer(_ dialog: MacDialog, with button: MacDialog.Button) {
        send("dialog.answer", ["id": dialog.id, "button": button.id])
    }

    // MARK: - Files, commands and saved lists

    /// Nil while there's no connection.
    var remote: MacRemote? {
        guard phase == .live, let mac, let address else { return nil }
        return MacRemote(address: address, token: mac.token)
    }

    func refreshLists() {
        // The sample keeps no lists, and mustn't count as the Mac these were last shared with.
        guard let remote, !isSample else { return }
        Task { await lists.sync(with: remote) }
    }

    func changeLists(_ edit: (inout SavedLists.Content) -> Void) { lists.change(on: isSample ? nil : remote, edit) }

    // MARK: - The Mac itself

    func activate(_ app: MacState.App) { send("app.activate", ["bundleId": app.bundleId]) }
    func hide(_ app: MacState.App) { send("app.hide", ["bundleId": app.bundleId]) }
    func quit(_ app: MacState.App) { send("app.quit", ["bundleId": app.bundleId]) }
    func launch(_ app: MacState.InstalledApp) { send("app.launch", ["nameOrPath": app.path]) }
    func tile(_ layout: String) { send("window.tile", ["layout": layout]) }
    func media(_ action: String) { send("sys.media", ["action": action]) }
    func setVolume(_ value: Int) { send("sys.volume", ["value": value]) }
    func setBrightness(_ value: Int) { send("sys.brightness", ["value": value]) }
    func lockMac() { send("sys.power", ["action": "lock"]) }
    func setKeepAwake(_ on: Bool) { send("sys.toggle", ["name": "caffeinate", "value": on]) }
    func setDarkMode(_ on: Bool) { send("sys.toggle", ["name": "dark_mode", "value": on]) }
    func showDisplay(_ index: Int) { send("sys.display", ["index": index]) }
    func copyFromMac() { send("clipboard.get") }
    func pasteToMac(_ text: String) { send("clipboard.set", ["text": text, "paste": true]) }

    func reachability() async -> Result<Reachability, MacFinder.ReachabilityError> {
        guard let mac, let address else { return .failure(.unreachable) }
        return await MacFinder.reachability(of: mac, at: address)
    }

    func icon(for app: MacState.App) async -> UIImage? {
        await icon(key: app.id) { await MacFinder.icon(for: app, mac: $0, at: $1) }
    }

    func icon(for app: MacState.InstalledApp) async -> UIImage? {
        await icon(key: app.id) { await MacFinder.icon(for: app, mac: $0, at: $1) }
    }

    private func icon(key: String, fetch: (SavedMac, URL) async -> Data?) async -> UIImage? {
        if let known = icons[key] { return known }
        guard let mac, let address, let data = await fetch(mac, address), let image = UIImage(data: data) else { return nil }
        icons[key] = image
        return image
    }
}

/// A JSON message from the Mac, decoded on the socket's queue.
private enum IncomingMessage {
    case state(MacState)
    case pong(sentAt: Double)
    case pointer(CGPoint, number: Int)
    case pointerImage(MacSession.PointerImage)
    case glow([Color])
    case route(MacSession.Route)
    case textFocus(Bool)
    case clipboard(String)
    case notice(String)
    case assistant(AssistantStatus)
    case dialogs([MacDialog])
    case leaving

    private struct Envelope<Content: Decodable>: Decodable { let data: Content }

    init?(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let type = json["t"] as? String else { return nil }
        func number(_ key: String) -> Double { (json[key] as? NSNumber)?.doubleValue ?? 0 }
        switch type {
        case "state":
            guard let envelope = try? JSONDecoder().decode(Envelope<MacState>.self, from: data) else { return nil }
            self = .state(envelope.data)
        case "assistant":
            guard let envelope = try? JSONDecoder().decode(Envelope<AssistantStatus>.self, from: data) else { return nil }
            self = .assistant(envelope.data)
        case "dialogs":
            guard let envelope = try? JSONDecoder().decode(Envelope<[MacDialog]>.self, from: data) else { return nil }
            self = .dialogs(envelope.data)
        case "pong":
            self = .pong(sentAt: number("ts"))
        case "cursor":
            self = .pointer(CGPoint(x: number("x"), y: number("y")), number: Int(number("n")))
        case "cursor.image":
            guard let png = (json["png"] as? String).flatMap({ Data(base64Encoded: $0) }),
                  let image = UIImage(data: png), let cgImage = image.cgImage, number("w") > 0 else { return nil }
            let scaled = UIImage(cgImage: cgImage, scale: Double(cgImage.width) / number("w"), orientation: .up)
            self = .pointerImage(.init(image: scaled, hotSpot: CGPoint(x: number("hx"), y: number("hy"))))
        case "glow":
            guard let values = json["c"] as? [Int], values.count == 8 else { return nil }
            self = .glow(values.map {
                Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255)
            })
        case "route":
            self = .route(.init(isDirect: json["direct"] as? Bool ?? false, relay: json["relay"] as? String ?? ""))
        case "focus":
            self = .textFocus(json["text"] as? Bool ?? false)
        case "leaving":
            self = .leaving
        case "clipboard":
            self = .clipboard(json["text"] as? String ?? "")
        case "toast", "error":
            guard let text = json["message"] as? String else { return nil }
            self = .notice(text)
        default:
            return nil
        }
    }
}

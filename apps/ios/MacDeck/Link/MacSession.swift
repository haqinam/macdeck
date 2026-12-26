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
    /// Goes up each time a click lands in a text field on the Mac.
    private(set) var textFocusCount = 0
    var playsSound = false {
        didSet {
            audio.setEnabled(playsSound)
            send("stream.config", ["audio": playsSound])
        }
    }

    let video = VideoFeed()
    let preferences: Preferences

    /// Called on every pointer change, outside observation, so a move doesn't rebuild any views.
    @ObservationIgnored var onPointer: ((CGPoint) -> Void)?
    @ObservationIgnored private(set) var pointer = PointerPredictor()

    @ObservationIgnored private let audio = AudioFeed()
    @ObservationIgnored private var socket: MacSocket?
    @ObservationIgnored private var address: URL?
    @ObservationIgnored private var supervisor: Task<Void, Never>?
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored private var lastClick = Date.distantPast
    @ObservationIgnored private var lastHeard = Date.distantPast
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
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
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.networkChanged() }
        }
        pathMonitor.start(queue: .main)
    }

    // MARK: - Pairing

    func pair(address: URL, pin: String) async throws {
        let mac = try await MacFinder.pair(address: address, pin: pin, deviceName: UIDevice.current.model)
        MacStore.save(mac)
        self.mac = mac
        failures = 0
        connect(after: 0)
    }

    func forgetMac() {
        disconnect()
        MacStore.save(nil)
        mac = nil
        state = nil
        icons = [:]
        phase = .unpaired
    }

    // MARK: - Staying connected

    func becomeActive() {
        guard !isActive else { return }
        isActive = true
        failures = 0
        connect(after: 0)
    }

    func resignActive() {
        isActive = false
        disconnect()
    }

    func retryNow() {
        failures = 0
        connect(after: 0)
    }

    private func networkChanged() {
        // Moving from Wi-Fi to cellular leaves the old socket open but silent. Check it now, not after a timeout.
        guard isActive, mac != nil else { return }
        if phase == .live {
            ping()
            Task {
                let asked = Date()
                try? await Task.sleep(for: .seconds(1.2))
                if phase == .live, lastHeard < asked { connectionLost() }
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
    }

    private func connect(after delay: Double) {
        disconnect()
        guard isActive, mac != nil else { return }
        if state == nil { phase = .connecting }
        supervisor = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await openSocket()
        }
    }

    private func openSocket() async {
        guard var mac else { return }
        // The address that worked last time is almost always right. Ask all of them only after it fails.
        var target = mac.lastWorking
        if target == nil || failures > 0 {
            if let (winner, health) = await MacFinder.firstToAnswer(mac.candidates) {
                target = winner
                mac.name = health.hostname
                mac.addresses = MacFinder.addresses(from: health, pairedAt: mac.addresses.last ?? winner)
            }
            guard !Task.isCancelled else { return }
        }
        guard let target, let url = socketURL(for: target) else {
            connectionLost()
            return
        }

        let socket = MacSocket(url: url, token: mac.token)
        let video = video, audio = audio
        socket.onOpen = { [weak self, weak socket] in
            Task { @MainActor in
                guard let self, let socket, self.socket === socket else { return }
                self.opened(mac: mac, address: target)
            }
        }
        socket.onClose = { [weak self, weak socket] in
            Task { @MainActor in
                guard let self, let socket, self.socket === socket else { return }
                await self.closed(address: target)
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
        video.onNeedsKeyframe = { [weak socket] in socket?.send(["t": "stream.keyframe"]) }
        socket.onText = { [weak self] data in
            guard let message = IncomingMessage(data) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(message) }
            }
        }
        self.socket = socket
        socket.open()
    }

    private func socketURL(for address: URL) -> URL? {
        var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
        parts?.scheme = address.scheme == "https" ? "wss" : "ws"
        parts?.path = "/ws"
        parts?.queryItems = [
            URLQueryItem(name: "device", value: UIDevice.current.model),
            URLQueryItem(name: "cursor", value: "client"),
            URLQueryItem(name: "codec", value: "h264"),
            URLQueryItem(name: "fps", value: preferences.smoothMotion ? "120" : "60"),
            URLQueryItem(name: "quality", value: "90"),
            URLQueryItem(name: "scale", value: "2")
        ]
        return parts?.url
    }

    private func opened(mac: SavedMac, address: URL) {
        var mac = mac
        mac.lastWorking = address
        if mac != self.mac {
            self.mac = mac
            MacStore.save(mac)
        }
        self.address = address
        failures = 0
        lastHeard = .now
        pointer.reset()
        route = nil
        phase = .live
        if playsSound { send("stream.config", ["audio": true]) }
        heartbeat = Task {
            while !Task.isCancelled {
                ping()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                if Date.now.timeIntervalSince(lastHeard) > 4 {
                    connectionLost()
                    return
                }
            }
        }
    }

    private func closed(address: URL) async {
        if phase != .live, let mac, await MacFinder.isTokenRejected(mac, at: address) {
            disconnect()
            phase = .rejected
            return
        }
        connectionLost()
    }

    private func connectionLost() {
        if case .lost = phase {} else { phase = .lost(since: .now) }
        latency = nil
        failures += 1
        connect(after: min(4, 0.25 * pow(2, Double(failures - 1))))
    }

    // MARK: - Messages in

    private func handle(_ message: IncomingMessage) {
        lastHeard = .now
        switch message {
        case .state(let new):
            if new != state { state = new }
        case .pong(let sentAt):
            let sample = (ProcessInfo.processInfo.systemUptime - sentAt) * 1000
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
            UIPasteboard.general.string = text
            show("Copied from your Mac")
        case .notice(let text):
            show(text)
        }
    }

    func show(_ text: String) {
        notice = text
        noticeTimer?.cancel()
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(2.5))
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

    private func ping() {
        send("ping", ["ts": ProcessInfo.processInfo.systemUptime])
    }

    /// `delta` is in the Mac's points.
    func movePointer(by delta: CGVector) {
        let size = state?.activeDisplay?.pointSize ?? CGSize(width: 1512, height: 982)
        let number = pointer.move(by: CGVector(dx: delta.dx / size.width, dy: delta.dy / size.height))
        onPointer?(pointer.position)
        send("mouse.move", ["dx": delta.dx, "dy": delta.dy, "n": number, "confine": true])
    }

    /// `point` is normalized to the display.
    func placePointer(at point: CGPoint) {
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

    func press(_ button: MouseButton = .left) {
        send("mouse.down", ["button": button.rawValue])
    }

    func release(_ button: MouseButton = .left) {
        send("mouse.up", ["button": button.rawValue])
    }

    func scroll(by delta: CGVector) {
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
        } else if text == "\n" {
            tapKey("Enter")
        } else if text == "\t" {
            tapKey("Tab")
        } else {
            send("key.text", ["text": text])
        }
    }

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

    private struct StateEnvelope: Decodable { let data: MacState }

    init?(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let type = json["t"] as? String else { return nil }
        func number(_ key: String) -> Double { (json[key] as? NSNumber)?.doubleValue ?? 0 }
        switch type {
        case "state":
            guard let envelope = try? JSONDecoder().decode(StateEnvelope.self, from: data) else { return nil }
            self = .state(envelope.data)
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

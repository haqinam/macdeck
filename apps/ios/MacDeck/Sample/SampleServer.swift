import CryptoKit
import Foundation
import Network

/// Speaks the Mac app's protocol to this app only, over this device's own loopback. The rest of the app can't tell the
/// sample from a real Mac, so everything works on it without special cases. See docs/PROTOCOL.md.
final class SampleServer: @unchecked Sendable {
    struct Request {
        let method: String
        let path: String
        let query: [String: String]
        let body: Data
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }

    struct Response {
        var status = 200
        var type = "application/json"
        var body = Data()

        static func json(_ object: Any, status: Int = 200) -> Response {
            Response(status: status, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
        }
    }

    /// Everything here and in `SampleMac` happens on this queue.
    let queue = DispatchQueue(label: "macdeck.sample", qos: .userInitiated)
    let token = UUID().uuidString

    var onRequest: ((Request) -> Response)?
    var onOpen: ((Client) -> Void)?
    var onMessage: (([String: Any], Client) -> Void)?
    var onClose: (() -> Void)?

    private var listener: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]

    /// Returns the address to connect to. The port is a new one each time.
    func start() async -> URL? {
        stop()
        return await withCheckedContinuation { continuation in
            queue.async { [self] in
                let parameters = NWParameters.tcp
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
                guard let listener = try? NWListener(using: parameters) else {
                    continuation.resume(returning: nil)
                    return
                }
                self.listener = listener
                var isWaiting = true
                listener.stateUpdateHandler = { state in
                    guard isWaiting else { return }
                    switch state {
                    case .ready:
                        isWaiting = false
                        continuation.resume(returning: listener.port.flatMap { URL(string: "http://127.0.0.1:\($0.rawValue)") })
                    case .failed, .cancelled:
                        isWaiting = false
                        continuation.resume(returning: nil)
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] in self?.accept($0) }
                listener.start(queue: queue)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            listener?.cancel()
            listener = nil
            clients.values.forEach { $0.close() }
            clients = [:]
        }
    }

    func broadcast(_ message: [String: Any]) { clients.values.forEach { $0.send(message) } }
    func broadcast(_ binary: Data) { clients.values.forEach { $0.send(binary) } }
    var hasClients: Bool { !clients.isEmpty }

    // MARK: - HTTP

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        read(connection, buffer: Data())
    }

    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isDone, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }
            if self.handle(buffer, from: connection) { return }
            guard error == nil, !isDone, buffer.count < 110_000_000 else { return connection.cancel() }
            self.read(connection, buffer: buffer)
        }
    }

    /// Whether the buffer held a whole request.
    private func handle(_ buffer: Data, from connection: NWConnection) -> Bool {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let lines = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count >= 2, let parts = URLComponents(string: String(start[1])) else {
            connection.cancel()
            return true
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let body = buffer[end.upperBound...]
        let length = Int(headers["content-length"] ?? "") ?? 0
        guard body.count >= length else { return false }

        let isAllowed = headers["authorization"] == "Bearer \(token)"
        if parts.path == "/ws", let key = headers["sec-websocket-key"], isAllowed {
            upgrade(connection, key: key, rest: Data(body))
            return true
        }
        var query: [String: String] = [:]
        parts.queryItems?.forEach { query[$0.name] = $0.value }
        let request = Request(method: String(start[0]), path: parts.path, query: query, body: Data(body.prefix(length)))
        let response = isAllowed || parts.path == "/api/health"
            ? onRequest?(request) ?? .json(["error": "Not found"], status: 404)
            : .json(["error": "Unauthorized"], status: 401)
        var answer = Data("HTTP/1.1 \(response.status) Answer\r\nContent-Type: \(response.type)\r\nContent-Length: \(response.body.count)\r\nConnection: close\r\n\r\n".utf8)
        answer.append(response.body)
        connection.send(content: answer, contentContext: .finalMessage, completion: .contentProcessed { _ in connection.cancel() })
        return true
    }

    // MARK: - WebSocket

    private func upgrade(_ connection: NWConnection, key: String, rest: Data) {
        let accept = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
        connection.send(content: Data("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n".utf8), completion: .idempotent)
        let client = Client(connection)
        clients[ObjectIdentifier(client)] = client
        client.onMessage = { [weak self, weak client] message in
            if let client { self?.onMessage?(message, client) }
        }
        client.onClose = { [weak self, weak client] in
            guard let self, let client else { return }
            self.clients[ObjectIdentifier(client)] = nil
            self.onClose?()
        }
        onOpen?(client)
        client.listen(from: rest)
    }

    final class Client {
        fileprivate var onMessage: (([String: Any]) -> Void)?
        fileprivate var onClose: (() -> Void)?
        private let connection: NWConnection
        private var buffer = Data()

        fileprivate init(_ connection: NWConnection) { self.connection = connection }

        func send(_ message: [String: Any]) {
            if let data = try? JSONSerialization.data(withJSONObject: message) { send(data, opcode: 1) }
        }

        func send(_ binary: Data) { send(binary, opcode: 2) }

        private func send(_ payload: Data, opcode: UInt8) {
            var frame = Data([0x80 | opcode])
            func append(_ value: Int, bytes: Int) {
                for shift in (0..<bytes).reversed() { frame.append(UInt8(truncatingIfNeeded: value >> (shift * 8))) }
            }
            switch payload.count {
            case ..<126: frame.append(UInt8(payload.count))
            case ...0xFFFF:
                frame.append(126)
                append(payload.count, bytes: 2)
            default:
                frame.append(127)
                append(payload.count, bytes: 8)
            }
            frame.append(payload)
            connection.send(content: frame, completion: .idempotent)
        }

        fileprivate func close() {
            onClose = nil
            connection.cancel()
        }

        fileprivate func listen(from rest: Data) {
            buffer = rest
            parse()
            receive()
        }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isDone, error in
                guard let self else { return }
                if let data { self.buffer.append(data) }
                self.parse()
                if error != nil || isDone {
                    self.connection.cancel()
                    self.onClose?()
                    self.onClose = nil
                } else {
                    self.receive()
                }
            }
        }

        /// The app masks what it sends and never splits a message.
        private func parse() {
            while buffer.count >= 2 {
                let bytes = [UInt8](buffer.prefix(14))
                var length = Int(bytes[1] & 0x7F), offset = 2
                if length >= 126 {
                    let extra = length == 126 ? 2 : 8
                    guard bytes.count >= 2 + extra else { return }
                    length = bytes[2..<(2 + extra)].reduce(0) { $0 << 8 | Int($1) }
                    offset += extra
                }
                let isMasked = bytes[1] & 0x80 != 0
                guard length >= 0, length < 1 << 25 else { return connection.cancel() }
                guard buffer.count >= offset + (isMasked ? 4 : 0) + length else { return }
                var payload = [UInt8](buffer.dropFirst(offset + (isMasked ? 4 : 0)).prefix(length))
                if isMasked {
                    for index in payload.indices { payload[index] ^= bytes[offset + index % 4] }
                }
                buffer = Data(buffer.dropFirst(offset + (isMasked ? 4 : 0) + length))
                switch bytes[0] & 0x0F {
                case 1:
                    if let message = try? JSONSerialization.jsonObject(with: Data(payload)) as? [String: Any] { onMessage?(message) }
                case 8: connection.cancel()
                case 9: send(Data(payload), opcode: 10)
                default: break
                }
            }
        }
    }
}

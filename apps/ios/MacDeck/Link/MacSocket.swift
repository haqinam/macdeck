import Foundation
import Network
import os

/// One WebSocket to the Mac. It is used once: reconnecting makes a new one.
final class MacSocket: @unchecked Sendable {
    /// Every socket shares this queue, so an old one's last frame can't overlap a new one's first.
    static let queue = DispatchQueue(label: "macdeck.socket", qos: .userInteractive)

    /// All of these are called on `queue`, and never after `close()` has run there.
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    var onText: ((Data) -> Void)?
    var onBinary: ((Data) -> Void)?

    private let connection: NWConnection
    private var isReady = false
    private var isClosed = false
    private let heard = OSAllocatedUnfairLock(initialState: ProcessInfo.processInfo.systemUptime)

    /// When anything last arrived, in system uptime. Video counts: a slow link can be busy with one for seconds.
    var lastHeardAt: TimeInterval { heard.withLock { $0 } }

    init(url: URL, token: String) {
        let webSocket = NWProtocolWebSocket.Options()
        webSocket.autoReplyPing = true
        webSocket.maximumMessageSize = 32 << 20
        webSocket.setAdditionalHeaders([("Authorization", "Bearer \(token)")])

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        let parameters = url.scheme == "wss"
            ? NWParameters(tls: NWProtocolTLS.Options(), tcp: tcp)
            : NWParameters(tls: nil, tcp: tcp)
        parameters.serviceClass = .interactiveVideo
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
        connection = NWConnection(to: .url(url), using: parameters)
    }

    /// The TCP timeout doesn't cover the TLS and WebSocket handshakes, so `deadline` covers all of it.
    func open(deadline: TimeInterval) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.isReady = true
                self?.markHeard()
                self?.onOpen?()
                self?.receive()
            case .waiting, .failed, .cancelled:
                // Waiting means there is no route right now. The session retries with other addresses.
                self?.finish()
            default: break
            }
        }
        connection.start(queue: Self.queue)
        Self.queue.asyncAfter(deadline: .now() + deadline) { [weak self] in
            guard let self, !self.isReady else { return }
            self.finish()
        }
    }

    func close() {
        Self.queue.async {
            self.onClose = nil
            self.finish()
        }
    }

    func send(_ message: [String: Any]) {
        // Serializing an infinite or undefined number crashes instead of throwing.
        guard JSONSerialization.isValidJSONObject(message),
              let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        let context = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: data, contentContext: context, completion: .idempotent)
    }

    private func markHeard() {
        let now = ProcessInfo.processInfo.systemUptime
        heard.withLock { $0 = now }
    }

    private func finish() {
        guard !isClosed else { return }
        isClosed = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        onClose?()
        onClose = nil
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self, !self.isClosed else { return }
            let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if error != nil || metadata?.opcode == .close || (data == nil && metadata == nil) {
                self.finish()
                return
            }
            self.markHeard()
            if let data {
                if metadata?.opcode == .text { self.onText?(data) } else if metadata?.opcode == .binary { self.onBinary?(data) }
            }
            self.receive()
        }
    }
}

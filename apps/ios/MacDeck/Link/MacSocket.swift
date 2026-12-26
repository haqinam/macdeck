import Foundation
import Network

/// One WebSocket to the Mac. It is used once: reconnecting makes a new one.
final class MacSocket: @unchecked Sendable {
    let queue = DispatchQueue(label: "macdeck.socket", qos: .userInteractive)

    /// Both are called on `queue`.
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    var onText: ((Data) -> Void)?
    var onBinary: ((Data) -> Void)?

    private let connection: NWConnection
    private var isClosed = false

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

    func open() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onOpen?()
                self?.receive()
            case .waiting, .failed, .cancelled:
                // Waiting means there is no route right now. The session retries with other addresses.
                self?.finish()
            default: break
            }
        }
        connection.start(queue: queue)
    }

    func close() {
        queue.async {
            self.onClose = nil
            self.finish()
        }
    }

    func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        let context = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: data, contentContext: context, completion: .idempotent)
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
            if let data {
                if metadata?.opcode == .text { self.onText?(data) } else if metadata?.opcode == .binary { self.onBinary?(data) }
            }
            self.receive()
        }
    }
}

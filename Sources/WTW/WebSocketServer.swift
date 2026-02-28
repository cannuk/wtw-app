import Foundation
import Network

protocol WebSocketServerDelegate: AnyObject {
    func clientConnected(id: String)
    func clientDisconnected(id: String)
    func didReceiveMessage(_ message: [String: Any], from clientId: String)
}

class WebSocketServer {

    weak var delegate: WebSocketServerDelegate?

    private var listener: NWListener?
    private var connections: [String: NWConnection] = [:]
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.cannuk.wtw.websocket")

    var connectionCount: Int { connections.count }

    init(port: UInt16 = 48923) {
        self.port = port
    }

    func start() {
        let parameters = NWParameters.tcp
        let wsOptions = NWProtocolWebSocket.Options()
        parameters.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        do {
            listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        } catch {
            print("[WTW Server] Failed to create listener: \(error)")
            return
        }

        listener?.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                print("[WTW Server] Listening on localhost:\(self?.port ?? 0)")
            case .failed(let error):
                print("[WTW Server] Listener failed: \(error)")
                self?.listener?.cancel()
            default:
                break
            }
        }

        listener?.newConnectionHandler = { [weak self] connection in
            self?.handleNewConnection(connection)
        }

        listener?.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        for (_, connection) in connections {
            connection.cancel()
        }
        connections.removeAll()
        print("[WTW Server] Stopped")
    }

    /// Send a JSON message to all connected clients
    func broadcast(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else {
            print("[WTW Server] Failed to serialize message")
            return
        }
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "ws", metadata: [metadata])

        for (id, connection) in connections {
            connection.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { error in
                if let error = error {
                    print("[WTW Server] Send to \(id) failed: \(error)")
                }
            })
        }
    }

    // MARK: - Private

    private func handleNewConnection(_ connection: NWConnection) {
        let id = UUID().uuidString.prefix(8).lowercased()
        let clientId = String(id)

        connections[clientId] = connection

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                print("[WTW Server] Client \(clientId) connected")
                DispatchQueue.main.async {
                    self?.delegate?.clientConnected(id: clientId)
                }
                self?.receiveMessage(from: clientId)
            case .failed(let error):
                print("[WTW Server] Client \(clientId) failed: \(error)")
                self?.removeConnection(clientId)
            case .cancelled:
                self?.removeConnection(clientId)
            default:
                break
            }
        }

        connection.start(queue: queue)
    }

    private func receiveMessage(from clientId: String) {
        guard let connection = connections[clientId] else { return }

        connection.receiveMessage { [weak self] content, context, _, error in
            if let error = error {
                print("[WTW Server] Receive error from \(clientId): \(error)")
                self?.removeConnection(clientId)
                return
            }

            if let data = content,
               let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata,
               metadata.opcode == .text,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                print("[WTW Server] Received from \(clientId): \(json)")
                DispatchQueue.main.async {
                    self?.delegate?.didReceiveMessage(json, from: clientId)
                }
            }

            // Continue receiving
            self?.receiveMessage(from: clientId)
        }
    }

    private func removeConnection(_ clientId: String) {
        guard connections.removeValue(forKey: clientId) != nil else { return }
        print("[WTW Server] Client \(clientId) disconnected")
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.clientDisconnected(id: clientId)
        }
    }
}

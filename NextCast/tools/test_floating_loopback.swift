import Foundation
import Network

// Compiled with the actual app listener factory, not a mock.
@main
struct LoopbackSmokeTest {
    static func main() throws {
        let listener = try FloatingRemoteLoopback.makeListener()
        let queue = DispatchQueue(label: "nexaplay.loopback.test")
        let done = DispatchSemaphore(value: 0)
        var passed = false
        var client: NWConnection?
        var accepted: NWConnection?
        listener.newConnectionHandler = { connection in
            accepted = connection
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { data, _, _, error in
                guard error == nil, data == Data("ping".utf8) else { done.signal(); return }
                connection.send(content: Data("pong".utf8), completion: .contentProcessed { _ in })
            }
        }
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                guard let port = listener.port, port.rawValue > 0 else { done.signal(); return }
                let connection = NWConnection(host: "127.0.0.1", port: port, using: .tcp)
                client = connection
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        connection.send(content: Data("ping".utf8), completion: .contentProcessed { error in
                            if error != nil { done.signal(); return }
                            connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { data, _, _, error in
                                passed = error == nil && data == Data("pong".utf8)
                                done.signal()
                            }
                        })
                    case .failed(let error):
                        print("Client failed: \(error)"); done.signal()
                    default: break
                    }
                }
                connection.start(queue: queue)
            case .failed(let error):
                print("Listener failed: \(error)"); done.signal()
            default: break
            }
        }
        listener.start(queue: queue)
        let result = done.wait(timeout: .now() + 12)
        let success = queue.sync { () -> Bool in
            client?.cancel()
            accepted?.cancel()
            listener.cancel()
            return passed
        }
        guard result == .success && success else {
            fatalError("Actual loopback listener failed ping/pong")
        }
        print("Verified real loopback bind, OS-assigned port and bidirectional TCP")
    }
}

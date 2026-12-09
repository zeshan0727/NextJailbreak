import Network

/// Single source of truth for the authenticated local bridge listener.
/// The OS assigns the port; only IPv4 loopback is bound. Never supply
/// a second explicit port argument alongside requiredLocalEndpoint.
enum FloatingRemoteLoopback {
    static func makeListener() throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        return try NWListener(using: parameters)
    }
}

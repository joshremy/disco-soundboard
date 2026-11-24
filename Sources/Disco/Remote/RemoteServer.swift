import Foundation
import Network

/// A tiny HTTP server for remote control (Bitfocus Companion, Stream Deck, a browser, curl).
/// Transport only — every request is handed to `router` on the main actor.
final class RemoteServer {
    enum State: Equatable {
        case stopped
        case starting
        case listening(port: UInt16)
        case failed(String)
    }

    private let router: @MainActor (HTTPRequest) -> HTTPResponse
    private let queue = DispatchQueue(label: "disco.remote-server")
    private var listener: NWListener?
    var onStateChange: (@MainActor (State) -> Void)?

    init(router: @escaping @MainActor (HTTPRequest) -> HTTPResponse) {
        self.router = router
    }

    func start(port: UInt16) {
        stop()
        report(.starting)
        guard let nwPort = NWEndpoint.Port(rawValue: port), port > 0 else {
            report(.failed("\(port) isn't a valid port."))
            return
        }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: nwPort)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: self?.report(.listening(port: port))
                case .failed(let error): self?.report(.failed(RemoteServer.describe(error, port: port)))
                case .cancelled: self?.report(.stopped)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            report(.failed(error.localizedDescription))
        }
    }

    func stop() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
    }

    private func report(_ state: State) {
        let callback = onStateChange
        Task { @MainActor in callback?(state) }
    }

    private static func describe(_ error: NWError, port: UInt16) -> String {
        if case .posix(let code) = error, code == .EADDRINUSE {
            return "Port \(port) is already in use by another app."
        }
        return error.localizedDescription
    }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            do {
                if let request = try HTTPRequest.parse(buffer) {
                    self.respond(to: request, on: connection)
                } else if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            } catch {
                self.send(.error("Malformed request", status: 400), on: connection)
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        let router = self.router
        Task { @MainActor in
            let response = request.method == "OPTIONS" ? HTTPResponse.noContent : router(request)
            self.send(response, on: connection)
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: Addresses

    /// IPv4 addresses of this Mac on the local network, e.g. ["192.168.1.20"].
    static func localIPv4Addresses() -> [String] {
        var addresses: [String] = []
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(pointer.pointee.ifa_flags)
            guard let address = pointer.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: host)
                if !ip.hasPrefix("169.254"), !addresses.contains(ip) { addresses.append(ip) }
            }
        }
        return addresses
    }
}

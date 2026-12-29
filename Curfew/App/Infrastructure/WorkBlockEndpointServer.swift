import CurfewKit
import Foundation
import Network
import OSLog
import Security

/// Serves `POST /v1/work-blocks` on 127.0.0.1 so scripts and webhook relays can
/// start or extend a work block. It listens on a random port written to
/// `WorkBlocks/endpoint.json`, and every request needs the bearer token kept in
/// the login keychain. The request logic lives in ``WorkBlockEndpointHandler``.
@MainActor
final class WorkBlockEndpointServer {
    private let coordinator: WorkBlockCoordinator
    private let token: () -> String?
    private let portFile: URL
    private let queue = DispatchQueue(label: "studio.hypertext.curfew.work-block-endpoint")
    private var listener: NWListener?
    private let logger = Logger(subsystem: "studio.hypertext.curfew", category: "work-blocks")

    init(
        coordinator: WorkBlockCoordinator,
        token: @escaping () -> String? = { WorkBlockEndpointTokenStore().tokenCreatingIfNeeded() },
        portFile: URL = WorkBlockStore().directory.appendingPathComponent("endpoint.json")
    ) {
        self.coordinator = coordinator
        self.token = token
        self.portFile = portFile
    }

    func start() {
        guard listener == nil, let token = token() else {
            logger.error("The work block endpoint has no token, so it stays off.")
            return
        }
        let parameters = NWParameters.tcp
        // Binding to the loopback address keeps other machines from connecting at all;
        // the handler still refuses any non-loopback peer in case that ever changes.
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        parameters.acceptLocalOnly = true
        guard let listener = try? NWListener(using: parameters) else {
            logger.error("The work block endpoint could not listen.")
            return
        }
        let coordinator = coordinator
        let handler = WorkBlockEndpointHandler(
            token: token,
            apply: { request in
                await MainActor.run { coordinator.start(request, at: Date()) }
            },
            applyProviderEvent: { event in
                await MainActor.run { coordinator.applyProviderEvent(event) }
            }
        )
        listener.newConnectionHandler = { [queue] connection in
            Self.serve(connection, handler: handler, queue: queue)
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard case .ready = state, let port = listener?.port?.rawValue else { return }
            Task { @MainActor in self?.writePortFile(port) }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        try? FileManager.default.removeItem(at: portFile)
    }

    private func writePortFile(_ port: UInt16) {
        let object = [
            "url": "http://127.0.0.1:\(port)\(WorkBlockEndpointHandler.path)",
            "port": "\(port)"
        ]
        guard let data = try? JSONSerialization
            .data(withJSONObject: object, options: [.sortedKeys]) else { return }
        try? FileManager.default.createDirectory(
            at: portFile.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try? data.write(to: portFile, options: [.atomic])
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: portFile.path
        )
    }

    private nonisolated static func serve(
        _ connection: NWConnection,
        handler: WorkBlockEndpointHandler,
        queue: DispatchQueue
    ) {
        connection.start(queue: queue)
        receive(connection, buffer: Data(), handler: handler)
    }

    private nonisolated static func receive(
        _ connection: NWConnection,
        buffer: Data,
        handler: WorkBlockEndpointHandler
    ) {
        connection
            .receive(
                minimumIncompleteLength: 1,
                maximumLength: 4096
            ) { chunk, _, isComplete, error in
                var data = buffer
                if let chunk { data.append(chunk) }
                let full = WorkBlockEndpointHandler.isComplete(data) || isComplete || error != nil
                    || data.count > WorkBlockEndpointHandler.maximumRequestBytes
                guard full else {
                    receive(connection, buffer: data, handler: handler)
                    return
                }
                let host = remoteHost(of: connection)
                Task {
                    let response = await handler.respond(to: data, from: host)
                    connection.send(
                        content: response.serialized,
                        completion: .contentProcessed { _ in
                            connection.cancel()
                        }
                    )
                }
            }
    }

    private nonisolated static func remoteHost(of connection: NWConnection) -> String {
        guard case .hostPort(let host, _) = connection.endpoint else { return "" }
        switch host {
        case .ipv4(let address): return "\(address)"
        case .ipv6(let address): return "\(address)"
        case .name(let name, _): return name
        @unknown default: return ""
        }
    }
}

/// The endpoint's bearer token: 32 random bytes as hex in the login keychain.
///
/// Unlike Curfew's other secrets it lives in the file-based login keychain, not
/// the Data Protection keychain, so the owner's own scripts can read it with
/// `security find-generic-password -s <service> -w` after approving the
/// keychain prompt once.
struct WorkBlockEndpointTokenStore {
    static var service: String {
        CurfewFlavor.current == .development
            ? "studio.hypertext.curfew.studio.dev.work-block-endpoint"
            : "studio.hypertext.curfew.work-block-endpoint"
    }

    static let account = "bearer-token"

    func tokenCreatingIfNeeded() -> String? {
        if let existing = read() { return existing }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess
        else { return nil }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
            kSecAttrLabel as String: "Curfew work block endpoint",
            kSecValueData as String: Data(token.utf8),
            kSecUseDataProtectionKeychain as String: false
        ]
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? token : nil
    }

    private func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
            kSecReturnData as String: true,
            kSecUseDataProtectionKeychain as String: false
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

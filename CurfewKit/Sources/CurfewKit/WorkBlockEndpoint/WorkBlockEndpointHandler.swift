import Foundation

/// The request logic of the loopback work-block endpoint, kept apart from the
/// socket so every refusal can be tested. `POST /v1/work-blocks` starts or
/// extends a block, and `POST /v2/provider-events` takes one provider event.
/// There is deliberately no route that ends or shortens a promised block: a
/// provider event can end only a block that never promised an end.
public nonisolated struct WorkBlockEndpointHandler: Sendable {
    public struct Response: Equatable, Sendable {
        public let status: Int
        public let body: Data

        public var serialized: Data {
            let reason = switch status {
            case 200: "OK"
            case 400: "Bad Request"
            case 401: "Unauthorized"
            case 403: "Forbidden"
            case 404: "Not Found"
            case 405: "Method Not Allowed"
            case 413: "Payload Too Large"
            case 422: "Unprocessable Content"
            default: "Service Unavailable"
            }
            var head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\n"
            if status == 401 { head += "WWW-Authenticate: Bearer\r\n" }
            head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            return Data(head.utf8) + body
        }
    }

    public static let path = "/v1/work-blocks"
    public static let providerEventsPath = "/v2/provider-events"
    public static let maximumRequestBytes = 16 * 1024

    private let token: String
    private let apply: @Sendable (WorkBlockStartRequest) async -> WorkBlockInbox.Outcome
    private let applyProviderEvent: (@Sendable (WorkBlockProviderEvent) async -> Bool)?

    public init(
        token: String,
        apply: @escaping @Sendable (WorkBlockStartRequest) async -> WorkBlockInbox.Outcome,
        applyProviderEvent: (@Sendable (WorkBlockProviderEvent) async -> Bool)? = nil
    ) {
        self.token = token
        self.apply = apply
        self.applyProviderEvent = applyProviderEvent
    }

    /// Whether `data` holds a whole request yet: its headers and the body its
    /// Content-Length promises.
    public static func isComplete(_ data: Data) -> Bool {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let head = String(bytes: data[..<split.lowerBound], encoding: .utf8) ?? ""
        let length = headers(in: head)["content-length"].flatMap(Int.init) ?? 0
        return data.count - split.upperBound >= length
    }

    public func respond(to data: Data, from remoteHost: String) async -> Response {
        guard Self.isLoopback(remoteHost) else { return error(
            403,
            "Only this Mac can start work blocks."
        ) }
        guard data.count <= Self.maximumRequestBytes else { return error(
            413,
            "The request is too large."
        ) }
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return error(
            400,
            "Malformed request."
        ) }
        let head = String(bytes: data[..<split.lowerBound], encoding: .utf8) ?? ""
        let requestLine = head.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
        guard requestLine.count == 3 else { return error(400, "Malformed request.") }
        guard authorized(Self.headers(in: head)["authorization"]) else {
            return error(401, "A valid bearer token is required.")
        }
        let body = Data(data[split.upperBound...])
        let method = String(requestLine[0])
        if requestLine[1] == Self.providerEventsPath, let applyProviderEvent {
            return await respondToProviderEvent(
                method: method,
                body: body,
                apply: applyProviderEvent
            )
        }
        guard requestLine[1] == Self.path else { return error(404, "Not found.") }
        return await respondToStart(method: method, body: body)
    }

    private func respondToProviderEvent(
        method: String,
        body: Data,
        apply: @Sendable (WorkBlockProviderEvent) async -> Bool
    ) async -> Response {
        guard method == "POST" else { return error(405, "Only POST sends an event.") }
        guard let event = try? WorkBlockProviderEvent.decodeWire(body) else {
            return error(400, "The event does not match work-block-provider/1.")
        }
        guard await apply(event) else { return error(422, "Curfew kept the block as it was.") }
        return Response(status: 200, body: Self.json(["status": "applied"]))
    }

    private func respondToStart(method: String, body: Data) async -> Response {
        guard method == "POST" else { return error(405, "Only POST starts or extends a block.") }
        let request: WorkBlockStartRequest
        do {
            request = try WorkBlockStartRequest.decodeWire(body, source: .http)
        } catch {
            return self.error(400, WorkBlockStartError.malformedRequest.errorDescription ?? "")
        }
        switch await apply(request) {
        case .success(let result):
            return Response(status: 200, body: Self.json(result.wireObject))
        case .failure(let failure):
            return error(422, failure.errorDescription ?? "")
        }
    }

    static func isLoopback(_ host: String) -> Bool {
        let bare = host.split(separator: "%").first.map(String.init) ?? host
        if bare == "::1" { return true }
        let ipv4 = bare.hasPrefix("::ffff:") ? String(bare.dropFirst(7)) : bare
        let octets = ipv4.split(separator: ".")
        return octets.count == 4 && octets.first == "127"
    }

    private func authorized(_ header: String?) -> Bool {
        guard let header, header.hasPrefix("Bearer ") else { return false }
        let presented = Array(header.dropFirst(7).utf8)
        let expected = Array(token.utf8)
        guard presented.count == expected.count, !expected.isEmpty else { return false }
        // Compare every byte so the time taken says nothing about where a guess went wrong.
        return zip(presented, expected).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func headers(in head: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in head.components(separatedBy: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            result[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    private func error(_ status: Int, _ message: String) -> Response {
        Response(status: status, body: Self.json(["error": message]))
    }

    private static func json(_ object: [String: String]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ??
            Data("{}".utf8)
    }
}

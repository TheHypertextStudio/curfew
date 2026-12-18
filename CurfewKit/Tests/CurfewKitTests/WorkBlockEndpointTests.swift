@testable import CurfewKit
import Foundation
import Testing

struct WorkBlockEndpointTests {
    private let token = String(repeating: "a", count: 64)
    private let body = Data(
        #"{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"2027-01-15T08:00:00Z"}"#
            .utf8
    )

    private func handler(applied: @escaping (WorkBlockStartRequest) -> Void = { _ in
    }) -> WorkBlockEndpointHandler {
        WorkBlockEndpointHandler(token: token) { request in
            applied(request)
            return .success(WorkBlockStartResult(
                status: .started,
                profile: "Snorkel",
                until: request.until
            ))
        }
    }

    private func raw(
        method: String = "POST",
        path: String = "/v1/work-blocks",
        authorization: String? = nil,
        body: Data? = nil
    ) -> Data {
        let payload = body ?? self.body
        var head = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\n"
        if let authorization { head += "Authorization: \(authorization)\r\n" }
        head += "Content-Length: \(payload.count)\r\n\r\n"
        return Data(head.utf8) + payload
    }

    @Test func aLoopbackCallerWithTheTokenStartsABlock() throws {
        var applied: [WorkBlockStartRequest] = []
        let response = handler { applied.append($0) }
            .respond(to: raw(authorization: "Bearer \(token)"), from: "127.0.0.1")
        #expect(response.status == 200)
        #expect(applied.map(\.profile) == ["Snorkel"])
        #expect(applied.first?.source == .http)
        let object = try JSONSerialization.jsonObject(with: response.body) as? [String: String]
        #expect(object?["status"] == "started")
    }

    @Test func aCallerThatIsNotLoopbackIsRefused() {
        var applied = 0
        for address in ["192.168.1.20", "100.64.0.3", "::ffff:10.0.0.4", "fe80::1"] {
            let response = handler { _ in applied += 1 }
                .respond(to: raw(authorization: "Bearer \(token)"), from: address)
            #expect(response.status == 403)
        }
        #expect(applied == 0)
        #expect(handler().respond(to: raw(authorization: "Bearer \(token)"), from: "::1")
            .status == 200)
    }

    @Test func aMissingOrWrongTokenIsRefused() {
        var applied = 0
        for authorization in [nil, "Bearer wrong", "Bearer \(token)x", "Basic \(token)", "bearer"] {
            let response = handler { _ in applied += 1 }
                .respond(to: raw(authorization: authorization), from: "127.0.0.1")
            #expect(response.status == 401)
        }
        #expect(applied == 0)
    }

    @Test func otherRoutesAndBadBodiesAreRefused() {
        let auth = "Bearer \(token)"
        #expect(handler().respond(
            to: raw(path: "/v1/work-blocks/end", authorization: auth),
            from: "127.0.0.1"
        ).status == 404)
        #expect(handler().respond(to: raw(method: "DELETE", authorization: auth), from: "127.0.0.1")
            .status == 405)
        #expect(handler().respond(
            to: raw(authorization: auth, body: Data("{}".utf8)),
            from: "127.0.0.1"
        ).status == 400)
        #expect(handler().respond(to: Data("garbage".utf8), from: "127.0.0.1").status == 400)
    }
}

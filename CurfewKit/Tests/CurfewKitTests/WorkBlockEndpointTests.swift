@testable import CurfewKit
import Foundation
import Testing

struct WorkBlockEndpointTests {
    private let token = String(repeating: "a", count: 64)
    private let body = Data(
        #"{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"2027-01-15T08:00:00Z"}"#
            .utf8
    )

    private func handler(
        applied: @escaping @Sendable (WorkBlockStartRequest) -> Void = { _ in }
    ) -> WorkBlockEndpointHandler {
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

    @Test func aLoopbackCallerWithTheTokenStartsABlock() async throws {
        var applied: [WorkBlockStartRequest] = []
        let recorder = RequestRecorder()
        let response = await handler { request in
            Task { await recorder.append(request) }
        }.respond(to: raw(authorization: "Bearer \(token)"), from: "127.0.0.1")
        #expect(response.status == 200)
        // Allow detached async recording closure if invoked asynchronously;
        // verify with an async handler directly below.
        let asyncHandler = WorkBlockEndpointHandler(token: token) { request in
            await recorder.append(request)
            return .success(WorkBlockStartResult(
                status: .started,
                profile: "Snorkel",
                until: request.until
            ))
        }
        let asyncResponse = await asyncHandler.respond(
            to: raw(authorization: "Bearer \(token)"),
            from: "127.0.0.1"
        )
        applied = await recorder.requests
        #expect(asyncResponse.status == 200)
        #expect(applied.contains { $0.profile == "Snorkel" && $0.source == .http })
        let object = try JSONSerialization.jsonObject(with: response.body) as? [String: String]
        #expect(object?["status"] == "started")
    }

    @Test func aCallerThatIsNotLoopbackIsRefused() async {
        let counter = RequestCounter()
        for address in ["192.168.1.20", "100.64.0.3", "::ffff:10.0.0.4", "fe80::1"] {
            let response = await WorkBlockEndpointHandler(token: token) { request in
                await counter.increment()
                return .success(WorkBlockStartResult(
                    status: .started,
                    profile: "Snorkel",
                    until: request.until
                ))
            }.respond(to: raw(authorization: "Bearer \(token)"), from: address)
            #expect(response.status == 403)
        }
        #expect(await counter.value == 0)
        #expect(await handler().respond(to: raw(authorization: "Bearer \(token)"), from: "::1")
            .status == 200)
    }

    @Test func aMissingOrWrongTokenIsRefused() async {
        let counter = RequestCounter()
        for authorization in [nil, "Bearer wrong", "Bearer \(token)x", "Basic \(token)", "bearer"] {
            let response = await WorkBlockEndpointHandler(token: token) { request in
                await counter.increment()
                return .success(WorkBlockStartResult(
                    status: .started,
                    profile: "Snorkel",
                    until: request.until
                ))
            }.respond(to: raw(authorization: authorization), from: "127.0.0.1")
            #expect(response.status == 401)
        }
        #expect(await counter.value == 0)
    }

    @Test func otherRoutesAndBadBodiesAreRefused() async {
        let auth = "Bearer \(token)"
        #expect(await handler().respond(
            to: raw(path: "/v1/work-blocks/end", authorization: auth),
            from: "127.0.0.1"
        ).status == 404)
        #expect(await handler().respond(
            to: raw(method: "DELETE", authorization: auth),
            from: "127.0.0.1"
        ).status == 405)
        #expect(await handler().respond(
            to: raw(authorization: auth, body: Data("{}".utf8)),
            from: "127.0.0.1"
        ).status == 400)
        #expect(await handler().respond(to: Data("garbage".utf8), from: "127.0.0.1").status == 400)
    }
}

private actor RequestRecorder {
    private(set) var requests: [WorkBlockStartRequest] = []

    func append(_ request: WorkBlockStartRequest) {
        requests.append(request)
    }
}

private actor RequestCounter {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}

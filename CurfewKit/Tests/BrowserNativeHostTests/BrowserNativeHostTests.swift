@testable import CurfewKit
import Foundation
import Testing

struct BrowserNativeHostTests {
    @Test func liveHostCannotRecreateStateAfterUninstall() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let host = BrowserNativeHost(store: store, callerOrigin: "test", reviewTimeout: 0.15)
        let review = try request(type: "review_destination")
        let waiting = Task { await host.handle(review) }
        for _ in 0 ..< 100 {
            if try !store.pending(at: Date()).isEmpty {
                break
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(try store.pending(at: Date()).count == 1)
        try store.deactivate()
        try FileManager.default.removeItem(at: directory)
        let result = await waiting.value
        #expect(result.error == "host_unavailable")
        #expect(try await host.handle(request(type: "heartbeat")).error == "host_unavailable")
        #expect(await host.handle(review).error == "host_unavailable")
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        try store.activate()
        #expect(try await host.handle(request(type: "heartbeat")).error == nil)
    }

    @Test func openSettingsWaitsForTheAppToOpenIt() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let host = BrowserNativeHost(store: store, callerOrigin: "test", reviewTimeout: 2)
        let waiting = try Task { try await host.handle(request(type: "open_settings")) }
        var entries: [BrowserNativeEntry] = []
        for _ in 0 ..< 200 where entries.isEmpty {
            entries = try store.pending(at: Date())
            try await Task.sleep(for: .milliseconds(5))
        }
        let entry = try #require(entries.first)
        #expect(entry.request.type == .openSettings)
        try store.resolve(
            id: entry.id,
            result: .init(decision: "grant", reason: "Curfew Settings is open."),
            at: Date()
        )
        #expect(try await waiting.value.result?.decision == "grant")
    }

    @Test func revokedMarkerBlocksEveryMutationWithoutCreatingFiles() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let id = try store.enqueue(request(type: "review_destination"), at: Date())
        try store.deactivate()
        let before = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(throws: (any Error).self) { try store.recordHeartbeat(origin: "test", at: Date()) }
        #expect(throws: (any Error).self) { try store.enqueue(
            request(type: "review_destination"),
            at: Date()
        ) }
        #expect(throws: (any Error).self) { try store.resolve(
            id: id,
            result: .init(decision: "deny", reason: "timeout"),
            at: Date()
        ) }
        #expect(throws: (any Error).self) { try store.writePolicy(nil, at: Date()) }
        #expect(throws: (any Error).self) { try store.prune(at: Date()) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .sorted() == before)
        try FileManager.default.removeItem(at: directory)
        #expect(throws: (any Error).self) { try store.recordHeartbeat(origin: "test", at: Date()) }
        #expect(throws: (any Error).self) { try store.enqueue(
            request(type: "review_destination"),
            at: Date()
        ) }
        #expect(throws: (any Error).self) { try store.resolve(
            id: id,
            result: .init(decision: "deny", reason: "timeout"),
            at: Date()
        ) }
        #expect(throws: (any Error).self) { try store.writePolicy(nil, at: Date()) }
        #expect(throws: (any Error).self) { try store.prune(at: Date()) }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func policyReadsWithoutAppAndHeartbeatRecordsCaller() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let origin = try BrowserNativeInstallation
            .origin(extensionID: BrowserNativeInstallation.developmentExtensionID)
        let host = BrowserNativeHost(store: store, callerOrigin: origin)
        let now = Date()
        try store.writePolicy(nil, at: now)
        let policy = try await host.handle(request(type: "get_policy"))
        #expect(policy.requestID == "caller")
        #expect(policy.error == nil)
        #expect(policy.policy == nil)
        let heartbeat = try await host.handle(request(type: "heartbeat"))
        #expect(heartbeat.requestID == "caller")
        #expect(try store.health(at: Date()).extensionOrigin == origin)
    }

    @Test func hostWaitsForScrubbedResultAndBoundsTimeout() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let host = BrowserNativeHost(store: store, callerOrigin: "test", reviewTimeout: 0.05)
        let response = try await host.handle(request(type: "review_destination"))
        #expect(response.requestID == "caller")
        #expect(response.error == "review_timeout")
        #expect(try store.pending(at: Date()).isEmpty)
    }

    @Test func policyLongPollReturnsAsSoonAsTheSignedRevisionChanges() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        try store.writePolicy(nil, at: Date())
        let first = try #require(try store.readPolicy())
        let firstRevision = try #require(first.revision)
        let host = BrowserNativeHost(
            store: store,
            callerOrigin: "test",
            reviewTimeout: 0.15,
            policyWaitTimeout: 0.5
        )
        let watch = try BrowserNativeRequest.decode(Data(
            """
            {"schemaVersion":"browser-host/1","requestId":"watch","type":"get_policy",
            "knownPolicyRevision":"\(firstRevision)"}
            """.utf8
        ))
        let waiting = Task { await host.handle(watch) }
        try await Task.sleep(for: .milliseconds(40))

        try store.writePolicy(nil, at: Date().addingTimeInterval(1))
        let response = await waiting.value

        #expect(response.error == nil)
        #expect(response.policyRevision != firstRevision)
        let finalRevision = try store.readPolicy()?.revision
        #expect(response.policyRevision == finalRevision)
    }

    @Test func focusReportsAreKeptPerProfileAndBadKeysAreRefused() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let host = BrowserNativeHost(store: store, callerOrigin: "test")
        let focus = try focusRequest(profileKey: "0123456789abcdef0123456789abcdef", focused: true)
        #expect(await host.handle(focus).error == nil)
        #expect(try store.profileFocus().map(\.focused) == [true])
        let heartbeat = try BrowserNativeRequest.decode(JSONSerialization.data(withJSONObject: [
            "schemaVersion": "browser-host/1", "requestId": "beat", "type": "heartbeat",
            "profileKey": "0123456789abcdef0123456789abcdef"
        ]))
        #expect(await host.handle(heartbeat).error == nil)
        #expect(throws: BrowserNativeError.self) { try focusRequest(
            profileKey: "short",
            focused: true
        ) }
        #expect(throws: BrowserNativeError.self) {
            try BrowserNativeRequest.decode(JSONSerialization.data(withJSONObject: [
                "schemaVersion": "browser-host/1", "requestId": "f", "type": "focus",
                "profileKey": "0123456789abcdef0123456789abcdef"
            ]))
        }
    }

    private func focusRequest(profileKey: String, focused: Bool) throws -> BrowserNativeRequest {
        try BrowserNativeRequest.decode(JSONSerialization.data(withJSONObject: [
            "schemaVersion": "browser-host/1", "requestId": "focus", "type": "focus",
            "profileKey": profileKey, "focused": focused
        ]))
    }

    private func request(type: String) throws -> BrowserNativeRequest {
        var object: [String: Any] = [
            "schemaVersion": "browser-host/1",
            "requestId": "caller",
            "type": type
        ]
        if type == "review_destination" {
            object["sessionId"] = UUID().uuidString
            object["destination"] = ["origin": "https://example.com", "path": "/private"]
            object["justification"] = "I need this task reference."
        }
        return try BrowserNativeRequest.decode(JSONSerialization.data(withJSONObject: object))
    }
}

@testable import CurfewKit
import Foundation
import Testing

struct TodayActionInboxTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func withInbox(_ body: (TodayActionInbox) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("today-inbox-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(TodayActionInbox(directory: directory))
    }

    @Test("Submitted actions wait for the app and round-trip every kind")
    func submitAndPending() throws {
        try withInbox { inbox in
            let actions: [TodayAction] = [
                .setOneThing("Ship billing"), .markOneThing(done: true), .moreTime, .lock
            ]
            for action in actions {
                _ = try inbox.submit(action, at: now)
            }
            #expect(try inbox.pending(at: now).map(\.action) == actions)
            let attributes = try FileManager.default.attributesOfItem(atPath: inbox.fileURL.path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test("An answer reaches the requester and leaves the pending list")
    func resolve() throws {
        try withInbox { inbox in
            let request = try inbox.submit(.lock, at: now)
            try inbox.resolve(
                id: request.id, outcome: .refused, detail: "Not now.", at: now.addingTimeInterval(1)
            )
            #expect(try inbox.pending(at: now.addingTimeInterval(1)).isEmpty)
            let answered = try #require(try inbox.request(id: request.id))
            #expect(answered.outcome == .refused)
            #expect(answered.detail == "Not now.")
        }
    }

    @Test("A stale action never runs late, and a withdrawn one never runs at all")
    func staleAndWithdrawn() throws {
        try withInbox { inbox in
            _ = try inbox.submit(.lock, at: now)
            let late = now.addingTimeInterval(TodayActionInbox.maximumAge + 1)
            #expect(try inbox.pending(at: late).isEmpty)

            let request = try inbox.submit(.moreTime, at: late)
            #expect(try inbox.withdraw(id: request.id) == nil)
            #expect(try inbox.pending(at: late).isEmpty)
        }
    }

    @Test("Withdrawing an answered action returns the answer instead of dropping it")
    func withdrawAfterAnswer() throws {
        try withInbox { inbox in
            let request = try inbox.submit(.moreTime, at: now)
            try inbox.resolve(id: request.id, outcome: .applied, detail: nil, at: now)
            #expect(try inbox.withdraw(id: request.id)?.outcome == .applied)
        }
    }

    @Test("A request the app has started stays put, so the requester waits for its answer")
    func claimedRequest() throws {
        try withInbox { inbox in
            let request = try inbox.submit(.lock, at: now)
            #expect(try inbox.claim(id: request.id, at: now))
            #expect(try !inbox.claim(id: request.id, at: now))
            #expect(try inbox.pending(at: now).isEmpty)
            let kept = try #require(try inbox.withdraw(id: request.id))
            #expect(kept.claimedAt != nil)
            #expect(kept.outcome == nil)
            try inbox.resolve(id: request.id, outcome: .applied, detail: nil, at: now)
            #expect(try inbox.request(id: request.id)?.outcome == .applied)
        }
    }

    @Test("A withdrawn request can no longer be started")
    func withdrawnCannotBeClaimed() throws {
        try withInbox { inbox in
            let request = try inbox.submit(.lock, at: now)
            #expect(try inbox.withdraw(id: request.id) == nil)
            #expect(try !inbox.claim(id: request.id, at: now))
        }
    }

    @Test("A corrupt inbox fails instead of reading as empty")
    func corrupt() throws {
        try withInbox { inbox in
            try FileManager.default.createDirectory(
                at: inbox.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data("not json".utf8).write(to: inbox.fileURL)
            #expect(throws: (any Error).self) { _ = try inbox.pending(at: now) }
        }
    }
}

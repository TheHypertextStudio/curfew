@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment setup")
@MainActor
struct CommitmentSetupControllerTests {
    @Test("A category failure does not report a successful connection as failed")
    func categoryFailureAfterConnect() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let connection = FakeCommitmentDocketConnection()
        connection.failCategories = true
        let controller = CommitmentSetupController(
            store: CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json")),
            connection: connection
        )
        await controller.connect()
        #expect(controller.connected)
        #expect(controller.message?.contains("categories") == true)
    }

    @Test("Saved drafts can be loaded and checked without claiming enforcement")
    func savesAndChecks() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let connection = FakeCommitmentDocketConnection()
        let controller = CommitmentSetupController(store: store, connection: connection)
        let date = try #require(ISO8601DateFormatter().date(from: "2026-11-02T16:00:00Z"))
        let goal = try CommitmentTimeGoal(
            id: UUID(), revision: 1, title: "Focused time",
            schedule: CommitmentSchedule(
                weekdays: [.monday], startMinute: 0, endMinute: 0, timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 7_200_000, limit: .minimum,
            filter: .init(categoryID: "design"), restrictWhenUnavailable: true
        )
        controller.load()
        #expect(controller.save(goal, expectedRevision: nil))
        #expect(controller.goals == [goal])
        await controller.check(goal, now: { date })
        #expect(controller.evaluations[goal.id] == .measured(
            elapsedMilliseconds: 7_200_000, shouldRestrict: false
        ))
        #expect(connection.lastQuery?.categoryID == "design")
    }

    @Test("A failed progress check reports an error rather than completion")
    func reportsFailure() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let connection = FakeCommitmentDocketConnection()
        connection.fail = true
        let controller = CommitmentSetupController(store: store, connection: connection)
        let goal = try CommitmentTimeGoal(
            id: UUID(), revision: 1, title: "Focus",
            schedule: CommitmentSchedule(
                weekdays: [.monday], startMinute: 0, endMinute: 0, timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 7_200_000, limit: .minimum, filter: .init(),
            restrictWhenUnavailable: true
        )
        #expect(controller.save(goal, expectedRevision: nil))
        let date = try #require(ISO8601DateFormatter().date(from: "2026-11-02T16:00:00Z"))
        await controller.check(goal, now: { date })
        #expect(controller.evaluations[goal.id] == nil)
        #expect(controller.message != nil)
    }
}

@MainActor
private final class FakeCommitmentDocketConnection: CommitmentDocketConnecting {
    var fail = false
    var failCategories = false
    var lastQuery: DocketTimeGoalQuery?
    func isConnected() throws -> Bool {
        true
    }

    func connect(at _: Date) async throws {}
    func disconnect() async throws {}
    func categories(at _: Date) async throws -> DocketTimeCategories {
        if failCategories {
            throw CocoaError(.fileReadUnknown)
        }
        return try DocketTimeCategories.decode(Data(#"{"categories":[],"truncated":false}"#.utf8))
    }

    func readProgress(
        _ query: DocketTimeGoalQuery,
        at _: Date
    ) async throws -> DocketTimeGoalProgress {
        if fail {
            throw CocoaError(.fileReadUnknown)
        }
        lastQuery = query
        let data = Data(
            #"{"elapsedMs":7200000,"targetMs":7200000,"satisfied":true,"observedAt":"2026-11-02T16:00:00Z"}"#
                .utf8
        )
        let now = ISO8601DateFormatter().date(from: "2026-11-02T16:00:00Z")!
        return try DocketTimeGoalProgress.decode(data, targetMilliseconds: 7_200_000, now: now)
    }
}

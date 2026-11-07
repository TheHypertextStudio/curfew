@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment time goal")
struct CommitmentTimeGoalTests {
    private let now = ISO8601DateFormatter().date(from: "2026-11-02T16:00:00Z")!

    private func goal(_ limit: CommitmentTimeGoal.Limit) throws -> CommitmentTimeGoal {
        try CommitmentTimeGoal(
            id: UUID(uuidString: "018f4f45-4d34-7d98-a6c5-4de1bd63a21c")!,
            revision: 2,
            title: "Focused time",
            schedule: CommitmentSchedule(
                weekdays: [.monday], startMinute: 8 * 60, endMinute: 18 * 60,
                timeZoneIdentifier: "America/Los_Angeles"
            ),
            targetMilliseconds: 7_200_000,
            limit: limit,
            filter: .init(categoryID: "category-1", includeManual: true),
            restrictWhenUnavailable: true
        )
    }

    private func progress(_ elapsed: Int) throws -> DocketTimeGoalProgress {
        let data = try JSONSerialization.data(withJSONObject: [
            "elapsedMs": elapsed, "targetMs": 7_200_000,
            "satisfied": elapsed >= 7_200_000, "observedAt": "2026-11-02T16:00:00Z"
        ])
        return try DocketTimeGoalProgress.decode(data, targetMilliseconds: 7_200_000, now: now)
    }

    @Test("A rule cannot use a revision outside the shared protocol range")
    func rejectsInvalidRevision() throws {
        let template = try goal(.minimum)
        #expect(throws: CommitmentTimeGoal.ValidationError.self) {
            try CommitmentTimeGoal(
                id: template.id, revision: Int.max, title: template.title,
                schedule: template.schedule, targetMilliseconds: template.targetMilliseconds,
                limit: template.limit, filter: template.filter,
                restrictWhenUnavailable: template.restrictWhenUnavailable
            )
        }
    }

    @Test("Minimum and maximum rules have opposite restriction behavior")
    func minimumAndMaximum() throws {
        for (limit, before, after) in [
            (CommitmentTimeGoal.Limit.minimum, true, false),
            (.maximum, false, true)
        ] {
            let goal = try goal(limit)
            let occurrence = try #require(goal.schedule.occurrence(containing: now))
            let pending = try goal.evaluate(at: now, observation: .init(
                goalID: goal.id, revision: goal.revision, occurrence: occurrence,
                progress: progress(3_600_000)
            ))
            let reached = try goal.evaluate(at: now, observation: .init(
                goalID: goal.id, revision: goal.revision, occurrence: occurrence,
                progress: progress(7_200_000)
            ))
            #expect(pending.shouldRestrict == before)
            #expect(reached.shouldRestrict == after)
        }
    }

    @Test("A result from a different occurrence or revision cannot release a rule")
    func rejectsOldObservation() throws {
        let goal = try goal(.minimum)
        let occurrence = try #require(goal.schedule.occurrence(containing: now))
        let old = CommitmentSchedule.Occurrence(
            startsAt: occurrence.startsAt.addingTimeInterval(-604_800),
            endsAt: occurrence.endsAt.addingTimeInterval(-604_800)
        )
        for observation in try [
            CommitmentTimeGoal.Observation(
                goalID: goal.id,
                revision: 1,
                occurrence: occurrence,
                progress: progress(7_200_000)
            ),
            .init(goalID: goal.id, revision: 2, occurrence: old, progress: progress(7_200_000)),
            .init(
                goalID: UUID(),
                revision: 2,
                occurrence: occurrence,
                progress: progress(7_200_000)
            )
        ] {
            #expect(goal
                .evaluate(at: now, observation: observation) == .unavailable(shouldRestrict: true))
        }
        #expect(try goal.evaluate(at: now.addingTimeInterval(61), observation: .init(
            goalID: goal.id, revision: 2, occurrence: occurrence, progress: progress(7_200_000)
        )) == .unavailable(shouldRestrict: true))
    }

    @Test("The query uses the current occurrence and the selected filter")
    func query() throws {
        let goal = try goal(.minimum)
        let possibleQuery = try goal.query(at: now)
        let query = try #require(possibleQuery)
        let result = try #require(JSONSerialization
            .jsonObject(with: JSONEncoder().encode(query)) as? [String: Any])
        #expect(result["start"] as? String == "2026-11-02T16:00:00Z")
        #expect(result["end"] as? String == "2026-11-03T02:00:00Z")
        #expect(result["categoryId"] as? String == "category-1")
        #expect(result["includeManual"] as? Bool == true)
        #expect(try goal.query(at: now.addingTimeInterval(86400)) == nil)
    }

    @Test("The reader binds Docket progress to the query occurrence")
    @MainActor
    func readsProgress() async throws {
        let goal = try goal(.minimum)
        let expected = try progress(7_200_000)
        var calls = 0
        let reader = CommitmentTimeGoalReader { query in
            calls += 1
            #expect(query.categoryID == "category-1")
            #expect(query.targetMilliseconds == 7_200_000)
            return expected
        }
        let observation = try await reader.read(goal, at: now)
        #expect(goal.evaluate(at: now, observation: observation).shouldRestrict == false)
        #expect(calls == 1)
        #expect(try await reader.read(goal, at: now.addingTimeInterval(86400)) == nil)
        #expect(calls == 1)
    }
}

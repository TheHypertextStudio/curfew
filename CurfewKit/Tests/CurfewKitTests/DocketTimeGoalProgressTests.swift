import CurfewKit
import Foundation
import Testing

struct DocketTimeGoalProgressTests {
    @Test("A fresh result must match the requested target and measured time")
    func acceptsMatchingResult() throws {
        let data = try progressData(elapsed: 7_200_000, target: 7_200_000, satisfied: true)
        let observedAt = try #require(ISO8601DateFormatter().date(from: "2026-11-06T10:30:00Z"))
        let result = try DocketTimeGoalProgress.decode(
            data,
            targetMilliseconds: 7_200_000,
            now: observedAt
        )
        #expect(result.satisfied)
        #expect(result.elapsedMilliseconds == 7_200_000)
    }

    @Test("Stale or inconsistent results cannot satisfy a commitment")
    func rejectsStaleOrMismatchedResult() throws {
        let observedAt = try #require(ISO8601DateFormatter().date(from: "2026-11-06T10:30:00Z"))
        for data in try [
            progressData(elapsed: 10, target: 7_200_000, satisfied: true),
            progressData(elapsed: 7_200_000, target: 1, satisfied: true),
            progressData(elapsed: -1, target: 7_200_000, satisfied: false)
        ] {
            #expect(throws: (any Error).self) {
                try DocketTimeGoalProgress.decode(
                    data,
                    targetMilliseconds: 7_200_000,
                    now: observedAt
                )
            }
        }
        let data = try progressData(elapsed: 7_200_000, target: 7_200_000, satisfied: true)
        #expect(throws: (any Error).self) {
            try DocketTimeGoalProgress.decode(
                data,
                targetMilliseconds: 7_200_000,
                now: observedAt.addingTimeInterval(301)
            )
        }
    }

    @Test("A goal query carries the selected period and optional work filter")
    func encodesQuery() throws {
        let query = try DocketTimeGoalQuery(
            start: "2026-11-06T09:00:00Z", end: "2026-11-06T12:00:00Z",
            targetMilliseconds: 7_200_000, categoryID: "category-1", includeManual: false
        )
        let object = try #require(JSONSerialization
            .jsonObject(with: JSONEncoder().encode(query)) as? [String: Any])
        #expect(object["targetMs"] as? Int == 7_200_000)
        #expect(object["categoryId"] as? String == "category-1")
        #expect(object["includeManual"] as? Bool == false)
        #expect(object["taskId"] == nil)
    }

    @Test("A goal query rejects an invalid period and accepts fractional UTC instants")
    func validatesQueryWindow() throws {
        _ = try DocketTimeGoalQuery(
            start: "2026-11-06T09:00:00.000Z", end: "2026-11-06T12:00:00.000Z",
            targetMilliseconds: 7_200_000
        )
        #expect(throws: (any Error).self) {
            try DocketTimeGoalQuery(
                start: "2026-11-06T09:00:00+01:00",
                end: "2026-11-06T12:00:00Z",
                targetMilliseconds: 1
            )
        }
    }

    private func progressData(elapsed: Int, target: Int, satisfied: Bool) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "elapsedMs": elapsed,
            "targetMs": target,
            "satisfied": satisfied,
            "observedAt": "2026-11-06T10:30:00Z"
        ])
    }
}

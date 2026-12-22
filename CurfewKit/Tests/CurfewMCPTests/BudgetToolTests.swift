@testable import curfew_mcp
import CurfewKit
import Foundation
import Testing

struct BudgetToolTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 1
        return calendar
    }()

    @Test("An extension used before the reset day is no longer counted")
    func forgetsUseBeforeResetDay() throws {
        // The budget reset on Wednesday the 16th, between these two uses.
        let text = try budgetText(
            resetWeekday: .wednesday,
            uses: [date(day: 15), date(day: 17, hour: 9)],
            now: date(day: 17)
        )
        #expect(text.contains("Extensions: 2/3 remaining"))
    }

    @Test("An extension used since the reset day counts across a calendar week")
    func countsUseSinceResetDay() throws {
        // The budget last reset on Friday the 11th, before the calendar week began.
        let text = try budgetText(
            resetWeekday: .friday,
            uses: [date(day: 12)],
            now: date(day: 14)
        )
        #expect(text.contains("Extensions: 2/3 remaining"))
    }

    private func date(day: Int, hour: Int = 12) throws -> Date {
        try #require(Self.utc.date(from: DateComponents(
            year: 2026, month: 12, day: day, hour: hour
        )))
    }

    private func budgetText(resetWeekday: Weekday, uses: [Date], now: Date) throws -> String {
        let database = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-mcp-budget-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: database) }
        let store = try ActivityStore(databaseURL: database)
        for use in uses {
            try store.append(ActivityEvent(
                timestamp: use,
                gateKind: "time",
                kind: .extensionGranted,
                minutesValue: 15,
                note: nil
            ))
        }
        var settings = CurfewSettings.default
        settings.resetWeekday = resetWeekday
        settings.extensionWeeklyLimit = 3

        let content = try #require(MCPTool.makeBudget(
            loadSettings: { settings },
            openStore: { store },
            now: { now },
            calendar: Self.utc
        ).call([:]).first)
        return try #require(content["text"] as? String)
    }
}

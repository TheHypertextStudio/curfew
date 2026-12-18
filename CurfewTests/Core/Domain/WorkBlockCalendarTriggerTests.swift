@testable import Curfew
@testable import CurfewKit
import EventKit
import Foundation
import Testing

@MainActor
private final class FakeCalendar: WorkBlockCalendarSource {
    var authorizationStatus: EKAuthorizationStatus = .fullAccess
    var granted = true
    var events: [WorkBlockCalendarEvent] = []
    var accessRequests = 0

    func requestFullAccess() async -> Bool {
        accessRequests += 1
        authorizationStatus = granted ? .fullAccess : .denied
        return granted
    }

    func calendars() -> [WorkBlockCalendar] {
        [WorkBlockCalendar(id: "work", title: "Work")]
    }

    func events(in calendarID: String, from start: Date, to end: Date) -> [WorkBlockCalendarEvent] {
        events.filter { $0.end > start && $0.start < end }
    }
}

@MainActor
struct WorkBlockCalendarTriggerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date {
        now.addingTimeInterval(minutes * 60)
    }

    private func makeTrigger(_ calendar: FakeCalendar)
        -> (WorkBlockCalendarTrigger, WorkBlockCoordinator) {
        let coordinator = WorkBlockCoordinator(store: WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("calendar-\(UUID().uuidString)", isDirectory: true)
        ))
        coordinator.saveProfile(WorkBlockProfile(
            name: "Snorkel", allowList: .init(applicationBundleIDs: ["com.snorkel.app"])
        ))
        coordinator.saveProfile(WorkBlockProfile(
            name: "Deep work", allowList: .init(applicationBundleIDs: ["com.apple.TextEdit"]),
            isDefault: true
        ))
        coordinator.setCalendar("work")
        return (WorkBlockCalendarTrigger(coordinator: coordinator, source: calendar), coordinator)
    }

    private func event(
        _ id: String,
        _ title: String,
        from start: Double,
        to end: Double,
        allDay: Bool = false
    )
        -> WorkBlockCalendarEvent {
        WorkBlockCalendarEvent(
            id: id,
            title: title,
            start: at(start),
            end: at(end),
            isAllDay: allDay
        )
    }

    @Test func anEventStartsABlockUntilItsEnd() throws {
        let calendar = FakeCalendar()
        calendar.events = [event("e1", "Label snorkel tasks", from: 0, to: 60)]
        let (trigger, coordinator) = makeTrigger(calendar)
        trigger.sync(at: at(-1))
        #expect(coordinator.currentPolicy(at: at(-1)) == nil)
        trigger.sync(at: at(1))
        let policy = try #require(coordinator.currentPolicy(at: at(1)))
        #expect(policy.blocks.first?.source == .calendar)
        #expect(policy.plannedEnd == at(60))
        #expect(policy.allowList.applicationBundleIDs == ["com.snorkel.app"])
        #expect(coordinator.currentPolicy(at: at(61)) == nil)
    }

    @Test func anUnmatchedTitleUsesTheDefaultProfile() throws {
        let calendar = FakeCalendar()
        calendar.events = [event("e1", "Write the essay", from: 0, to: 30)]
        let (trigger, coordinator) = makeTrigger(calendar)
        trigger.sync(at: at(1))
        #expect(try #require(coordinator.currentPolicy(at: at(1))).allowList.applicationBundleIDs
            == ["com.apple.TextEdit"])
    }

    @Test func allDayEventsNeverStartABlock() {
        let calendar = FakeCalendar()
        calendar.events = [event("e1", "Snorkel", from: -600, to: 840, allDay: true)]
        let (trigger, coordinator) = makeTrigger(calendar)
        trigger.sync(at: at(1))
        #expect(coordinator.currentPolicy(at: at(1)) == nil)
    }

    @Test func shorteningAnEventMidBlockKeepsTheOriginalEnd() throws {
        let calendar = FakeCalendar()
        calendar.events = [event("e1", "Snorkel", from: 0, to: 60)]
        let (trigger, coordinator) = makeTrigger(calendar)
        trigger.sync(at: at(1))
        calendar.events = [event("e1", "Snorkel", from: 0, to: 10)]
        trigger.sync(at: at(5))
        #expect(try #require(coordinator.currentPolicy(at: at(30))).plannedEnd == at(60))
    }

    @Test func extendingAnEventMidBlockExtendsTheBlock() throws {
        let calendar = FakeCalendar()
        calendar.events = [event("e1", "Snorkel", from: 0, to: 60)]
        let (trigger, coordinator) = makeTrigger(calendar)
        trigger.sync(at: at(1))
        calendar.events = [event("e1", "Snorkel", from: 0, to: 90)]
        trigger.sync(at: at(5))
        #expect(try #require(coordinator.currentPolicy(at: at(75))).plannedEnd == at(90))
    }

    @Test func deletingAnEventMidBlockLeavesTheBlockRunning() throws {
        let calendar = FakeCalendar()
        calendar.events = [event("e1", "Snorkel", from: 0, to: 60)]
        let (trigger, coordinator) = makeTrigger(calendar)
        trigger.sync(at: at(1))
        calendar.events = []
        trigger.sync(at: at(5))
        #expect(try #require(coordinator.currentPolicy(at: at(59))).plannedEnd == at(60))
    }

    @Test func choosingACalendarAsksForAccessOnlyThen() async {
        let calendar = FakeCalendar()
        calendar.authorizationStatus = .notDetermined
        let (trigger, _) = makeTrigger(calendar)
        trigger.sync(at: at(1))
        #expect(calendar.accessRequests == 0)
        await trigger.choose(calendarID: "work")
        #expect(calendar.accessRequests == 1)
    }

    @Test func deniedAccessNeedsRepairInsteadOfFailing() async {
        let calendar = FakeCalendar()
        calendar.authorizationStatus = .notDetermined
        calendar.granted = false
        calendar.events = [event("e1", "Snorkel", from: 0, to: 60)]
        let (trigger, coordinator) = makeTrigger(calendar)
        await trigger.choose(calendarID: "work")
        trigger.sync(at: at(1))
        #expect(trigger.needsAccessRepair)
        #expect(coordinator.currentPolicy(at: at(1)) == nil)
    }
}

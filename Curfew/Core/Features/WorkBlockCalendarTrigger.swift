import CurfewKit
import EventKit
import Foundation
import Observation

struct WorkBlockCalendar: Equatable, Identifiable {
    let id: String
    let title: String
}

struct WorkBlockCalendarEvent: Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    var notes: String?
    var url: URL?
}

/// Reads one chosen calendar for work blocks. Tests replace it so no real
/// privacy prompt opens.
@MainActor
protocol WorkBlockCalendarSource: AnyObject {
    var authorizationStatus: EKAuthorizationStatus { get }
    func requestFullAccess() async -> Bool
    func calendars() -> [WorkBlockCalendar]
    func events(in calendarID: String, from start: Date, to end: Date) -> [WorkBlockCalendarEvent]
}

/// Starts a work block for every timed event on the owner's chosen calendar,
/// from its start to its end. The engine keeps the commitment: an event moved
/// earlier or deleted mid-block never shortens the block.
@MainActor
@Observable
final class WorkBlockCalendarTrigger {
    private(set) var needsAccessRepair = false
    @ObservationIgnored private let coordinator: WorkBlockCoordinator
    @ObservationIgnored private let source: WorkBlockCalendarSource
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var observer: NSObjectProtocol?

    static let refreshInterval: TimeInterval = 60

    init(coordinator: WorkBlockCoordinator, source: WorkBlockCalendarSource) {
        self.coordinator = coordinator
        self.source = source
    }

    /// Bumped when calendar access changes, so views listing ``calendars``
    /// read them again.
    private(set) var accessRevision = 0

    var calendars: [WorkBlockCalendar] {
        _ = accessRevision
        return source.authorizationStatus == .fullAccess ? source.calendars() : []
    }

    /// Asks for calendar access when it has never been asked, so a calendar
    /// can be picked. Setup's "Choose" uses this before anything is chosen.
    func requestAccess() async {
        if source.authorizationStatus == .notDetermined {
            _ = await source.requestFullAccess()
        }
        accessRevision += 1
    }

    /// Picking a calendar is the only moment Curfew asks for calendar access.
    func choose(calendarID: String?) async {
        coordinator.setCalendar(calendarID)
        guard calendarID != nil else {
            needsAccessRepair = false
            return
        }
        if source.authorizationStatus == .notDetermined {
            _ = await source.requestFullAccess()
        }
        sync(at: Date())
    }

    func sync(at date: Date) {
        guard let calendarID = coordinator.calendarID else {
            needsAccessRepair = false
            return
        }
        switch source.authorizationStatus {
        case .fullAccess:
            needsAccessRepair = false
        case .notDetermined:
            needsAccessRepair = false
            return
        default:
            needsAccessRepair = true
            return
        }
        let events = source.events(in: calendarID, from: date, to: date.addingTimeInterval(1))
            .filter { !$0.isAllDay && $0.start <= date && date < $0.end }
        coordinator.observeCalendar(events, at: date)
    }

    func start(center: NotificationCenter = .default) {
        guard refreshTask == nil else { return }
        sync(at: Date())
        observer = center
            .addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { [weak self] in self?.sync(at: Date()) }
            }
        refreshTask = Task { [weak self] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                do {
                    try await clock.sleep(
                        for: .seconds(Self.refreshInterval),
                        tolerance: .seconds(10)
                    )
                } catch {
                    break
                }
                self?.sync(at: Date())
            }
        }
    }

    func stop(center: NotificationCenter = .default) {
        refreshTask?.cancel()
        refreshTask = nil
        if let observer { center.removeObserver(observer) }
        observer = nil
    }
}

/// EventKit adapter. It reads only the chosen calendar.
final class SystemWorkBlockCalendarSource: WorkBlockCalendarSource {
    private let store = EKEventStore()

    var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    func requestFullAccess() async -> Bool {
        guard !RuntimeEnvironment.isUnitTestHost else { return false }
        return await (try? store.requestFullAccessToEvents()) ?? false
    }

    func calendars() -> [WorkBlockCalendar] {
        store.calendars(for: .event)
            .map { WorkBlockCalendar(id: $0.calendarIdentifier, title: $0.title) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func events(in calendarID: String, from start: Date, to end: Date) -> [WorkBlockCalendarEvent] {
        guard authorizationStatus == .fullAccess,
              let calendar = store.calendar(withIdentifier: calendarID) else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        return store.events(matching: predicate).compactMap { event in
            guard let start = event.startDate, let end = event.endDate else { return nil }
            return WorkBlockCalendarEvent(
                id: event.calendarItemIdentifier + "@" + String(start.timeIntervalSince1970),
                title: event.title ?? "",
                start: start,
                end: end,
                isAllDay: event.isAllDay,
                notes: event.notes,
                url: event.url
            )
        }
    }
}

extension WorkBlockCalendarTrigger: WorkBlockProvider {
    var providerID: String {
        "calendar"
    }

    var displayName: String {
        "Calendar"
    }

    func startProviding() {
        start()
    }

    func stopProviding() {
        stop()
    }
}

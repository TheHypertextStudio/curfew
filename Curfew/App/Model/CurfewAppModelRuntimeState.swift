import CurfewKit
import Foundation
import Observation

/// Per-instance mutable runtime slots owned by ``CurfewAppModel`` rather than
/// process-global file-scoped dictionaries.
@Observable
@MainActor
final class CurfewAppModelRuntimeState {
    /// The other flavor currently enforcing this curfew while locked, or
    /// `nil` when this build holds enforcement.
    var standingByOwner: EnforcementOwner?
    /// Observed schedule persistence error surfaced by `ScheduleView`.
    var schedulePersistenceError: String?
    /// Bumped whenever One Thing, reflections, extensions, overrides, or
    /// synced checkpoints/unlocks change so open `JournalView` reloads live.
    var journalRevision = 0
    /// Observed revision bumped on every local or external One Thing write.
    var oneThingRevision = 0

    @ObservationIgnored var ownershipNeedsUnlockedReleaseCheck = true
    @ObservationIgnored var auditLogOverride: AuditLog?
    @ObservationIgnored var lastLegacyHeartbeatAt: Date?
    @ObservationIgnored var lastLegacyHeartbeatObservationAt: Date?
    @ObservationIgnored var todayActivityCache: TodayActivityCache?
    @ObservationIgnored var presenceMonitor: PresenceMonitor?
    @ObservationIgnored var lastPresenceWarningAt: Date = .distantPast
    @ObservationIgnored var presenceSensorOverride: (any PersonPresenceSensing)?
    @ObservationIgnored var deviceStatusReporter: DeviceStatusReporter?
    @ObservationIgnored var deviceStatusVersions: DeviceStatusVersionCounter?
    @ObservationIgnored var lastDeviceStatusReportedAt: Date = .distantPast
    @ObservationIgnored var deviceStatusTransportOverride: (any DeviceStatusTransporting)?
    @ObservationIgnored var deviceAssertionSecretStoreOverride: (any DeviceAssertionSecretStoring)?
    @ObservationIgnored var cachedWeeklyReflectionsKey: WeeklyReflectionsCacheKey?
    @ObservationIgnored var cachedWeeklyReflections: [Reflection]?
    @ObservationIgnored var oneThingCache: (key: OneThingCacheKey, value: TodayOneThing?)?
    @ObservationIgnored var widgetWeekRhythmCache: (
        key: WidgetWeekRhythmCacheKey, value: [WidgetDayRhythm]
    )?
    @ObservationIgnored var lastRestReadbackAt: Date = .distantPast
    @ObservationIgnored var lastHelperUpgradeCheckAt: Date = .distantPast
    @ObservationIgnored var helperUpgradeCheckInFlight = false
    @ObservationIgnored var wasSecureInputDetectedDuringLockout = false
}

/// Cache key for the widget's seven-day curfew rhythm summary so unchanged
/// 1 Hz ticks do not re-query SQLite on `@MainActor`.
struct WidgetWeekRhythmCacheKey: Equatable {
    let dayToken: String
    let activityMutations: Int
    let reflectionMutations: Int
    let schedule: WeeklySchedule
    let progressBucket: Int
}

/// Cached daily activity events keyed by day start and recorder write count.
struct TodayActivityCache {
    let startOfDay: Date
    let mutationCount: Int
    let events: [ActivityEvent]
}

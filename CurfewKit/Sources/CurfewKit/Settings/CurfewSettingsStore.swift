import Foundation

/// A record of one granted "Convince Me" override.
///
/// Persisted in `UserDefaults` via `CurfewSettingsStore` and exposed on
/// `CurfewAppModel.overrideEvents` so the retrospective and MCP activity
/// tools can surface the full override history for the current device.
public struct OverrideEvent: Codable, Equatable {
    /// When the override was granted.
    public var timestamp: Date

    /// Human-readable name of the device that requested the override.
    /// Captured at grant time so multi-device retrospectives can attribute
    /// events correctly even after the device is renamed.
    public var deviceName: String

    /// The user-supplied justification text (minimum 50 characters as
    /// enforced by ``OverrideRequestPolicy/minimumJustificationCharacters``).
    public var reason: String

    /// How long the override was active, in minutes. Typically
    /// ``OverrideRequestPolicy/defaultOverrideDurationMinutes`` (30) unless
    /// the user has changed their override duration in Settings.
    public var grantedDurationMinutes: Int

    /// Memberwise initialiser. All fields are required — override
    /// events are only created post-confirmation so there's no
    /// degenerate "empty override" state.
    public init(
        timestamp: Date,
        deviceName: String,
        reason: String,
        grantedDurationMinutes: Int
    ) {
        self.timestamp = timestamp
        self.deviceName = deviceName
        self.reason = reason
        self.grantedDurationMinutes = grantedDurationMinutes
    }
}

/// A schedule mutation that has been queued but not yet applied.
///
/// The anti-bypass policy delays schedule changes: stricter changes take
/// effect the next calendar day; weaker changes require a 24-hour cooldown
/// from the moment of the request. This struct captures the full intent of a
/// pending change so the model can apply it when `effectiveAt` arrives.
public struct PendingScheduleChange: Codable, Equatable, Sendable {
    /// The schedule that will replace the current one once `effectiveAt` passes.
    public var proposedSchedule: WeeklySchedule

    /// When the user submitted this change request.
    public var requestedAt: Date

    /// The earliest moment the proposed schedule may be applied.
    /// Computed by ``SchedulePolicyEngine/earliestEffectiveDate(for:requestedAt:)``.
    public var effectiveAt: Date

    /// Whether this change is stricter, weaker, or equivalent to the
    /// currently active schedule. Determines both the cooldown duration and
    /// the UI copy surfaced in the pending-change banner.
    public var classification: ScheduleChangeClassification

    /// Memberwise initialiser. Typically built by
    /// `SchedulePolicyEngine` + `CurfewAppModel.queueScheduleUpdate`
    /// rather than by callers directly.
    public init(
        proposedSchedule: WeeklySchedule,
        requestedAt: Date,
        effectiveAt: Date,
        classification: ScheduleChangeClassification
    ) {
        self.proposedSchedule = proposedSchedule
        self.requestedAt = requestedAt
        self.effectiveAt = effectiveAt
        self.classification = classification
    }
}

/// How Curfew handles third-party apps that remain in full-screen when lockout
/// starts. Stored locally on this Mac without altering cross-device sync
/// payloads.
public enum FullScreenLockoutMode: String, Codable, Equatable, CaseIterable, Sendable {
    /// Cover every display and Space in place, and ask a stubborn occluding app
    /// to exit full-screen only if it keeps a display uncovered past the grace
    /// window.
    case coverAndRecover

    /// Cover displays in place without requesting `AXFullScreen` exits or
    /// hiding third-party apps.
    case coverOnly

    /// Request graceful full-screen exit immediately on lockout entry when a
    /// third-party app covers an awake display.
    case exitFullScreen
}

/// Reads and writes ``CurfewSettings`` and auxiliary records to
/// `UserDefaults`.
///
/// The store is the single source of truth for persisted settings within the
/// process. `CurfewAppModel` holds the live in-memory copy; the store is
/// only touched on load (startup), save (mutation), and explicit reads
/// (`loadOverrideEvents`).
///
/// `UserDefaults` was chosen over a plist file to stay in the same storage
/// location already read by `curfew-ctl` and `curfew-mcp` via
/// `SharedPaths.defaultsSuiteName`. If the storage layer ever needs to
/// change, this is the only class that needs updating.
public final class CurfewSettingsStore {
    private enum Key {
        static let settings = "curfew.settings.v1"
        static let hasShownInitialSetup = "curfew.initialSetupShown.v1"
        static let overrideEvents = "curfew.overrideEvents.v1"
        static let reflectionConfig = "curfew.reflectionConfig.v1"
        static let automaticScheduleConsent = "curfew.automaticScheduleConsent.v1"
        static let automaticScheduleConsentMigrated = "curfew.automaticScheduleConsentMigrated.v1"
    }

    private let defaults: UserDefaults
    private var scheduleJournal: LocalScheduleJournal
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// Creates a store backed by `defaults`. Pass a custom suite in tests
    /// to avoid polluting `UserDefaults.standard`.
    public init(
        defaults: UserDefaults = SharedPaths.preferences,
        scheduleRecordURL: URL? = nil
    ) {
        self.defaults = defaults
        self.scheduleJournal = LocalScheduleJournal(recordURL: scheduleRecordURL)
    }

    public static func production() -> CurfewSettingsStore {
        CurfewSettingsStore(scheduleRecordURL: SharedPaths.localScheduleRecord)
    }

    /// The suite this store reads and writes.
    ///
    /// Exposed so sibling persistence that must live in the *same* suite can
    /// find it without a second injection point — currently
    /// ``DeviceStatusVersionCounter``, whose monotonicity guarantee is only
    /// worth anything if a test's isolated suite isolates it too.
    public var storageDefaults: UserDefaults {
        defaults
    }

    /// Returns the stored settings, or ``CurfewSettings/default`` when no
    /// settings have been saved yet or decoding fails.
    public func load() -> CurfewSettings {
        (try? loadChecked()) ?? loadPreferences()
    }

    public func loadChecked() throws -> CurfewSettings {
        try scheduleJournal.overlay(on: loadPreferences())
    }

    public func prepareScheduleRecovery(queue: MCPRequestQueueStore) throws {
        try scheduleJournal.prepare(settings: loadPreferences(), queue: queue)
    }

    public func commitSchedule(
        _ settings: CurfewSettings,
        replacing previous: CurfewSettings,
        request: MCPPendingRequest?,
        at date: Date
    ) throws {
        try scheduleJournal.commit(settings, replacing: previous, request: request, at: date)
    }

    /// Changes whenever any process rewrites the durable schedule, so the app
    /// can notice `curfew-ctl` edits without decoding the record every second.
    public func scheduleRecordStamp() -> Date? {
        guard let url = scheduleJournal.recordURL else { return nil }
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate
    }

    public func recoverScheduleOutcome(
        for request: MCPPendingRequest,
        now: Date
    ) throws -> MCPPendingRequest? {
        try scheduleJournal.outcome(for: request, now: now)
    }

    public func acknowledgeScheduleOutcome(_ outcome: MCPPendingRequest) throws {
        try scheduleJournal.acknowledge(outcome)
    }

    public func scheduleRecoveryIDs() throws -> Set<UUID> {
        try scheduleJournal.protectedIDs()
    }

    private func loadPreferences() -> CurfewSettings {
        guard let data = defaults.data(forKey: Key.settings) else {
            return .default
        }
        return (try? decoder.decode(CurfewSettings.self, from: data)) ?? .default
    }

    /// Persists `settings` as JSON. Silently no-ops on encoding failure
    /// (should never happen in practice for a known-good `Codable` type).
    public func save(_ settings: CurfewSettings) {
        guard let data = try? encoder.encode(settings) else {
            return
        }
        defaults.set(data, forKey: Key.settings)
    }

    /// Local-only consent. `nil` distinguishes an older install from an
    /// explicit choice without changing the encrypted cross-device schema.
    public func loadAutomaticScheduleConsent() -> Bool? {
        guard defaults.object(forKey: Key.automaticScheduleConsent) != nil else { return nil }
        return defaults.bool(forKey: Key.automaticScheduleConsent)
    }

    /// Protects an already-onboarded development install whose older binary
    /// would treat a missing choice as permission to run its weekly schedule.
    /// The false value is readable by that older binary after a rollback.
    public func migrateMissingDevelopmentScheduleConsentIfNeeded(
        hasCompletedInitialSetup: Bool,
        flavor: CurfewFlavor
    ) {
        guard hasCompletedInitialSetup,
              flavor != .production,
              defaults.object(forKey: Key.automaticScheduleConsent) == nil else { return }
        defaults.set(false, forKey: Key.automaticScheduleConsent)
        defaults.set(true, forKey: Key.automaticScheduleConsentMigrated)
    }

    /// Keeps Settings from presenting a protective migration as the user's
    /// own choice, including after relaunch. An explicit save clears this flag.
    public func wasAutomaticScheduleConsentMigrated() -> Bool {
        defaults.bool(forKey: Key.automaticScheduleConsentMigrated) &&
            loadAutomaticScheduleConsent() == false
    }

    /// Records an explicit choice before completing setup, so a crash cannot
    /// arm a Studio Dev schedule without a persisted confirmation.
    public func saveAutomaticScheduleConsent(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.automaticScheduleConsent)
        defaults.removeObject(forKey: Key.automaticScheduleConsentMigrated)
    }

    /// Returns `true` and records the flag on first call; returns `false` on
    /// all subsequent calls. Used to decide whether to auto-open the
    /// Getting Started window at launch.
    public func consumeShouldShowInitialSetup() -> Bool {
        let hasShownInitialSetup = defaults.bool(forKey: Key.hasShownInitialSetup)
        if hasShownInitialSetup {
            return false
        }

        defaults.set(true, forKey: Key.hasShownInitialSetup)
        return true
    }

    /// Returns all persisted override events, or `[]` when none have been
    /// recorded yet or decoding fails.
    public func loadOverrideEvents() -> [OverrideEvent] {
        guard let data = defaults.data(forKey: Key.overrideEvents) else {
            return []
        }
        return (try? decoder.decode([OverrideEvent].self, from: data)) ?? []
    }

    /// Appends `event` to the persisted override log. The full array is
    /// read, mutated, and written back on every call — acceptable given the
    /// low write frequency (at most a few per week in typical usage).
    public func appendOverrideEvent(_ event: OverrideEvent) {
        var events = loadOverrideEvents()
        events.append(event)
        guard let data = try? encoder.encode(events) else {
            return
        }
        defaults.set(data, forKey: Key.overrideEvents)
    }

    /// Returns the stored reflection configuration, or
    /// ``ReflectionConfiguration/default`` when none has been saved yet or
    /// decoding fails. Read by `CurfewAppModel` (to gate prompting and render
    /// the prompts) and by the reflection settings panel (to edit them).
    public func loadReflectionConfiguration() -> ReflectionConfiguration {
        guard let data = defaults.data(forKey: Key.reflectionConfig) else {
            return .default
        }
        return (try? decoder.decode(ReflectionConfiguration.self, from: data)) ?? .default
    }

    /// Persists `configuration` as JSON. Silently no-ops on encoding failure
    /// (should never happen for a known-good `Codable` type).
    public func saveReflectionConfiguration(_ configuration: ReflectionConfiguration) {
        guard let data = try? encoder.encode(configuration) else {
            return
        }
        defaults.set(data, forKey: Key.reflectionConfig)
    }
}

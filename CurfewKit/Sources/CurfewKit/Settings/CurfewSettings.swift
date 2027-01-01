import Foundation

/// The full set of user-editable Curfew preferences.
///
/// Serialised to JSON and stored in `UserDefaults` by
/// ``CurfewSettingsStore``. CloudKit sync pushes and pulls this value as a
/// single `Data` blob — the whole struct is the unit of sync. This makes
/// conflict resolution trivial (last-write-wins on `modifiedAt`) at the
/// cost of granularity; that tradeoff is intentional.
///
/// All fields carry defaults via ``CurfewSettings/default`` so a fresh
/// install or a corrupted store always produces valid settings.
public struct CurfewSettings: Codable, Equatable, Sendable {
    /// The active weekly lock/unlock schedule. Replaced atomically — pending
    /// changes live in ``pendingScheduleChange`` until their effective date.
    public var schedule: WeeklySchedule

    /// A schedule mutation that has been queued but not yet applied.
    public var pendingScheduleChange: PendingScheduleChange?

    /// Whether the user has completed the first-run onboarding flow.
    /// Enforcement is disarmed until this is `true` so a misconfigured
    /// schedule cannot lock the user out before they have reviewed it.
    public var hasCompletedInitialSetup: Bool

    /// How many extension requests the user may make per week before the
    /// budget is exhausted. Resets on ``resetWeekday``.
    public var extensionWeeklyLimit: Int

    /// Minutes added to the lock time when the user grants themselves an
    /// extension during the warning phase.
    public var extensionDurationMinutes: Int

    /// How many "Convince Me" overrides the user may request per week.
    public var overrideWeeklyLimit: Int

    /// Minutes the device stays unlocked after an override is confirmed.
    /// Defaults to ``OverrideRequestPolicy/defaultOverrideDurationMinutes``.
    public var overrideDurationMinutes: Int

    /// Raised limits that are waiting to apply, at most one per
    /// ``WeeklyLimit``. The four limit fields above always hold the value in
    /// force; see ``WeeklyLimitPolicy``. Empty on every payload written before
    /// limit raises waited, so an upgrade never treats current limits as
    /// pending.
    public var pendingLimitChanges: [PendingLimitChange]

    /// The weekday on which extension and override budgets reset. Defaults
    /// to Monday to align with a typical work week.
    public var resetWeekday: Weekday

    /// When `true` the app will call `shutdown -h` after the auto-shutdown
    /// delay once lockout begins.
    public var autoShutdownEnabled: Bool

    /// How long (in minutes) the app waits after lockout begins before
    /// issuing the shutdown command. Range 1–60; default 10.
    public var autoShutdownDelayMinutes: Int

    /// User-customised thresholds for each warning escalation stage.
    /// Normalised on write so stages are strictly ordered; see
    /// ``WarningIntervals/normalized``.
    public var warningIntervals: WarningIntervals

    /// Whether the MCP control-plane server subprocess may accept write-tool
    /// requests. Toggled in Settings → Integrations.
    public var mcpEnabled: Bool

    /// Whether `curfew-mcp` also binds a loopback-only Streamable HTTP
    /// transport so remote MCP clients (editors over SSH, multi-process
    /// setups) can reach the tool registry. Off by default — the primary
    /// stdio transport covers every in-the-box host.
    public var mcpHTTPEnabled: Bool

    /// Port the HTTP transport listens on when `mcpHTTPEnabled` is true.
    /// Defaults to 9847 per plan.md §9.1.
    public var mcpHTTPPort: Int

    /// Which applications enforcement must never terminate, and how long a
    /// destructive action may wait for delegated work that is mid-flight.
    /// See ``ProtectedWorkPolicy``.
    public var protectedWork: ProtectedWorkPolicy

    /// Whether Curfew may use the camera to tell presence from absence, and
    /// how it nudges a user who is present but idle. Camera off by default;
    /// see ``PresenceDetectionPolicy``.
    public var presence: PresenceDetectionPolicy

    /// Whether Curfew publishes this device's enforcement status to a
    /// curfew-sync coordinator, and where. Off with no endpoint by default;
    /// see ``DeviceStatusReportingPolicy``.
    public var statusReporting: DeviceStatusReportingPolicy

    /// Optional Curfew Account enrollment and morning-release authority.
    /// Private device keys and account root keys never enter this Codable
    /// value; they remain in Keychain. When enrolled, account sync is the
    /// canonical settings writer and CloudKit is disabled.
    public var accountSync: AccountSyncConfiguration
    /// How the app responds to AI write requests, as the `rawValue` of the
    /// app-layer `AIConsentPolicy` (`queue` / `autoApprove` / `deny`). Stored as
    /// a string here so this CurfewKit-level settings struct doesn't depend on
    /// the app target's enum; the model maps it back. Defaults to `queue`.
    public var aiConsentPolicyRawValue: String

    /// Local policy governing how lockout recovers displays occluded by
    /// third-party full-screen applications.
    public var fullScreenLockoutMode: FullScreenLockoutMode

    /// Local-only preference governing whether Curfew plays a subtle fallback
    /// chime during the last five minutes when macOS notifications are
    /// disabled. Defaults to `true` so missed banners still reach the user.
    public var warningFallbackSoundEnabled: Bool

    private enum CodingKeys: String, CodingKey {
        case schedule
        case pendingScheduleChange
        case hasCompletedInitialSetup
        case extensionWeeklyLimit
        case extensionDurationMinutes
        case overrideWeeklyLimit
        case overrideDurationMinutes
        case pendingLimitChanges
        case resetWeekday
        case autoShutdownEnabled
        case autoShutdownDelayMinutes
        case warningIntervals
        case mcpEnabled
        case mcpHTTPEnabled
        case mcpHTTPPort
        case protectedWork
        case presence
        case statusReporting
        case accountSync
        case aiConsentPolicyRawValue
        case fullScreenLockoutMode
        case warningFallbackSoundEnabled
    }

    /// Memberwise initialiser. `warningIntervals` is normalised on
    /// assignment so out-of-range values written directly to the
    /// struct (e.g. in tests) are corrected. `mcpHTTPEnabled` /
    /// `mcpHTTPPort` default to safe off so a persisted value from a
    /// v0.1 client (which didn't emit them) round-trips correctly.
    public init(
        schedule: WeeklySchedule,
        pendingScheduleChange: PendingScheduleChange?,
        hasCompletedInitialSetup: Bool,
        extensionWeeklyLimit: Int,
        extensionDurationMinutes: Int,
        overrideWeeklyLimit: Int,
        overrideDurationMinutes: Int,
        pendingLimitChanges: [PendingLimitChange] = [],
        resetWeekday: Weekday,
        autoShutdownEnabled: Bool,
        autoShutdownDelayMinutes: Int,
        warningIntervals: WarningIntervals,
        mcpEnabled: Bool,
        mcpHTTPEnabled: Bool = false,
        mcpHTTPPort: Int = 9847,
        protectedWork: ProtectedWorkPolicy = .default,
        presence: PresenceDetectionPolicy = .default,
        statusReporting: DeviceStatusReportingPolicy = .default,
        accountSync: AccountSyncConfiguration = .accountFree,
        aiConsentPolicyRawValue: String = "queue",
        fullScreenLockoutMode: FullScreenLockoutMode = .coverAndRecover,
        warningFallbackSoundEnabled: Bool = true
    ) {
        self.schedule = schedule
        self.pendingScheduleChange = pendingScheduleChange
        self.hasCompletedInitialSetup = hasCompletedInitialSetup
        self.extensionWeeklyLimit = extensionWeeklyLimit
        self.extensionDurationMinutes = extensionDurationMinutes
        self.overrideWeeklyLimit = overrideWeeklyLimit
        self.overrideDurationMinutes = overrideDurationMinutes
        self.pendingLimitChanges = pendingLimitChanges
        self.resetWeekday = resetWeekday
        self.autoShutdownEnabled = autoShutdownEnabled
        self.autoShutdownDelayMinutes = autoShutdownDelayMinutes
        self.warningIntervals = warningIntervals.normalized
        self.mcpEnabled = mcpEnabled
        self.mcpHTTPEnabled = mcpHTTPEnabled
        self.mcpHTTPPort = mcpHTTPPort
        self.protectedWork = protectedWork
        self.presence = presence
        self.statusReporting = statusReporting
        self.accountSync = accountSync
        self.aiConsentPolicyRawValue = aiConsentPolicyRawValue
        self.fullScreenLockoutMode = fullScreenLockoutMode
        self.warningFallbackSoundEnabled = warningFallbackSoundEnabled
    }

    /// Custom decoder so pre-existing persisted settings (v0.1 payloads
    /// without `mcpHTTPEnabled`, `mcpHTTPPort`, and `pendingScheduleChange`
    /// in some cases) upgrade cleanly. Every new field uses
    /// `decodeIfPresent` so the upgrade path stays one-way-safe.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schedule = try container.decode(WeeklySchedule.self, forKey: .schedule)
        self.pendingScheduleChange = try container.decodeIfPresent(
            PendingScheduleChange.self,
            forKey: .pendingScheduleChange
        )
        self.hasCompletedInitialSetup = try container.value(
            for: .hasCompletedInitialSetup,
            default: false
        )
        self.extensionWeeklyLimit = try container.decode(Int.self, forKey: .extensionWeeklyLimit)
        self.extensionDurationMinutes = try container.decode(
            Int.self,
            forKey: .extensionDurationMinutes
        )
        self.overrideWeeklyLimit = try container.decode(Int.self, forKey: .overrideWeeklyLimit)
        self.overrideDurationMinutes = try container.decode(
            Int.self,
            forKey: .overrideDurationMinutes
        )
        self.pendingLimitChanges = try container.value(for: .pendingLimitChanges, default: [])
        self.resetWeekday = try container.decode(Weekday.self, forKey: .resetWeekday)
        self.autoShutdownEnabled = try container.decode(Bool.self, forKey: .autoShutdownEnabled)
        self.autoShutdownDelayMinutes = try container.decode(
            Int.self,
            forKey: .autoShutdownDelayMinutes
        )
        self.warningIntervals = try container.value(
            for: .warningIntervals,
            default: WarningIntervals.default
        ).normalized
        self.mcpEnabled = try container.value(for: .mcpEnabled, default: true)
        self.mcpHTTPEnabled = try container.value(for: .mcpHTTPEnabled, default: false)
        self.mcpHTTPPort = try container.value(for: .mcpHTTPPort, default: 9847)
        self.protectedWork = try container.value(for: .protectedWork, default: .default)
        // Absent on every payload written before presence detection shipped,
        // and `.default` has the camera off — so an upgrade cannot turn a
        // camera on, and neither can a corrupted or truncated blob.
        self.presence = try container.value(for: .presence, default: .default)
        // Absent on every payload written before status reporting shipped, and
        // `.default` is off with no endpoint — so an upgrade cannot start
        // talking to a coordinator, and neither can a truncated blob.
        self.statusReporting = try container.value(for: .statusReporting, default: .default)
        self.accountSync = try container.value(for: .accountSync, default: .accountFree)
        self.aiConsentPolicyRawValue = try container.value(
            for: .aiConsentPolicyRawValue,
            default: "queue"
        )
        self.fullScreenLockoutMode = try container.value(
            for: .fullScreenLockoutMode,
            default: .coverAndRecover
        )
        self.warningFallbackSoundEnabled = try container.value(
            for: .warningFallbackSoundEnabled,
            default: true
        )
    }

    /// Encodes to JSON. `warningIntervals` is normalised before encoding so
    /// any out-of-range values written directly to the struct (e.g. in tests)
    /// are corrected on the way out rather than persisted.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schedule, forKey: .schedule)
        try container.encodeIfPresent(pendingScheduleChange, forKey: .pendingScheduleChange)
        try container.encode(hasCompletedInitialSetup, forKey: .hasCompletedInitialSetup)
        try container.encode(extensionWeeklyLimit, forKey: .extensionWeeklyLimit)
        try container.encode(extensionDurationMinutes, forKey: .extensionDurationMinutes)
        try container.encode(overrideWeeklyLimit, forKey: .overrideWeeklyLimit)
        try container.encode(overrideDurationMinutes, forKey: .overrideDurationMinutes)
        try container.encode(pendingLimitChanges, forKey: .pendingLimitChanges)
        try container.encode(resetWeekday, forKey: .resetWeekday)
        try container.encode(autoShutdownEnabled, forKey: .autoShutdownEnabled)
        try container.encode(autoShutdownDelayMinutes, forKey: .autoShutdownDelayMinutes)
        try container.encode(warningIntervals.normalized, forKey: .warningIntervals)
        try container.encode(mcpEnabled, forKey: .mcpEnabled)
        try container.encode(mcpHTTPEnabled, forKey: .mcpHTTPEnabled)
        try container.encode(mcpHTTPPort, forKey: .mcpHTTPPort)
        try container.encode(protectedWork, forKey: .protectedWork)
        try container.encode(presence, forKey: .presence)
        try container.encode(statusReporting, forKey: .statusReporting)
        try container.encode(accountSync, forKey: .accountSync)
        try container.encode(aiConsentPolicyRawValue, forKey: .aiConsentPolicyRawValue)
        try container.encode(fullScreenLockoutMode, forKey: .fullScreenLockoutMode)
        try container.encode(
            warningFallbackSoundEnabled,
            forKey: .warningFallbackSoundEnabled
        )
    }

    /// Factory defaults for a fresh install: 22:00–06:00 weekday proposal, 3 × 15 min
    /// extensions/week, 2 × 30 min overrides/week, Monday reset, auto-
    /// shutdown off, canonical warning intervals, MCP on, loopback HTTP
    /// off, camera presence detection off, status reporting off with no
    /// coordinator endpoint. Consumed by
    /// `CurfewSettingsStore.load()` when the `UserDefaults` key is absent.
    public static let `default` = CurfewSettings(
        schedule: .tenToSix,
        pendingScheduleChange: nil,
        hasCompletedInitialSetup: false,
        extensionWeeklyLimit: 3,
        extensionDurationMinutes: 15,
        overrideWeeklyLimit: 2,
        overrideDurationMinutes: OverrideRequestPolicy.defaultOverrideDurationMinutes,
        resetWeekday: .monday,
        autoShutdownEnabled: false,
        autoShutdownDelayMinutes: 10,
        warningIntervals: .default,
        mcpEnabled: true
    )
}

private extension KeyedDecodingContainer {
    /// The value stored under `key`, or `fallback` when a payload written
    /// before the field existed omits it.
    func value<T: Decodable>(for key: Key, default fallback: T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback
    }
}

import CurfewKit
import Foundation
import OSLog

private let widgetSharedStateLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "widget-shared-state"
)

/// Live enforcement snapshot the widget builds its timeline from. Mirrors the
/// subset of ``CurfewEvaluation`` the widget renders, plus the exact moment
/// the countdown ends, so an extension, override or Call it a day holds in
/// the widget for as long as it holds in the app.
public struct WidgetEnforcementSnapshot: Codable, Equatable {
    public var phase: String
    public var minutesRemaining: Int
    public var canRequestExtension: Bool
    public var lockDate: Date?
    public var unlockDate: Date?
    public var updatedAt: Date
    /// When the countdown reaches zero: the curfew, or the end of an override
    /// that locks the Mac again tonight. Absent from files written before
    /// 0.0.27.
    public var deadline: Date?
    /// End of an override or release that keeps the Mac unlocked past curfew
    /// without re-locking tonight.
    public var overrideUntil: Date?
    /// True when an hours-based countdown is paused while the user is idle.
    public var isCountdownPaused: Bool
    /// The sky palette chosen in Settings so the desktop widget matches the app.
    public var palette: RestAppearancePreferences.Palette
    /// The voice pack chosen in Settings so widget copy matches the app.
    public var voice: RestAppearancePreferences.Voice
    /// Optional custom locked headline written by the user in Settings.
    public var customLockedHeadline: String?
    /// Seven-day curfew rhythm displayed by the Large desktop widget.
    public var weekRhythm: [WidgetDayRhythm]
    /// Whether Curfew Plus is currently unlocked for Plus palettes and faces.
    public var isPlusUnlocked: Bool

    public init(
        phase: String,
        minutesRemaining: Int,
        canRequestExtension: Bool,
        lockDate: Date?,
        unlockDate: Date?,
        updatedAt: Date,
        deadline: Date? = nil,
        overrideUntil: Date? = nil,
        isCountdownPaused: Bool = false,
        palette: RestAppearancePreferences.Palette = .sundown,
        voice: RestAppearancePreferences.Voice = .standard,
        customLockedHeadline: String? = nil,
        weekRhythm: [WidgetDayRhythm] = [],
        isPlusUnlocked: Bool = false
    ) {
        self.phase = phase
        self.minutesRemaining = minutesRemaining
        self.canRequestExtension = canRequestExtension
        self.lockDate = lockDate
        self.unlockDate = unlockDate
        self.updatedAt = updatedAt
        self.deadline = deadline
        self.overrideUntil = overrideUntil
        self.isCountdownPaused = isCountdownPaused
        self.palette = palette
        self.voice = voice
        self.customLockedHeadline = customLockedHeadline
        self.weekRhythm = weekRhythm
        self.isPlusUnlocked = isPlusUnlocked
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.phase = try container.decode(String.self, forKey: .phase)
        self.minutesRemaining = try container.decode(Int.self, forKey: .minutesRemaining)
        self.canRequestExtension = try container.decode(Bool.self, forKey: .canRequestExtension)
        self.lockDate = try container.decodeIfPresent(Date.self, forKey: .lockDate)
        self.unlockDate = try container.decodeIfPresent(Date.self, forKey: .unlockDate)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        self.deadline = try container.decodeIfPresent(Date.self, forKey: .deadline)
        self.overrideUntil = try container.decodeIfPresent(Date.self, forKey: .overrideUntil)
        self.isCountdownPaused = try container.decodeIfPresent(
            Bool.self, forKey: .isCountdownPaused
        ) ?? false
        self.palette = try container.decodeIfPresent(
            RestAppearancePreferences.Palette.self, forKey: .palette
        ) ?? .sundown
        self.voice = try container.decodeIfPresent(
            RestAppearancePreferences.Voice.self, forKey: .voice
        ) ?? .standard
        self.customLockedHeadline = try container.decodeIfPresent(
            String.self, forKey: .customLockedHeadline
        )
        self.weekRhythm = try container.decodeIfPresent(
            [WidgetDayRhythm].self, forKey: .weekRhythm
        ) ?? []
        self.isPlusUnlocked = try container.decodeIfPresent(
            Bool.self, forKey: .isPlusUnlocked
        ) ?? false
    }
}

/// Bridges app-owned state into widget-readable storage.
///
/// The main app owns its private `UserDefaults` domain and its activity log
/// (in Application Support). This store mirrors the subset the widget needs —
/// a settings snapshot and a live enforcement snapshot — into the App Group
/// container so the sandboxed widget can read them. These writes only happen
/// when ``FeatureFlags/widgetKitEnabled`` is on, so a default install never
/// touches the shared container (and so never raises the macOS "access data
/// from other apps" prompt).
struct WidgetSharedStateStore {
    let fileManager: FileManager
    let settingsURL: URL
    let enforcementURL: URL

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    init(
        fileManager: FileManager = .default,
        settingsURL: URL = SharedPaths.widgetSettingsSnapshot,
        enforcementURL: URL = SharedPaths.widgetSharedSupport
            .appendingPathComponent("widget-enforcement.json")
    ) {
        self.fileManager = fileManager
        self.settingsURL = settingsURL
        self.enforcementURL = enforcementURL
    }

    /// Persists a JSON snapshot the widget can decode independently of the
    /// app's private `UserDefaults` suite.
    func sync(settings: CurfewSettings) throws {
        try fileManager.createDirectory(
            at: settingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(settings)
        try data.write(to: settingsURL, options: .atomic)
        widgetSharedStateLogger.info("widget settings snapshot synced")
    }

    /// Reads the mirrored settings snapshot, or defaults when no snapshot has
    /// been written yet (first launch / pre-migration installs).
    func loadSettings() -> CurfewSettings {
        guard let data = try? Data(contentsOf: settingsURL) else {
            return .default
        }
        return (try? decoder.decode(CurfewSettings.self, from: data)) ?? .default
    }

    /// Persists the live enforcement snapshot the widget renders. The
    /// ``WidgetMirror`` writes it whenever what the widget draws changes.
    func sync(enforcement snapshot: WidgetEnforcementSnapshot) throws {
        try fileManager.createDirectory(
            at: enforcementURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(snapshot)
        try data.write(to: enforcementURL, options: .atomic)
        widgetSharedStateLogger.info("widget enforcement snapshot synced")
    }

    /// Reads the mirrored enforcement snapshot, or `nil` when none has
    /// been written yet — widget treats `nil` as "use settings-derived
    /// default" so a fresh install still renders sensibly.
    func loadEnforcement() -> WidgetEnforcementSnapshot? {
        guard let data = try? Data(contentsOf: enforcementURL) else {
            return nil
        }
        return try? decoder.decode(WidgetEnforcementSnapshot.self, from: data)
    }
}

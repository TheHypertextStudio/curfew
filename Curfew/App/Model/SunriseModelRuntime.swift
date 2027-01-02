import CurfewKit
import Foundation
import Observation

/// Observable Sunrise state with explicitly injected effects; no live power
/// factory. Holds the wake status and plan, the person's local Sunrise
/// preferences, the open gate's pages and the Shortcut that runs afterwards.
@Observable
@MainActor
final class SunriseModelRuntime {
    @ObservationIgnored var coordinator: SunriseWakeCoordinator?
    @ObservationIgnored var onExternalPower: () -> Bool = { false }
    @ObservationIgnored var calendar: Calendar = .current
    @ObservationIgnored var helperRevision: UInt64?
    var status: SunriseWakeCoordinator.Status = .disabled
    /// The wake the last reconcile resolved, for the settings status line.
    var plan: SunriseWakePlan?
    @ObservationIgnored var wakeBlock = ContinuousFault<Bool>()
    /// The wake has been impossible for a minute, long enough to mention.
    var isWakeBlocked = false
    /// Whether this Mac has a lid and a battery. Read once; tests set it.
    var hardware = SunriseHardware.resolve(IOKitSunriseHardwareProvider())
    /// The step open for editing in Sunrise settings.
    var editingStep: SunriseStepKind?

    /// State of the optional external daily-plan gate.
    var planGateStatus: SunrisePlanGateStatus = .idle
    var planGateSnapshot: SunrisePlanGateSnapshot?
    var planGateFallbackAcknowledged = false
    @ObservationIgnored var planGatePluginsDirectory: URL = WorkBlockPluginHost.defaultDirectory
    @ObservationIgnored var planGateProvider: any SunrisePlanGateProviding =
        SunrisePlanGatePluginProvider()
    @ObservationIgnored var planGatePollTask: Task<Void, Never>?

    var preferences = SunrisePreferences()

    /// The open gate, fixed when it opened so edits elsewhere cannot move it.
    var pages: [SunriseGatePage] = []
    var pageIndex = 0
    @ObservationIgnored var skippedPromptIDs: Set<UUID> = []

    @ObservationIgnored var shortcutRunner: SunriseShortcutRunner = .live
    @ObservationIgnored var shortcutTask: Task<Void, Never>?
    /// Said once, quietly, on Today when the picked Shortcut did not run.
    var shortcutNotice: String?

    @ObservationIgnored var todayCache: SunriseTodayCache?
}

/// Today's reflections, read once per day and write.
struct SunriseTodayCache {
    let day: Date
    let mutations: Int
    let reflections: [Reflection]
}

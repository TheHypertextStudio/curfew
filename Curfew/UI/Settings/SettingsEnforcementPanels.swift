import CurfewKit
import SwiftUI

/// Surfaces the live ``EnforcementHealth`` verdict so a silently degraded
/// lockout (revoked Accessibility, a downed keyboard-shield tap) is visible
/// here, not just in the menu bar. When active it states so plainly in a
/// section panel; when degraded it reuses the shared
/// ``EnforcementHealthBanner`` (which brings its own panel chrome) so the
/// remediation copy and fix-it button match the main window exactly. The
/// fix-it action prompts for Accessibility and opens System Settings — both
/// guarded against the test host inside the model.
struct SettingsEnforcementHealthPanel: View {
    @Environment(CurfewAppModel.self) private var model
    var prominent = false

    /// How the Protection page shows this row; helper-caused outages are
    /// stated once, in the Curfew helper row.
    static func shortcuts(_ health: EnforcementHealth) -> ProtectionPage.Shortcuts {
        if health.isFullyActive {
            return .active
        }
        if health.offersAccessibilityRemediation {
            return .needsFix
        }
        return health == .degradedSecureInput ? .paused : .hidden
    }

    var body: some View {
        let health = model.presentedEnforcementHealth
        switch Self.shortcuts(health) {
        case .active:
            SettingsGroup("Shortcut blocking") {
                SettingsActionRow(
                    title: "On",
                    detail: EnforcementHealth.activeSettingsDetail,
                    actionTitle: nil
                )
            }
        case .needsFix:
            SettingsGroup("Shortcut blocking") {
                SettingsActionRow(
                    title: "Needs attention",
                    detail: health.bannerDetail,
                    tone: .warning,
                    actionTitle: "Restore shortcut blocking",
                    prominent: prominent
                ) {
                    model.requestAccessibilityAccess()
                }
            }
        case .paused:
            SettingsGroup("Shortcut blocking") {
                SettingsActionRow(
                    title: "Paused",
                    detail: health.bannerDetail,
                    tone: .warning,
                    actionTitle: nil
                )
            }
        case .hidden:
            EmptyView()
        }
    }
}

/// Weekly counts and lengths of more time and overrides. The ranges bound
/// each stepper to values that don't break downstream invariants (overrides
/// have a 15-minute floor). Each row shows the value in force; a raise
/// waits like a looser schedule and is described under the row's label,
/// with a button beside the stepper to keep the current value.
struct SettingsExtensionsPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        return SettingsGroup("More time and overrides", footer: LimitSurfaceCopy.groupFooter) {
            limitRow(
                .extensionCount, title: "More time per week",
                detail: "Each one pushes curfew back.", range: 0 ... 10
            )
            limitRow(.extensionMinutes, title: "Length of more time", range: 5 ... 60, step: 5)
            limitRow(
                .overrideCount, title: "Overrides per week",
                detail: "Each one gets you back in after the lock.", range: 0 ... 10
            )
            limitRow(.overrideMinutes, title: "Length of an override", range: 15 ... 60, step: 5)
            SettingsPickerRow(
                title: "Week starts on",
                detail: "More time and overrides refill on this day.",
                selection: $model.settings.resetWeekday,
                segmented: true
            ) {
                ForEach(Weekday.allCases) { weekday in
                    Text(weekday.shortName).tag(weekday)
                }
            }
        }
    }

    private func limitRow(
        _ limit: WeeklyLimit, title: String, detail: String? = nil,
        range: ClosedRange<Int>, step: Int = 1
    ) -> some View {
        let waiting = model.pendingLimitDescription(for: limit)
        let usesMinutes = limit == .extensionMinutes || limit == .overrideMinutes
        let standing = LimitSurfaceCopy.value(model.settings[limit], of: limit)
        return SettingsValueRow(
            title: title,
            detail: waiting ?? detail,
            tone: waiting == nil ? .secondary : .warning,
            value: Binding(
                get: { model.requestedLimit(limit) },
                set: { model.requestLimit(limit, value: $0) }
            ),
            range: range, step: step, usesMinutes: usesMinutes,
            shownValue: model.settings[limit],
            action: waiting == nil ? nil : SettingsRowAction(
                title: LimitSurfaceCopy.keep(standing),
                accessibilityLabel: LimitSurfaceCopy.keepAccessibility(title, standing: standing)
            ) {
                model.cancelPendingLimit(limit)
            }
        )
    }
}

/// Five steppers for the five warning stages, kept behind one disclosure
/// because the stored model has five independent times. Every edit goes
/// through `WarningIntervals.normalized` so the order is always preserved.
struct SettingsWarningPanel: View {
    @Environment(CurfewAppModel.self) private var model
    @State private var showsWarningTimes: Bool

    init(expandedDetails: Bool = false) {
        _showsWarningTimes = State(initialValue: expandedDetails)
    }

    private static let fallbackChimeDetail =
        "Sounds a soft chime in the last five minutes if macOS blocks warning banners."

    var body: some View {
        @Bindable var model = model
        return SettingsGroup("Warnings") {
            DisclosureGroup(isExpanded: $showsWarningTimes) {
                warningControls
                    .padding(.top, 4)
            } label: {
                SettingsRowLabel(
                    title: "Warning times",
                    detail: SettingsCopy.warningSummary(model.settings.warningIntervals)
                )
            }
            SettingsToggleRow(
                title: "Play chime when notifications are off",
                detail: Self.fallbackChimeDetail,
                isOn: $model.settings.warningFallbackSoundEnabled
            )
        }
    }

    private var warningControls: some View {
        let intervals = model.settings.warningIntervals
        return VStack(alignment: .leading, spacing: CurfewSpacing.small) {
            SettingsValueRow(
                title: "First warning", value: warningBinding(
                    get: { $0.thirtyMinutes }, set: { $0.thirtyMinutes = $1 }
                ), range: (intervals.fifteenMinutes + 1) ... 360, usesMinutes: true
            )
            SettingsValueRow(
                title: "Second warning", value: warningBinding(
                    get: { $0.fifteenMinutes }, set: { $0.fifteenMinutes = $1 }
                ), range: (intervals.fiveMinutes + 1) ... (intervals.thirtyMinutes - 1),
                usesMinutes: true
            )
            SettingsValueRow(
                title: "Third warning", value: warningBinding(
                    get: { $0.fiveMinutes }, set: { $0.fiveMinutes = $1 }
                ), range: (intervals.twoMinutes + 1) ... (intervals.fifteenMinutes - 1),
                usesMinutes: true
            )
            SettingsValueRow(
                title: "Fourth warning", value: warningBinding(
                    get: { $0.twoMinutes }, set: { $0.twoMinutes = $1 }
                ), range: (intervals.oneMinute + 1) ... (intervals.fiveMinutes - 1),
                usesMinutes: true
            )
            SettingsValueRow(
                title: "Final warning", value: warningBinding(
                    get: { $0.oneMinute }, set: { $0.oneMinute = $1 }
                ), range: 1 ... (intervals.twoMinutes - 1), usesMinutes: true
            )
        }
    }

    /// Builds a `Binding<Int>` that round-trips changes through
    /// `WarningIntervals.normalized`, so user edits can never produce an
    /// invalid (non-monotonic) interval set.
    ///
    /// - Parameters:
    ///   - get: extract the current value for a specific interval.
    ///   - set: mutate the given `WarningIntervals` to apply a new value.
    private func warningBinding(
        get: @escaping (WarningIntervals) -> Int,
        set: @escaping (inout WarningIntervals, Int) -> Void
    ) -> Binding<Int> {
        Binding(
            get: {
                get(model.settings.warningIntervals)
            },
            set: { newValue in
                var intervals = model.settings.warningIntervals
                set(&intervals, newValue)
                model.settings.warningIntervals = intervals.normalized
            }
        )
    }
}

/// Whether Curfew shuts this Mac down after the lock, and how long it waits.
struct SettingsShutdownPanel: View {
    @Environment(CurfewAppModel.self) private var model
    /// Owned by the Settings window, so a refusal stays visible after the
    /// person looks at another page.
    @Binding var shutdownPermission: ShutdownAutomationPermission.Result?

    var body: some View {
        @Bindable var model = model
        return SettingsGroup("Shut down after curfew") {
            switch ShutdownPanelState.resolve(isAvailable: SystemShutdownController.isAvailable) {
            case .available:
                SettingsToggleRow(
                    title: "Shut down this Mac after curfew",
                    detail: SettingsCopy.shutdownPermissionReason,
                    isOn: Binding(
                        get: { model.settings.autoShutdownEnabled },
                        set: { enabled in
                            model.settings.autoShutdownEnabled = enabled
                            if enabled {
                                askForShutdownPermission()
                            }
                        }
                    )
                )
                if shutdownPermission == .denied {
                    SettingsActionRow(
                        title: SettingsCopy.shutdownPermissionDenied,
                        tone: .warning,
                        actionTitle: "Open Automation settings"
                    ) {
                        ShutdownAutomationPermission.openSystemSettings()
                    }
                }
                SettingsValueRow(
                    title: "Wait before shutting down",
                    value: $model.settings.autoShutdownDelayMinutes,
                    range: 1 ... 60, usesMinutes: true
                )
                .disabled(!model.settings.autoShutdownEnabled)
            case .unavailable(let message):
                SettingsActionRow(
                    title: "Shut down this Mac after curfew",
                    detail: message,
                    actionTitle: nil
                )
            }
        }
    }

    /// Asks macOS for Automation access the moment shutdown is switched on,
    /// so the prompt never first appears at night during a real shutdown.
    private func askForShutdownPermission() {
        guard !model.isDemoSession else { return }
        Task {
            shutdownPermission = await ShutdownAutomationPermission.request()
        }
    }
}

extension FullScreenLockoutMode {
    /// Short menu label shown in Settings → Limits.
    var settingsTitle: String {
        switch self {
        case .coverAndRecover:
            "Cover and recover"
        case .coverOnly:
            "Cover only"
        case .exitFullScreen:
            "Exit full screen"
        }
    }

    /// One-sentence explanation of how the selected mode handles full-screen apps.
    var settingsDetail: String {
        switch self {
        case .coverAndRecover:
            "Cover full-screen apps in place, then move stubborn apps out of full screen."
        case .coverOnly:
            "Place the lock over full-screen apps without moving or hiding them."
        case .exitFullScreen:
            "Ask full-screen apps to leave full screen as soon as curfew begins."
        }
    }
}

/// Lets the person choose how Curfew handles full-screen apps at curfew.
struct SettingsFullScreenLockoutPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        return SettingsGroup("Full-screen apps") {
            SettingsPickerRow(
                title: "When an app is full screen",
                detail: model.settings.fullScreenLockoutMode.settingsDetail,
                selection: $model.settings.fullScreenLockoutMode
            ) {
                ForEach(FullScreenLockoutMode.allCases, id: \.self) { mode in
                    Text(mode.settingsTitle).tag(mode)
                }
            }
        }
    }
}

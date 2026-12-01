import CurfewKit
import SwiftUI

/// Accessibility and enforcement health section in Settings → Protection.
struct SettingsEnforcementHealthPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        if model.enforcementHealth.isFullyActive {
            Section {
                CurfewSectionTitle(
                    title: "Accessibility"
                )

                Label(
                    model.enforcementHealth.settingsStatusTitle,
                    systemImage: "checkmark.circle.fill"
                )
                .font(CurfewTypography.bodyEmphasis(14))
                .foregroundStyle(CurfewTheme.accent)

                Text(EnforcementHealth.activeSettingsDetail)
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            EnforcementHealthBanner(health: model.enforcementHealth) {
                model.requestAccessibilityAccess()
            }
        }
    }
}

/// Extension and override weekly budgets plus reset-day selector.
struct SettingsExtensionsPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            CurfewSectionTitle(title: "Extensions and Overrides")

            allowanceControls(
                title: "Extensions", detail: "Delay scheduled lockout.",
                weeklyLimit: $model.settings.extensionWeeklyLimit,
                duration: $model.settings.extensionDurationMinutes,
                minimumDuration: 5
            )
            allowanceControls(
                title: "Overrides", detail: "Temporarily unlock during lockout.",
                weeklyLimit: $model.settings.overrideWeeklyLimit,
                duration: $model.settings.overrideDurationMinutes,
                minimumDuration: 15
            )

            Divider()

            Picker("Weekly reset day", selection: $model.settings.resetWeekday) {
                ForEach(Weekday.allCases) { weekday in
                    Text(weekday.shortName).tag(weekday)
                }
            }
            .pickerStyle(.segmented)

            Text("Extension and override budgets refresh on this day each week.")
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func allowanceControls(
        title: String, detail: String, weeklyLimit: Binding<Int>, duration: Binding<Int>,
        minimumDuration: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(CurfewTypography.bodyEmphasis(13))
                Text(detail)
                    .font(CurfewTypography.body(12))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 24) {
                SettingsValueRow(
                    title: "Per week", value: weeklyLimit, range: 0 ... 10,
                    accessibilityTitle: "\(title) per week"
                )
                SettingsValueRow(
                    title: "Duration", value: duration, range: minimumDuration ... 60,
                    step: 5, usesMinutes: true, accessibilityTitle: "\(title) duration"
                )
            }
        }
        .padding(.vertical, 4)
    }
}

/// Warning intervals panel enforcing monotonic ordering through
/// `WarningIntervals.normalized`.
struct SettingsWarningPanel: View {
    @Environment(CurfewAppModel.self) private var model
    @State private var showsWarningTimes: Bool

    init(expandedDetails: Bool = false) {
        _showsWarningTimes = State(initialValue: expandedDetails)
    }

    var body: some View {
        Section {
            CurfewSectionTitle(title: "Warning Intervals")

            let intervals = model.settings.warningIntervals
            let minutes = [
                intervals.thirtyMinutes, intervals.fifteenMinutes, intervals.fiveMinutes,
                intervals.twoMinutes, intervals.oneMinute
            ].map(String.init).joined(separator: ", ")
            Text("Warnings before lockout: \(minutes) min")
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("Change warning times", isExpanded: $showsWarningTimes) {
                warningControls
                    .padding(.top, 8)
            }
        }
    }

    private var warningControls: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            Text("Time before lockout")
                .font(CurfewTypography.label())
                .foregroundStyle(CurfewTheme.mutedInk)
            SettingsValueRow(
                title: "First warning", value: warningBinding(
                    get: { $0.thirtyMinutes }, set: { $0.thirtyMinutes = $1 }
                ), range: (model.settings.warningIntervals.fifteenMinutes + 1) ... 360,
                usesMinutes: true
            )
            SettingsValueRow(
                title: "Second warning", value: warningBinding(
                    get: { $0.fifteenMinutes }, set: { $0.fifteenMinutes = $1 }
                ), range: (model.settings.warningIntervals.fiveMinutes + 1) ...
                    (model.settings.warningIntervals.thirtyMinutes - 1), usesMinutes: true
            )
            SettingsValueRow(
                title: "Third warning", value: warningBinding(
                    get: { $0.fiveMinutes }, set: { $0.fiveMinutes = $1 }
                ), range: (model.settings.warningIntervals.twoMinutes + 1) ...
                    (model.settings.warningIntervals.fifteenMinutes - 1), usesMinutes: true
            )
            SettingsValueRow(
                title: "Fourth warning", value: warningBinding(
                    get: { $0.twoMinutes }, set: { $0.twoMinutes = $1 }
                ), range: (model.settings.warningIntervals.oneMinute + 1) ...
                    (model.settings.warningIntervals.fiveMinutes - 1), usesMinutes: true
            )
            SettingsValueRow(
                title: "Final warning", value: warningBinding(
                    get: { $0.oneMinute }, set: { $0.oneMinute = $1 }
                ), range: 1 ... (model.settings.warningIntervals.twoMinutes - 1), usesMinutes: true
            )
        }
    }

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

/// Auto-shutdown toggle and delay controls.
struct SettingsShutdownPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            CurfewSectionTitle(title: "Automatic Shutdown")
            switch ShutdownPanelState.resolve(isAvailable: SystemShutdownController.isAvailable) {
            case .available:
                SettingsToggleRow(
                    title: "Enable auto shutdown",
                    isOn: $model.settings.autoShutdownEnabled
                )

                SettingsValueRow(
                    title: "Shutdown delay", value: $model.settings.autoShutdownDelayMinutes,
                    range: 1 ... 60, usesMinutes: true
                )
                .disabled(!model.settings.autoShutdownEnabled)

                Text(ShutdownPanelState.availableExplanation)
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            case .unavailable(let message):
                Text(message)
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

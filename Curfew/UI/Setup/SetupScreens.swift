import CurfewKit
import SwiftUI

// MARK: Shared parts

/// A row of chips with one chosen. A person's own setting chooses none.
struct SetupChips<Option: Identifiable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let options: [Option]
    let selected: Option.ID?
    let label: String
    let title: (Option) -> String
    let choose: (Option) -> Void

    var body: some View {
        HStack(spacing: GettingStartedLayout.spacing8) {
            ForEach(options) { option in
                Toggle(isOn: Binding(
                    get: { selected == option.id },
                    set: { isOn in
                        guard isOn else { return }
                        withAnimation(
                            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)
                        ) {
                            choose(option)
                        }
                    }
                )) {
                    Text(title(option)).padding(.horizontal, 10)
                }
                .toggleStyle(GettingStartedChipStyle())
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// One thing to turn on: its name, and its control or state at the far end.
struct SetupRow<Control: View>: View {
    let title: String
    /// Why, for a person who wants to know, as the tooltip.
    var hint: String?
    @ViewBuilder var control: Control
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        HStack(spacing: GettingStartedLayout.spacing12) {
            Text(title).sundownFont(.body, size: metrics.body)
            Spacer(minLength: 0)
            control
        }
        .frame(height: 52 * metrics.unit)
        .contentShape(Rectangle())
        .help(hint ?? "")
        .accessibilityElement(children: .contain)
    }
}

// MARK: The questions

/// The questions at curfew and in the morning. The small Mac asks whichever
/// was touched last.
struct SetupQuestionsContent: View {
    @Environment(CurfewAppModel.self) private var model
    @Binding var gate: ReflectionGate
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing16) {
            presets(
                .evening, label: GettingStartedCopy.atCurfew, options: ReflectionPreset.evening
            )
            presets(
                .morning, label: GettingStartedCopy.inTheMorning, options: ReflectionPreset.morning
            )
        }
    }

    private func presets(
        _ kind: ReflectionGate, label: String, options: [ReflectionPreset]
    ) -> some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing8) {
            Text(label)
                .sundownFont(.body, size: metrics.small)
                .accessibilityHidden(true)
            SetupChips(
                options: options, selected: model.reflectionPreset(for: kind)?.id,
                label: label, title: \.label
            ) { preset in
                gate = kind
                model.applyReflectionPreset(preset, gate: kind)
            }
        }
    }
}

// MARK: The permission

/// Accessibility, alone: one line saying why, and the state of the grant in a
/// place that is always there, so it appears without moving anything.
struct SetupPermissionContent: View {
    let granted: Bool
    let waiting: Bool
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var status: String? {
        granted ? GettingStartedCopy.allowed : waiting ? GettingStartedCopy.waitingForAccess : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing16) {
            Text(GettingStartedCopy.accessibilityLine).setupBody(metrics.body)
            ZStack(alignment: .leading) {
                if let status {
                    GettingStartedStatus(text: status, done: granted)
                        .id(status)
                        .transition(.opacity)
                }
            }
            .frame(height: 24)
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: status
            )
        }
    }
}

// MARK: The warnings

/// When the warnings start, and notifications to show them over other apps.
struct SetupWarningsContent: View {
    @Environment(CurfewAppModel.self) private var model
    let notificationStatus: SetupPermissionStatus
    let onAllowNotifications: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing16) {
            SetupChips(
                options: WarningPreset.all,
                selected: WarningPreset.matching(model.settings.warningIntervals)?.id,
                label: FirstRunStep.warnings.title, title: \.label
            ) { model.applyWarningPreset($0) }
            SetupRow(
                title: GettingStartedCopy.notificationsAsk,
                hint: GettingStartedCopy.notificationsReason
            ) {
                switch notificationStatus {
                case .notAsked:
                    Button("Allow", action: onAllowNotifications)
                        .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                        .accessibilityLabel("Allow notifications")
                        .accessibilityHint(GettingStartedCopy.notificationsReason)
                case .allowed:
                    GettingStartedStatus(text: GettingStartedCopy.allowed, done: true)
                case .off:
                    GettingStartedStatus(
                        text: String(
                            localized: "Off",
                            comment: "Setup notifications turned off state."
                        ),
                        done: false
                    )
                }
            }
        }
    }
}

// MARK: Restarts

/// The Curfew helper where this build has one, open at login, and the menu
/// bar. Continue without touching a row is the skip.
struct SetupBackgroundContent: View {
    let showsHelper: Bool
    let helperStatus: SetupHelperStatus
    let onInstallHelper: () -> Void
    let onApproveHelper: () -> Void
    @Binding var opensAtLogin: Bool
    @Binding var showsMenuBarIcon: Bool

    var body: some View {
        VStack(spacing: 0) {
            if showsHelper {
                SetupRow(
                    title: GettingStartedCopy.helperAsk, hint: GettingStartedCopy.helperReason
                ) { helperControl }
            }
            toggle(GettingStartedCopy.openAtLogin, isOn: $opensAtLogin)
            toggle(GettingStartedCopy.menuBarIcon, isOn: $showsMenuBarIcon)
        }
        // The first row's name lines up with the heading.
        .padding(.top, -GettingStartedLayout.spacing12)
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        SetupRow(title: title) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(SetupSwitchStyle())
        }
    }

    @ViewBuilder private var helperControl: some View {
        switch helperStatus {
        case .notInstalled:
            Button(GettingStartedCopy.installHelper, action: onInstallHelper)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Install the Curfew helper")
                .accessibilityHint(GettingStartedCopy.helperReason)
        case .failed:
            Button("Try again", action: onInstallHelper)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Try installing the Curfew helper again")
        case .installing:
            GettingStartedStatus(
                text: String(localized: "Installing", comment: "Setup Curfew helper state."),
                done: false
            )
        case .needsApproval:
            Button("Approve", action: onApproveHelper)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Approve the Curfew helper in System Settings")
        case .installed:
            GettingStartedStatus(
                text: String(localized: "Installed", comment: "Setup Curfew helper state."),
                done: true
            )
        }
    }
}

// MARK: Tools

/// Tools that start work blocks. Each is optional; Continue is the skip.
struct SetupToolsContent: View {
    @Environment(CurfewAppModel.self) private var model

    private var showsDocket: Bool {
        TaskBrowserPanelCopy.availabilityMessage(for: .current) == nil || model.isDemoSession
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsDocket {
                SetupRow(title: GettingStartedCopy.docketAsk) { docketControl }
            }
            SetupRow(title: GettingStartedCopy.calendarAsk) { calendarControl }
        }
        .padding(.top, -GettingStartedLayout.spacing12)
    }

    @ViewBuilder private var docketControl: some View {
        let controller = model.taskBrowserEnforcement
        if controller.viewModel.docketAuthorization.isHealthy {
            GettingStartedStatus(
                text: String(localized: "Connected", comment: "Setup Docket state."),
                done: true
            )
        } else {
            Button(GettingStartedCopy.connect) {
                guard !model.isDemoSession else { return }
                Task { try? await controller.connect() }
            }
            .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
            .accessibilityLabel("Connect Docket")
        }
    }

    @ViewBuilder private var calendarControl: some View {
        let trigger = model.workBlockCalendar
        let workBlocks = model.browserNativeRuntime.workBlocks
        if trigger.calendars.isEmpty {
            Button(GettingStartedCopy.chooseCalendar) {
                guard !model.isDemoSession else { return }
                Task { await trigger.requestAccess() }
            }
            .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
        } else {
            Menu {
                Button("None") { Task { await trigger.choose(calendarID: nil) } }
                ForEach(trigger.calendars) { calendar in
                    Button(calendar.title) {
                        Task { await trigger.choose(calendarID: calendar.id) }
                    }
                }
            } label: {
                Text(
                    trigger.calendars.first { $0.id == workBlocks.calendarID }?.title
                        ?? String(localized: "None", comment: "No calendar starts work blocks.")
                )
            }
            .menuStyle(.button)
            .fixedSize()
            .accessibilityLabel("Calendar for work blocks")
        }
    }
}

// MARK: The end

/// When this Mac unlocks and, once, what is weaker without the Curfew helper.
struct SetupReadyContent: View {
    let unlock: Date?
    let helperNote: String?
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing12) {
            if let unlock {
                Text(GettingStartedCopy.unlockLine(unlock)).setupBody(metrics.body)
            }
            if let helperNote {
                Text(helperNote)
                    .setupBody(metrics.small)
                    .foregroundStyle(GettingStartedPalette.quietInk)
            }
        }
    }
}

import AppKit
import CurfewKit
import SwiftUI

// MARK: Warnings

/// When the warnings start, as three chips, with the warnings drawn on a line
/// that ends at curfew.
struct GettingStartedWarningsContent: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        let intervals = model.settings.warningIntervals
        VStack(spacing: GettingStartedLayout.spacing16) {
            HStack(spacing: GettingStartedLayout.spacing8) {
                ForEach(WarningPreset.all) { preset in
                    Toggle(isOn: Binding(
                        get: { WarningPreset.matching(intervals)?.id == preset.id },
                        set: { isOn in
                            if isOn {
                                withAnimation(.snappy(duration: 0.35)) {
                                    model.applyWarningPreset(preset)
                                }
                            }
                        }
                    )) {
                        Text(preset.label).padding(.horizontal, GettingStartedLayout.spacing8)
                    }
                    .toggleStyle(GettingStartedChipStyle())
                }
            }
            GettingStartedWarningLine(minutes: WarningPreset.minutes(intervals))
                .frame(width: 440, height: 44)
            Text(GettingStartedCopy.warningsLine(intervals))
                .setupBody(metrics.small)
                .contentTransition(.numericText())
        }
    }
}

/// The warnings as marks on a line from the first warning to curfew.
struct GettingStartedWarningLine: View {
    let minutes: [Int]
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        GeometryReader { proxy in
            let first = Double(minutes.first ?? 30)
            let width = proxy.size.width - 24
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(GettingStartedPalette.ink.opacity(0.35))
                    .frame(width: width, height: 2)
                    .offset(y: 7)
                ForEach(minutes, id: \.self) { minute in
                    let place = width * (1 - Double(minute) / first)
                    VStack(spacing: GettingStartedLayout.spacing4) {
                        Circle()
                            .fill(GettingStartedPalette.ink)
                            .frame(width: 10, height: 10)
                        Text("\(minute)")
                            .sundownFont(.button, size: metrics.small)
                            .monospacedDigit()
                    }
                    .frame(width: 32)
                    .offset(x: place - 16, y: 2)
                }
                Image(systemName: "moon.fill")
                    .sundownFont(.body, size: 14)
                    .offset(x: width + 6, y: 0)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Integrations

/// Tools that start work blocks. Each is optional; Continue is the skip.
struct GettingStartedIntegrationsContent: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.setupMetrics) private var metrics

    private var showsDocket: Bool {
        TaskBrowserPanelCopy.availabilityMessage(for: .current) == nil || model.isDemoSession
    }

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing12) {
            if showsDocket {
                GettingStartedRow(
                    symbol: "checklist", title: GettingStartedCopy.docketName,
                    line: GettingStartedCopy.docketLine
                ) { docketControl }
            }
            GettingStartedRow(
                symbol: "calendar", title: GettingStartedCopy.calendarName,
                line: GettingStartedCopy.calendarLine
            ) { calendarControl }
        }
        .frame(maxWidth: 520)
    }

    @ViewBuilder
    private var docketControl: some View {
        let controller = model.taskBrowserEnforcement
        if controller.viewModel.docketAuthorization.isHealthy {
            GettingStartedStatus(text: "Connected", done: true)
        } else {
            Button(GettingStartedCopy.connect) {
                guard !model.isDemoSession else { return }
                Task { try? await controller.connect() }
            }
            .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
            .accessibilityLabel("Connect Docket")
        }
    }

    @ViewBuilder
    private var calendarControl: some View {
        let trigger = model.workBlockCalendar
        let workBlocks = model.browserNativeRuntime.workBlocks
        if trigger.calendars.isEmpty {
            Button(GettingStartedCopy.chooseCalendar) {
                guard !model.isDemoSession else { return }
                Task { await trigger.requestAccess() }
            }
            .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
            .accessibilityLabel("Choose a calendar")
        } else {
            Menu {
                Button("None") { Task { await trigger.choose(calendarID: nil) } }
                ForEach(trigger.calendars) { calendar in
                    Button(calendar.title) {
                        Task { await trigger.choose(calendarID: calendar.id) }
                    }
                }
            } label: {
                Text(trigger.calendars.first { $0.id == workBlocks.calendarID }?.title ?? "None")
            }
            .menuStyle(.button)
            .fixedSize()
            .accessibilityLabel("Calendar for work blocks")
        }
    }
}

// MARK: Background

/// Open at login and the menu bar icon, both on unless turned off.
struct GettingStartedBackgroundContent: View {
    @Binding var opensAtLogin: Bool
    @Binding var showsMenuBarIcon: Bool

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing12) {
            GettingStartedRow(
                symbol: "power", title: GettingStartedCopy.openAtLogin,
                line: GettingStartedCopy.openAtLoginLine
            ) {
                Toggle(GettingStartedCopy.openAtLogin, isOn: $opensAtLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(SundownPalette.emberDeep)
            }
            GettingStartedRow(
                symbol: "menubar.rectangle", title: GettingStartedCopy.menuBarIcon,
                line: GettingStartedCopy.menuBarIconLine
            ) {
                Toggle(GettingStartedCopy.menuBarIcon, isOn: $showsMenuBarIcon)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(SundownPalette.emberDeep)
            }
        }
        .frame(maxWidth: 520)
    }
}

/// A setup row: a symbol, a name with one line under it, and a control in a
/// fixed place at the trailing edge.
struct GettingStartedRow<Control: View>: View {
    let symbol: String
    let title: String
    let line: String
    @ViewBuilder var control: Control
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        HStack(spacing: GettingStartedLayout.spacing16) {
            Image(systemName: symbol)
                .font(.system(size: metrics.body * 1.2))
                .frame(width: metrics.body * 1.8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).sundownFont(.button, size: metrics.body)
                Text(line).sundownFont(.body, size: metrics.small).opacity(0.85)
            }
            Spacer(minLength: GettingStartedLayout.spacing12)
            control
                .frame(minWidth: 104, alignment: .trailing)
        }
        .accessibilityElement(children: .contain)
    }
}

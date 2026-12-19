import AppKit
import CurfewKit
import SwiftUI

/// "Calendar" under "Starts from": the chosen calendar, opening a page to pick
/// it or to repair access.
struct WorkBlockCalendarRow: View {
    @Environment(CurfewAppModel.self) private var model

    private var workBlocks: WorkBlockCoordinator {
        model.browserNativeRuntime.workBlocks
    }

    var body: some View {
        let trigger = model.workBlockCalendar
        let chosen = trigger.calendars.first { $0.id == workBlocks.calendarID }?.title
        return SettingsDetailRow(
            title: "Calendar",
            detail: trigger.needsAccessRepair
                ? "Curfew can't read your calendar, so events don't start blocks." : nil,
            tone: trigger.needsAccessRepair ? .warning : .secondary,
            value: trigger.needsAccessRepair ? nil : (chosen ?? "None"),
            identifier: "work-block-source-calendar"
        ) {
            calendarDetail
        }
    }

    @ViewBuilder
    private var calendarDetail: some View {
        let trigger = model.workBlockCalendar
        SettingsGroup(
            footer: "Every timed event on this calendar is a work block from its start to its end. "
                + "Moving or deleting an event never ends its block early."
        ) {
            if trigger.needsAccessRepair {
                SettingsActionRow(
                    title: "Calendar access is off",
                    detail: "Curfew can't read your calendar, so events don't start work blocks.",
                    tone: .warning,
                    actionTitle: "Open Privacy Settings"
                ) {
                    if let url = URL(
                        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
                    ) {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else if trigger.calendars.isEmpty {
                SettingsActionRow(
                    title: "Calendar",
                    detail: "None chosen",
                    actionTitle: "Choose calendar\u{2026}"
                ) {
                    Task { await trigger.choose(calendarID: workBlocks.calendarID) }
                }
            } else {
                SettingsRow(title: "Calendar") {
                    Picker("Calendar", selection: Binding(
                        get: { workBlocks.calendarID ?? "" },
                        set: { id in
                            Task { await trigger.choose(calendarID: id.isEmpty ? nil : id) }
                        }
                    )) {
                        Text("None").tag("")
                        ForEach(trigger.calendars) { calendar in
                            Text(calendar.title).tag(calendar.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .accessibilityIdentifier("work-block-calendar")
            }
        }
    }
}

/// "Scripts and assistants" under "Starts from": the ways a script starts a block.
struct WorkBlockScriptsRow: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        SettingsDetailRow(
            title: "Scripts and assistants",
            detail: "curfew-ctl, assistants you allow, and a local web address",
            identifier: "work-block-source-scripts"
        ) {
            SettingsGroup(
                "Command line",
                footer: "Use a time of day, an ISO 8601 time or a length such as +90m."
            ) {
                commandRow("curfew-ctl block start --profile Snorkel --until 17:30")
            }
            SettingsGroup(
                "Assistants",
                footer: "Assistants can start a block with curfew_start_work_block when "
                    + "Allow assistants on this Mac is on in Integrations."
            ) {
                SettingsRow(title: "Allow assistants on this Mac") {
                    statusValue(model.settings.mcpEnabled ? "On" : "Off")
                }
            }
            SettingsGroup(
                "Local web address",
                footer: "While Curfew runs it listens on 127.0.0.1 and writes the address to "
                    + "WorkBlocks/endpoint.json. Requests need the token Curfew keeps in your "
                    + "login keychain."
            ) {
                commandRow("POST /v1/work-blocks")
            }
        }
    }

    private func commandRow(_ command: String) -> some View {
        Text(command)
            .font(.system(size: 12, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
    }

    private func statusValue(_ text: String) -> some View {
        Text(text)
            .font(CurfewTypography.body(13))
            .foregroundStyle(CurfewTheme.mutedInk)
    }
}

import AppKit
import CurfewKit
import SwiftUI

/// The running work block, what started it, and the saved allow-list profiles
/// a block uses.
struct SettingsWorkBlocksPanel: View {
    @Environment(CurfewAppModel.self) private var model
    @State private var editing: WorkBlockProfile?

    private var workBlocks: WorkBlockCoordinator {
        model.browserNativeRuntime.workBlocks
    }

    var body: some View {
        Group {
            SettingsGroup(
                "Now",
                footer: "Only the profile's apps and websites stay open until the block ends. "
                    + "Nothing ends a block early except break-glass."
            ) {
                // The timeline's date is when the last tick was scheduled, which can be
                // before a block that just started, so ask about the present instead.
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    currentBlock(at: max(context.date, Date()))
                }
            }
            SettingsGroup(
                "Starts from",
                footer: "Each of these starts a block or makes the running one longer. "
                    + "None of them can end one early."
            ) {
                DocketSourceRow(controller: model.taskBrowserEnforcement)
                calendarRow
                scriptsRow
            }
            SettingsGroup(
                "Profiles",
                footer: "A block uses the profile whose name appears in the task or event "
                    + "title, such as \u{201C}Snorkel\u{201D}. Otherwise it uses the default profile."
            ) {
                ForEach(workBlocks.profiles) { profile in
                    profileRow(profile)
                }
                SettingsActionRow(
                    title: workBlocks.profiles.isEmpty ? "No profiles yet" : "New profile",
                    detail: workBlocks.profiles.isEmpty
                        ? "Without a profile, a block allows only Curfew and the apps macOS needs."
                        : nil,
                    actionTitle: "Add profile"
                ) {
                    editing = WorkBlockProfile(name: "", isDefault: workBlocks.profiles.isEmpty)
                }
            }
            whileABlockRuns
        }
        .sheet(item: $editing) { profile in
            WorkBlockProfileEditor(profile: profile) { saved in
                workBlocks.saveProfile(saved)
                editing = nil
            } cancel: {
                editing = nil
            }
        }
    }

    private var whileABlockRuns: some View {
        SettingsGroup(
            "While a block runs",
            footer: "Curfew, Finder, System Settings and your protected terminals stay open "
                + "in every block."
        ) {
            SettingsRow(
                title: "Apps",
                detail: "Other apps close and wait until the block ends."
            ) { statusValue("Always limited") }
            if showsChromeWebsites {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    ChromeWebsitesRow(
                        controller: model.taskBrowserEnforcement,
                        lockedUntil: workBlocks.currentPolicy(at: max(context.date, Date()))?
                            .plannedEnd
                    )
                }
            }
            SettingsRow(
                title: "Other browsers",
                detail: "Safari, Firefox and other browsers stay closed."
            ) { statusValue("Always closed") }
            SettingsActionRow(
                title: "Password manager",
                detail: workBlocks.passwordManagerBundleID
                    .map(WorkBlockProfileEditor.displayName(for:)) ?? "None chosen",
                actionTitle: "Choose\u{2026}"
            ) {
                if let app = CommitmentApplicationPicker.choose(adding: [])?.applications.first {
                    workBlocks.setPasswordManager(app.id)
                }
            }
            .accessibilityIdentifier("work-block-password-manager")
        }
    }

    private var showsChromeWebsites: Bool {
        (CurfewFlavor.current != .development || model.isDemoSession)
            && BrowserExtensionListing.showsChromeSettings(
                setupIsComplete: model.taskBrowserEnforcement.settings.setupIsComplete
            )
    }

    private func statusValue(_ text: String) -> some View {
        Text(text)
            .font(CurfewTypography.body(13))
            .foregroundStyle(CurfewTheme.mutedInk)
    }

    private var scriptsRow: some View {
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
                    + "WorkBlocks/endpoint.json. Requests need the token saved in your "
                    + "login keychain."
            ) {
                commandRow("POST /v1/work-blocks")
            }
        }
    }

    private func commandRow(_ command: String) -> some View {
        ScaledMonospaceText(command)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
    }

    @ViewBuilder
    private func currentBlock(at date: Date) -> some View {
        if let policy = workBlocks.currentPolicy(at: date), let block = policy.blocks.first {
            SettingsRow(
                title: block.title,
                detail: Self.detail(for: block, policy: policy),
                tone: policy.state == .unhealthy ? .warning : .secondary
            ) {
                Text(Self.allowanceSummary(policy.allowList))
                    .font(CurfewTypography.body(12))
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            .accessibilityIdentifier("work-block-current")
            SettingsActionRow(
                title: "Break",
                detail: policy.state == .onBreak
                    ? "On a break. Everything is open for now."
                    : workBlocks.canRequestBreak(at: date)
                    ? "Everything opens for 15 minutes. Each block has one break."
                    : "This block's break is used.",
                actionTitle: "Take a 15-minute break",
                identifier: "work-block-break"
            ) {
                workBlocks.requestBreak(at: Date())
            }
            .disabled(!workBlocks.canRequestBreak(at: date))
        } else {
            SettingsRow(
                title: "No work block is running",
                detail: "Every app and site is open."
            ) { EmptyView() }
        }
    }

    private func profileRow(_ profile: WorkBlockProfile) -> some View {
        SettingsRow(
            title: profile.name,
            detail: Self.allowanceSummary(profile.allowList)
                + (profile.isDefault ? " · Default" : "")
        ) {
            HStack(spacing: 8) {
                Menu("Start\u{2026}") {
                    ForEach(Self.manualLengths, id: \.self) { minutes in
                        Button("\(minutes) minutes") {
                            workBlocks.startManualBlock(
                                profile: profile,
                                minutes: minutes,
                                at: Date()
                            )
                        }
                    }
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(CurfewSecondaryButtonStyle(size: SettingsActionRow.buttonSize))
                .fixedSize()
                .accessibilityLabel("Start a block with \(profile.name)")
                Button("Edit") { editing = profile }
                    .buttonStyle(CurfewSecondaryButtonStyle(size: SettingsActionRow.buttonSize))
                    .accessibilityLabel("Edit \(profile.name)")
                Button("Delete", role: .destructive) { workBlocks.deleteProfile(id: profile.id) }
                    .buttonStyle(CurfewSecondaryButtonStyle(size: SettingsActionRow.buttonSize))
                    .accessibilityLabel("Delete \(profile.name)")
            }
        }
    }
}

extension SettingsWorkBlocksPanel {
    private var calendarRow: some View {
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

    /// A block started by hand runs its full length; nothing ends it early.
    static let manualLengths = [25, 50, 90]

    static func detail(for block: WorkBlock, policy: WorkBlockPolicy) -> String {
        let until = policy.plannedEnd.map {
            "until \($0.formatted(date: .omitted, time: .shortened))"
        } ?? "until you finish the task"
        let base = "\(block.source.displayName) · \(until)"
        switch policy.state {
        case .unhealthy: return base + ". Docket isn't answering, so the block stays on."
        case .onBreak: return base + ". On a break."
        case .active, .ended: return base
        }
    }

    static func allowanceSummary(_ allowList: WorkBlockAllowList) -> String {
        let apps = allowList.applicationBundleIDs.count
        let sites = allowList.webScopes.count
        let appsText = String(localized: "\(apps) app(s)", comment: "Allowed app count.")
        let sitesText = String(localized: "\(sites) site(s)", comment: "Allowed site count.")
        return "\(appsText) · \(sitesText)"
    }
}

/// Monospaced text that scales with the system text size.
private struct ScaledMonospaceText: View {
    let text: String
    @ScaledMetric(relativeTo: .caption) private var fontSize: CGFloat = 12

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, design: .monospaced))
    }
}

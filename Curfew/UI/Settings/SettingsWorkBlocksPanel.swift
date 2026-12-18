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
            if CurfewFlavor.current != .development || model.isDemoSession {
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
        return "\(apps) \(apps == 1 ? "app" : "apps") · \(sites) \(sites == 1 ? "site" : "sites")"
    }
}

/// Create or change one profile: its name, whether it is the fallback, its apps and its sites.
struct WorkBlockProfileEditor: View {
    @State private var profile: WorkBlockProfile
    @State private var sitesText: String
    @State private var siteError: String?
    let save: (WorkBlockProfile) -> Void
    let cancel: () -> Void

    init(
        profile: WorkBlockProfile,
        save: @escaping (WorkBlockProfile) -> Void,
        cancel: @escaping () -> Void
    ) {
        _profile = State(initialValue: profile)
        _sitesText = State(
            initialValue: profile.allowList.webScopes
                .map { $0.origin + ($0.path ?? "") }
                .sorted()
                .joined(separator: "\n")
        )
        self.save = save
        self.cancel = cancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(profile.name.isEmpty ? "New profile" : profile.name)
                .font(CurfewTypography.title(18))
            TextField("Name, such as Snorkel", text: $profile.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Profile name")
            Toggle("Use when no other profile matches", isOn: $profile.isDefault)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Apps").font(CurfewTypography.bodyEmphasis(12))
                    Spacer()
                    Button("Add apps…", action: addApps)
                }
                ForEach(profile.allowList.applicationBundleIDs.sorted(), id: \.self) { id in
                    HStack {
                        Text(Self.displayName(for: id))
                        Spacer()
                        Button {
                            profile.allowList.applicationBundleIDs.remove(id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(Self.displayName(for: id))")
                    }
                    .font(CurfewTypography.body(13))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Sites, one per line").font(CurfewTypography.bodyEmphasis(12))
                TextEditor(text: $sitesText)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 90)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(CurfewTheme.surfaceMuted, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Sites, one per line")
                if let siteError {
                    Text(siteError)
                        .font(CurfewTypography.body(12))
                        .foregroundStyle(CurfewTheme.warning)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
    }

    private func addApps() {
        let current = profile.allowList.applicationBundleIDs.compactMap {
            try? CommitmentTimeGoal.Application(
                bundleIdentifier: $0,
                name: Self.displayName(for: $0)
            )
        }
        guard let choice = CommitmentApplicationPicker.choose(adding: current) else { return }
        profile.allowList.applicationBundleIDs = Set(choice.applications.map(\.id))
    }

    private func commit() {
        var scopes: Set<BrowserDestinationScope> = []
        for line in sitesText.split(whereSeparator: \.isNewline) {
            let raw = line.trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { continue }
            let value = raw.contains("://") ? raw : "https://" + raw
            guard let destination = try? NormalizedHTTPDestination(value),
                  let scope = destination.path == "/"
                  ? try? BrowserDestinationScope.validatedOrigin(destination.origin)
                  : try? BrowserDestinationScope.validatedPathPrefix(
                      origin: destination.origin, path: destination.path
                  )
            else {
                siteError = "\u{201C}\(raw)\u{201D} isn't a web address Curfew can allow."
                return
            }
            scopes.insert(scope)
        }
        profile.name = profile.name.trimmingCharacters(in: .whitespaces)
        profile.allowList.webScopes = scopes
        save(profile)
    }

    static func displayName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }
}

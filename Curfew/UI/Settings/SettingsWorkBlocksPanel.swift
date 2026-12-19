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
                WorkBlockCalendarRow()
                WorkBlockScriptsRow()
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

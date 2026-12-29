import AppKit
import CurfewKit
import SwiftUI

/// One-click button that merges Curfew's server block into Claude Desktop's
/// config, or a row saying it is already there. Other MCP hosts use the
/// copy-and-paste setup beside it; the registration itself is in
/// `ClaudeDesktopRegistration.swift`.
struct SettingsClaudeDesktopButton: View {
    @Environment(CurfewAppModel.self) private var model
    @Binding var registrationStatus: ClaudeDesktopRegistration.Status

    var body: some View {
        switch registrationStatus {
        case .claudeNotInstalled:
            EmptyView()
        case .alreadyRegistered:
            SettingsActionRow(
                title: "Claude Desktop", detail: "Added to Claude Desktop", actionTitle: nil
            )
        case .willReplace, .notRegistered, .registered:
            SettingsActionRow(
                title: "Claude Desktop",
                detail: "Lets Claude read your schedule and ask for changes.",
                actionTitle: "Add to Claude Desktop"
            ) {
                runClaudeDesktopRegister()
            }
        }
    }

    /// Fires the registration path and surfaces the outcome via NSAlert.
    /// Broken out of the button closure because `NSAlert` chaining reads
    /// better at statement level than inside a trailing closure.
    private func runClaudeDesktopRegister() {
        guard !model.isDemoSession else {
            registrationStatus = .alreadyRegistered
            return
        }
        do {
            let result = try ClaudeDesktopRegistration.register()
            switch result {
            case .registered, .alreadyRegistered:
                registrationStatus = .alreadyRegistered
                // Claude only reads MCP servers at launch, so a config change
                // does nothing until a full quit + relaunch — the #1 reason a
                // freshly-added server "doesn't show up". Make that explicit and
                // offer to do it, since closing the window is not enough.
                presentRestartAlert(alreadyRegistered: result == .alreadyRegistered)
            case .claudeNotInstalled:
                let alert = NSAlert()
                alert.messageText = String(
                    localized: "Claude Desktop not found.",
                    comment: "Alert title when Claude Desktop is missing."
                )
                alert.informativeText = String(
                    localized: "Install Claude Desktop first, then come back here.",
                    comment: "Alert detail when Claude Desktop is missing."
                )
                alert.runModal()
            default:
                let alert = NSAlert()
                alert.messageText = String(
                    localized: "Claude Desktop updated.",
                    comment: "Alert title after updating Claude Desktop."
                )
                alert.runModal()
            }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(
                localized: "Could not update Claude Desktop config.",
                comment: "Alert title when updating Claude Desktop config fails."
            )
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    /// Tells the user Curfew is in the config and that Claude must be fully
    /// relaunched, offering to quit + reopen it for them.
    private func presentRestartAlert(alreadyRegistered: Bool) {
        let alert = NSAlert()
        alert.messageText = alreadyRegistered
            ? String(
                localized: "Curfew is already in Claude's config.",
                comment: "Alert title when already registered."
            )
            : String(
                localized: "Curfew added to Claude Desktop.",
                comment: "Alert title when newly registered."
            )
        alert.informativeText = String(
            localized: "Restart Claude to use Curfew. Any open conversations will remain in Claude.",
            comment: "Alert body prompting Claude Desktop restart."
        )
        alert.addButton(withTitle: String(
            localized: "Restart Claude",
            comment: "Alert button relaunching Claude Desktop."
        ))
        alert.addButton(withTitle: String(
            localized: "Later",
            comment: "Alert button deferring Claude Desktop restart."
        ))
        if alert.runModal() == .alertFirstButtonReturn {
            relaunchClaudeDesktop()
        }
    }

    /// Gracefully quits any running Claude Desktop instance and reopens it so
    /// the new MCP server is picked up. Falls back to `/Applications/Claude.app`
    /// when no instance is running.
    private func relaunchClaudeDesktop() {
        let workspace = NSWorkspace.shared
        let running = workspace.runningApplications.filter {
            $0.bundleURL?.lastPathComponent == "Claude.app"
        }
        let appURL = running.first?.bundleURL
            ?? URL(fileURLWithPath: "/Applications/Claude.app")
        running.forEach { $0.terminate() }
        // Give Claude a moment to quit before relaunching.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            workspace.openApplication(at: appURL, configuration: .init()) { _, _ in }
        }
    }
}

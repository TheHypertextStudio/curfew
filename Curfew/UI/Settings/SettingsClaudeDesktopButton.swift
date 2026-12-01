import AppKit
import CurfewKit
import SwiftUI

/// One-click registration button for Claude Desktop's MCP config, paired with a
/// status badge once registration has already been applied.
struct SettingsClaudeDesktopButton: View {
    @Environment(CurfewAppModel.self) private var model
    @Binding var registrationStatus: ClaudeDesktopRegistration.Status

    var body: some View {
        switch registrationStatus {
        case .claudeNotInstalled:
            EmptyView()
        case .alreadyRegistered:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(CurfewTheme.accent)
                Text("Added to Claude Desktop")
                    .font(CurfewTypography.label(12))
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
        case .willReplace, .notRegistered, .registered:
            Button("Add to Claude Desktop") {
                runClaudeDesktopRegister()
            }
            .buttonStyle(CurfewSecondaryButtonStyle())
        }
    }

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
                // does nothing until a full quit + relaunch.
                presentRestartAlert(alreadyRegistered: result == .alreadyRegistered)
            case .claudeNotInstalled:
                let alert = NSAlert()
                alert.messageText = "Claude Desktop not found."
                alert.informativeText =
                    "Install Claude Desktop first, then come back here."
                alert.runModal()
            default:
                let alert = NSAlert()
                alert.messageText = "Claude Desktop updated."
                alert.runModal()
            }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not update Claude Desktop config."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func presentRestartAlert(alreadyRegistered: Bool) {
        let alert = NSAlert()
        alert.messageText = alreadyRegistered
            ? "Curfew is already in Claude's config."
            : "Curfew added to Claude Desktop."
        alert.informativeText =
            "Restart Claude to use Curfew. Any open conversations will remain in Claude."
        alert.addButton(withTitle: "Restart Claude")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            relaunchClaudeDesktop()
        }
    }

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

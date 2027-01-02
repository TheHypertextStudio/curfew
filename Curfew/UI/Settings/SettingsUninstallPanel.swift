import AppKit
import CurfewKit
import SwiftUI

/// Advanced → Uninstall, its own panel so the destructive action has a
/// visible boundary.
///
/// The uninstall is one-way but only touches filesystem and UserDefaults state
/// the app itself wrote. The app bundle in `/Applications` is left alone and
/// surfaced through a drag-to-Trash prompt, which matches Finder conventions
/// and avoids asking for elevated permissions again.
struct SettingsUninstallPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        SettingsGroup("Remove Curfew") {
            SettingsActionRow(
                title: "Uninstall Curfew",
                detail: model.uninstallIsBlockedByCurfew
                    ? CurfewAppModel.uninstallBlockedMessage
                    : "Deletes settings, history and the license key from this Mac. "
                    + "Your synced schedule is kept. This can't be undone.",
                actionTitle: "Uninstall Curfew…"
            ) {
                confirmUninstall()
            }
            .disabled(model.uninstallIsBlockedByCurfew)
        }
    }

    /// Presents the confirmation dialog, runs the coordinator, then surfaces
    /// the outcome. Broken out of the button closure because `NSAlert`
    /// chaining reads better at statement level than inside a trailing
    /// closure.
    private func confirmUninstall() {
        guard !model.uninstallIsBlockedByCurfew else { return }
        let appName = UninstallCoordinator.appBundleURL(for: .current).lastPathComponent
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Uninstall Curfew on this Mac?",
            comment: "Uninstall confirmation alert title."
        )
        alert.informativeText = String(
            localized: """
            Your settings, history, and license key will be deleted from this Mac. Your synced \
            schedule is kept. You will then move Curfew to the Trash. This cannot be undone.
            """,
            comment: "Uninstall confirmation alert body."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(
            localized: "Uninstall",
            comment: "Destructive uninstall confirmation button."
        ))
        alert.addButton(withTitle: String(localized: "Cancel", comment: "Cancel button."))

        guard alert.runModal() == .alertFirstButtonReturn, !model.isDemoSession,
              !model.uninstallIsBlockedByCurfew else { return }

        model.browserNativeRuntime.stop()
        Task {
            guard await model.privilegedHelperManager.prepareForFullUninstall() else {
                presentDaemonUninstallFailure()
                return
            }
            let outcome = UninstallCoordinator.performUninstall(
                unregisterServices: { [] },
                backgroundService: model.backgroundServiceManager,
                onRecoveryStopped: { model.stopEnforcementForUninstall() }
            )
            UninstallLifecycle.finish(
                outcome: outcome, present: presentUninstallResult,
                terminate: { NSApp.terminate(nil) }
            )
        }
    }

    private func presentDaemonUninstallFailure() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(
            localized: "Curfew couldn’t be uninstalled.",
            comment: "Uninstall error alert title."
        )
        alert.informativeText = model.privilegedHelperManager.lastUserError
            ?? String(
                localized: "The Curfew helper has to be removed before Curfew can delete its saved data.",
                comment: "Uninstall error alert body."
            )
        alert.addButton(withTitle: String(localized: "OK", comment: "OK button."))
        alert.runModal()
    }

    private func presentUninstallResult(_ outcome: UninstallCoordinator.Outcome) {
        if outcome.blockedBeforeCleanup {
            let warning = NSAlert()
            warning.alertStyle = .warning
            warning.messageText = String(
                localized: "Curfew Dev could not be uninstalled yet.",
                comment: "Blocked uninstall alert title."
            )
            let suffix = String(
                localized: """
                The app and its saved state were kept. Retry from Settings before moving the app \
                to Trash.
                """,
                comment: "Blocked uninstall guidance."
            )
            warning.informativeText = "\(outcome.summary)\n\n\(suffix)"
            warning.runModal()
            return
        }
        let appURL = UninstallCoordinator.appBundleURL(for: .current)
        let summary = NSAlert()
        summary.alertStyle = outcome.allSucceeded ? .informational : .warning
        summary.messageText = outcome.allSucceeded
            ? String(
                localized: "Curfew's local state is cleared.",
                comment: "Uninstall success alert title."
            )
            : String(
                localized: "Uninstall completed with some errors.",
                comment: "Uninstall partial failure alert title."
            )
        let appBundleName = appURL.lastPathComponent
        let dragHint = String(
            localized: "Drag \(appBundleName) from /Applications to the Trash to finish removing the app.",
            comment: "Post-uninstall Finder instruction."
        )
        summary.informativeText = "\(outcome.summary)\n\n\(dragHint)"
        summary.addButton(withTitle: String(
            localized: "Reveal in Finder",
            comment: "Alert button revealing app in Finder."
        ))
        summary.addButton(withTitle: String(localized: "Done", comment: "Alert dismiss button."))

        if summary.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([
                appURL
            ])
        }
    }
}

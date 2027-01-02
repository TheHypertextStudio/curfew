import CurfewKit
import EventKit
import SwiftUI

/// Command line, Chrome and Docket, assistants, widgets and Calendar.
struct SettingsIntegrationsPanel: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var registrationStatus: ClaudeDesktopRegistration.Status

    init(registrationStatus: Binding<ClaudeDesktopRegistration.Status>) {
        _registrationStatus = registrationStatus
    }

    var body: some View {
        SettingsCommandLinePanel()
        if model.featureFlags.mcpServerEnabled {
            mcpConfigPanel
        }
        if model.featureFlags.widgetKitEnabled {
            PlusGate(feature: "Widgets", description: "See your curfew at a glance.") {
                SettingsGroup(
                    "Widgets",
                    footer: "Add Curfew from your Mac's widget gallery or Control Center."
                ) {
                    EmptyView()
                }
            }
        }
        if model.featureFlags.calendarEnabled {
            PlusGate(
                feature: "Calendar",
                description: "See today's events alongside your curfew."
            ) {
                SettingsGroup("Calendar") { calendarAuthRow }
            }
        }
    }

    private var mcpConfigPanel: some View {
        @Bindable var model = model
        return SettingsGroup(
            "AI assistants",
            footer: model.settings.mcpEnabled
                ? "Your journal is stored on this Mac. An assistant you connect can receive "
                + "its contents, so only connect assistants you trust."
                : nil
        ) {
            SettingsToggleRow(
                title: "Allow assistants on this Mac",
                detail: SettingsIntegrationCopy.localAIExplanation,
                identifier: "assistant-enabled",
                isOn: $model.settings.mcpEnabled
            )
            SettingsDetailRow(
                title: "Data access and shutdown requests",
                identifier: "assistant-data-access"
            ) {
                SettingsGroup(footer: SettingsIntegrationCopy.localAIAuthorityDetails) {}
            }
            if model.settings.mcpEnabled {
                SettingsPickerRow(
                    title: "Changes",
                    detail: model.aiConsentPolicy.rationale,
                    selection: $model.aiConsentPolicy,
                    identifier: "assistant-policy"
                ) {
                    ForEach(AIConsentPolicy.allCases, id: \.self) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                .transition(.opacity)
                SettingsClaudeDesktopButton(registrationStatus: $registrationStatus)
                    .transition(.opacity)
                manualSetupRow
                    .transition(.opacity)
            }
            if !model.pendingMCPRequests.isEmpty {
                SettingsActionRow(
                    title: "Awaiting approval",
                    detail: model.pendingMCPRequests.count == 1
                        ? "1 request" : "\(model.pendingMCPRequests.count) requests",
                    actionTitle: "Review request…",
                    identifier: "review-ai-request"
                ) {
                    openWindow(id: MainWorkspaceSection.windowID)
                    model.requestWorkspaceNavigation(to: .today)
                }
                .transition(.opacity)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.settings.mcpEnabled
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.pendingMCPRequests.count
        )
    }

    private var manualSetupRow: some View {
        SettingsDetailRow(
            title: "Manual setup",
            detail: "For assistants other than Claude Desktop",
            identifier: "manual-assistant-setup"
        ) {
            SettingsGroup(
                footer: "Paste the configuration into your assistant's MCP settings. "
                    + "It runs the curfew-mcp server inside Curfew."
            ) {
                SettingsActionRow(
                    title: "Assistant configuration",
                    detail: "Add the bundled curfew-mcp server to your assistant's MCP configuration.",
                    actionTitle: "Copy configuration",
                    identifier: "copy-assistant-config",
                    doneTitle: "Copied"
                ) {
                    copyClaudeDesktopConfig()
                }
            }
        }
    }

    @ViewBuilder
    private var calendarAuthRow: some View {
        switch model.calendarMonitor.authorizationStatus {
        case .fullAccess:
            let count = model.calendarMonitor.todayEvents.count
            SettingsActionRow(
                title: "Today's events",
                detail: String(
                    localized: "\(count) event(s)",
                    comment: "Count of today's calendar events."
                ),
                actionTitle: nil
            )
        case .notDetermined:
            SettingsActionRow(
                title: "Calendar access",
                detail: "Curfew reads today's events to show them beside your curfew.",
                actionTitle: "Allow calendar access…"
            ) {
                if !model.isDemoSession {
                    model.calendarMonitor.requestAccessAndSync()
                }
            }
        default:
            SettingsActionRow(
                title: "Calendar access",
                detail: "Curfew needs full Calendar access to read events.",
                tone: .warning,
                actionTitle: "Open Calendar settings"
            ) {
                if !model.isDemoSession,
                   let url = URL(
                       string: "x-apple.systempreferences:com.apple.preference.security"
                           + "?Privacy_Calendars"
                   ) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private func copyClaudeDesktopConfig() {
        let path = Bundle.main.bundlePath + "/Contents/Resources/curfew-mcp"
        let object: [String: Any] = ["mcpServers": [ClaudeDesktopRegistration.serverKey: [
            "command": path, "args": [String]()
        ]]]
        guard let data = try? JSONSerialization.data(
                  withJSONObject: object,
                  options: .prettyPrinted
              ),
              let config = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(config, forType: .string)
    }
}

/// Legacy CloudKit devices and sync status, shown until account enrollment.
struct SettingsCloudSyncDevicesPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        SettingsDevicesPanel()
        PlusGate(feature: "iCloud sync", description: "Sync your schedule across your Macs.") {
            SettingsGroup("iCloud sync") { syncStatusRow }
        }
    }

    @ViewBuilder
    private var syncStatusRow: some View {
        switch model.cloudKitSyncEngine.syncStatus {
        case .idle:
            SettingsActionRow(title: "iCloud sync", detail: "Ready to sync", actionTitle: nil)
        case .syncing:
            SettingsActionRow(title: "iCloud sync", detail: "Syncing…", actionTitle: nil)
        case .synced(let date):
            SettingsActionRow(
                title: "iCloud sync",
                detail: "Last synced \(date.formatted(.relative(presentation: .named)))",
                actionTitle: nil
            )
        case .failed(let message):
            SettingsActionRow(
                title: "Couldn't sync your schedule.",
                detail: message,
                tone: .warning,
                actionTitle: nil
            )
        case .unavailable:
            SettingsActionRow(
                title: "iCloud sync",
                detail: "Sign in to iCloud in System Settings to sync your schedule.",
                actionTitle: nil
            )
        }
    }
}

/// Embeds `LicenseView` with the shared app model environment.
struct SettingsLicensePanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        LicenseView().environment(model)
    }
}

import CurfewKit
import SwiftUI

nonisolated enum TaskBrowserPanelCopy {
    static let connectAction = String(
        localized: "Connect Docket",
        comment: "Button connecting Docket integration."
    )
    static let breakAction = String(
        localized: "Take 15-minute break",
        comment: "Button starting a Chrome break."
    )
    static let mappingAction = String(
        localized: "Add destination",
        comment: "Button adding a destination rule."
    )
    static let selectorKinds = [
        String(localized: "Task", comment: "Docket selector kind."),
        String(localized: "Project", comment: "Docket selector kind."),
        String(localized: "Label", comment: "Docket selector kind.")
    ]
    static let scopeKinds = [
        String(localized: "Origin", comment: "Web scope kind."),
        String(localized: "Path prefix", comment: "Web scope kind.")
    ]

    static func availabilityMessage(for flavor: CurfewFlavor) -> String? {
        flavor == .development
            ? String(
                localized: "Docket isn't available in this build.",
                comment: "Notice when Docket integration is unavailable."
            )
            : nil
    }
}

/// Docket as a source of work blocks: one row on the Work blocks page whose
/// detail sheet holds the connection, its health, and the Chrome break.
struct DocketSourceRow: View {
    @Environment(CurfewAppModel.self) private var model
    let controller: TaskBrowserEnforcementController

    var body: some View {
        if let unavailable = TaskBrowserPanelCopy.availabilityMessage(for: .current),
           !model.isDemoSession {
            SettingsActionRow(title: "Docket", detail: unavailable, actionTitle: nil)
        } else {
            SettingsDetailRow(
                title: "Docket",
                detail: controller.errorMessage ?? controller.viewModel.connectionSummary,
                tone: controller.errorMessage == nil && controller.viewModel.connectionIsHealthy
                    ? .secondary : .warning,
                identifier: "work-block-source-docket"
            ) {
                DocketDetail(controller: controller)
                    .environment(model)
            }
            .task {
                if CurfewFlavor.current != .development || model.isDemoSession {
                    controller.refresh()
                }
            }
        }
    }
}

/// The Docket detail sheet: the connection, then what Curfew sees of Docket and
/// Chrome, then the Chrome break and, with developer detail, raw rules.
private struct DocketDetail: View {
    let controller: TaskBrowserEnforcementController

    var body: some View {
        SettingsGroup(
            "Connection",
            footer: "A task you start in Docket starts a work block with the profile named "
                + "in the task. Finishing the task ends the block."
        ) {
            SettingsActionRow(
                title: "Docket",
                detail: controller.errorMessage ?? controller.viewModel.connectionSummary,
                tone: controller.errorMessage == nil && controller.viewModel.connectionIsHealthy
                    ? .secondary : .warning,
                actionTitle: controller.viewModel.docketAuthorization.isHealthy
                    ? "Disconnect" : TaskBrowserPanelCopy.connectAction,
                identifier: "task-browser-connect-button"
            ) {
                Task {
                    if controller.viewModel.docketAuthorization.isHealthy {
                        try? await controller.disconnect()
                    } else {
                        try? await controller.connect()
                    }
                }
            }
        }
        if showsChromeSettings {
            SettingsGroup {
                SettingsActionRow(
                    title: "Chrome break",
                    detail: controller.viewModel.breakEndsAt.map {
                        "Ends at \($0.formatted(date: .omitted, time: .shortened))"
                    } ?? "Chrome opens up for 15 minutes.",
                    actionTitle: TaskBrowserPanelCopy.breakAction,
                    identifier: "task-browser-break-button"
                ) {
                    controller.beginBreak()
                }
                .disabled(!controller.viewModel.canBeginBreak)
            }
            .transition(.opacity)
        }
        SettingsGroup("Status") {
            statusRow("Docket sign-in", status: controller.viewModel.docketAuthorization)
            statusRow("Last answer from Docket", status: controller.viewModel.docketPoll)
            if showsChromeSettings {
                statusRow("Chrome extension", status: controller.viewModel.extensionHeartbeat)
                statusRow("Chrome connection", status: controller.viewModel.nativeHost)
                statusRow("Website limits", status: controller.viewModel.enforcementReadiness)
            }
        }
        if SettingsDeveloperDetail.isVisible {
            DocketDestinationRules(controller: controller)
                .transition(.opacity)
        }
    }

    private var showsChromeSettings: Bool {
        BrowserExtensionListing.showsChromeSettings(
            setupIsComplete: controller.settings.setupIsComplete
        )
    }

    private func statusRow(_ title: String, status: TaskBrowserIntegrationStatus) -> some View {
        SettingsRow(title: title) {
            Label {
                Text(status.detail)
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(status.isHealthy ? CurfewTheme.ink : CurfewTheme.mutedInk)
            } icon: {
                Image(
                    systemName: status.isHealthy
                        ? "checkmark.circle.fill" : "exclamationmark.circle"
                )
                .foregroundStyle(status.isHealthy ? CurfewTheme.accent : CurfewTheme.warning)
            }
        }
    }
}

/// "Chrome websites" under "While a block runs": the switch, held on with a
/// lock until the running block ends. Until the extension connects, the row
/// offers to add it instead.
struct ChromeWebsitesRow: View {
    let controller: TaskBrowserEnforcementController
    /// When the running block ends, or `nil` for a block that lasts until its
    /// task is done.
    let lockedUntil: Date?

    var body: some View {
        if !controller.settings.setupIsComplete, let listing = BrowserExtensionListing.url {
            SettingsActionRow(
                title: "Chrome websites",
                detail: "Add the Curfew Browser extension to limit websites in Chrome.",
                actionTitle: "Add to Chrome\u{2026}",
                identifier: "add-browser-extension"
            ) {
                BrowserExtensionListing.open(listing)
            }
        } else {
            toggle
        }
    }

    private var toggle: some View {
        SettingsToggleRow(
            title: "Chrome websites",
            detail: detail,
            tone: controller.viewModel.isLockedByWorkBlock ? .locked : .secondary,
            identifier: "task-browser-enforcement-toggle",
            isOn: Binding(
                get: { controller.viewModel.enforcementEnabled },
                set: { _ = controller.setEnforcementEnabled($0) }
            )
        )
        .disabled(!controller.viewModel.canToggleEnforcement)
    }

    private var detail: String {
        if controller.viewModel.isLockedByWorkBlock {
            return lockedUntil.map {
                "Locked until \($0.formatted(date: .omitted, time: .shortened))"
            } ?? "Locked until the task is done"
        }
        if !controller.viewModel.canToggleEnforcement {
            return "Add the Curfew Browser extension to Chrome first."
        }
        return "Chrome opens only the profile's websites. Other Chrome profiles stay closed."
    }
}

/// The ID-based destination editor is a diagnostic tool: it needs raw
/// Docket identifiers, so it only appears with developer detail.
private struct DocketDestinationRules: View {
    let controller: TaskBrowserEnforcementController
    @State private var selectorKind = SelectorKind.task
    @State private var selectorID = ""
    @State private var destination = ""
    @State private var scopeKind = BrowserDestinationScope.Kind.origin

    var body: some View {
        SettingsGroup(
            "Destination rules",
            footer: "Allow a website or URL path for a Docket task, project, or label."
        ) {
            ForEach(controller.settings.mappings) { mapping in
                mappingRow(mapping)
            }
            mappingControls
        }
    }

    private var mappingControls: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            HStack(spacing: CurfewSpacing.small) {
                Picker("Selector", selection: $selectorKind) {
                    ForEach(SelectorKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .frame(width: 130)

                TextField("Selector ID", text: $selectorID)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("task-browser-selector-id")
            }

            HStack(spacing: CurfewSpacing.small) {
                Picker("Scope", selection: $scopeKind) {
                    Text("Origin").tag(BrowserDestinationScope.Kind.origin)
                    Text("Path prefix").tag(BrowserDestinationScope.Kind.pathPrefix)
                }
                .frame(width: 130)

                TextField("https://example.com or https://example.com/path", text: $destination)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("task-browser-destination")

                Button(TaskBrowserPanelCopy.mappingAction) {
                    addMapping()
                }
                .buttonStyle(CurfewSecondaryButtonStyle())
                .disabled(selectorID.isEmpty || destination.isEmpty)
                .accessibilityIdentifier("task-browser-add-mapping")
            }
        }
    }

    private func mappingRow(_ mapping: WorkDestinationMapping) -> some View {
        HStack(spacing: CurfewSpacing.small) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mapping.hostLabel)
                    .font(CurfewTypography.bodyEmphasis(13))
                Text(mapping.detailLabel)
                    .font(CurfewTypography.body(12))
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            Spacer()
            Button("Remove", systemImage: "trash") {
                controller.removeMapping(id: mapping.id)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(mapping.hostLabel)")
        }
    }

    private func addMapping() {
        do {
            _ = try controller.addMapping(
                selector: selectorKind.selector(id: selectorID),
                destination: destination,
                scopeKind: scopeKind
            )
            selectorID = ""
            destination = ""
        } catch {
            return
        }
    }
}

private enum SelectorKind: String, CaseIterable, Identifiable {
    case task
    case project
    case label

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .task: "Task"
        case .project: "Project"
        case .label: "Label"
        }
    }

    func selector(id: String) -> WorkDestinationSelector {
        switch self {
        case .task: .task(id)
        case .project: .project(id)
        case .label: .label(id)
        }
    }
}

private extension WorkDestinationMapping {
    var hostLabel: String {
        URL(string: scope.origin)?.host ?? scope.origin
    }

    var detailLabel: String {
        let selectorLabel = switch selector {
        case .task(let id): "Task \(id)"
        case .project(let id): "Project \(id)"
        case .label(let id): "Label \(id)"
        }
        let scopeLabel = scope.path.map { scope.origin + $0 } ?? scope.origin
        return "\(selectorLabel) · \(scopeLabel)"
    }
}

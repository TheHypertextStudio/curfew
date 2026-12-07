import CurfewKit
import SwiftUI

/// Settings keeps each category on its own page while preserving shared account state.
struct SettingsView: View {
    /// Live app state shared across panels.
    @Environment(CurfewAppModel.self) private var model
    @State private var registrationStatus = ClaudeDesktopRegistration.currentStatus()
    @State private var shutdownPermission: ShutdownAutomationPermission.Result?
    private let initialSection: SettingsSection?
    private let expandedDetails: Bool
    private let initialShowsBrowserIntegration: Bool

    /// Retain navigation while the Settings window remains open.
    @State private var selection: SettingsSection = .enforcement
    @State private var accountRecoveryKey = ""
    @State private var recoveryKeyExportMessage = ""
    private let accountEnrollment: AccountEnrollmentController

    @MainActor
    init(
        initialSection: SettingsSection? = nil,
        expandedDetails: Bool = false,
        accountEnrollment: AccountEnrollmentController? = nil
    ) {
        self.initialSection = initialSection
        self.expandedDetails = expandedDetails
        self.accountEnrollment = accountEnrollment
            ?? AccountEnrollmentController.settingsController()
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            let showsBrowserFixture = environment["CURFEW_DEMO_FIXTURE"] == "1" &&
                environment["CURFEW_DEMO_SCENARIO"] == DemoScenario.settings.rawValue
            _selection =
                State(initialValue: initialSection ??
                    (showsBrowserFixture ? .integrations : .enforcement))
            self.initialShowsBrowserIntegration = showsBrowserFixture
        #else
            _selection = State(initialValue: initialSection ?? .enforcement)
            self.initialShowsBrowserIntegration = false
        #endif
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(selection.title)
                        .accessibilityIdentifier("settings-page-title")
                        .font(CurfewTypography.title(26))
                        .accessibilityAddTraits(.isHeader)
                    if selection == .general {
                        Spacer()
                        Button {
                            model.showGettingStarted()
                        } label: {
                            if model.settings.hasCompletedInitialSetup {
                                Text("Review setup…")
                            } else {
                                Text("Continue setup…")
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 4)
                Form {
                    page
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .id(selection)
                .accessibilityIdentifier("settings-page-\(selection.id)")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CurfewTheme.canvas)
        }
        .tint(CurfewTheme.accent)
        .background(CurfewTheme.canvas)
        .background {
            SettingsWindowReader { window in
                accountEnrollment.presentationWindow = window
            }
        }
        .onAppear {
            refreshSystemState()
            selection = initialSection ?? model.settingsDestination
            #if DEBUG
                if initialSection == nil, model.isDemoSession,
                   DemoReviewState.current == .normal,
                   ProcessInfo.processInfo.environment["CURFEW_DEMO_SCENARIO"] == "settings" {
                    selection = .integrations
                }
                if model.isDemoSession {
                    registrationStatus = DemoReviewState
                        .current == .claudeConfigured ? .alreadyRegistered : .claudeNotInstalled
                }
                if model.isDemoSession,
                   let raw = ProcessInfo.processInfo.environment["CURFEW_DEMO_SETTINGS_SECTION"],
                   let section = SettingsSection(rawValue: raw) {
                    selection = section
                }
            #endif
        }
        .onChange(of: selection) { _, section in
            model.settingsDestination = section
        }
        .onChange(of: model.settingsDestination) { _, destination in selection = destination }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(CurfewAppModel.privilegedHeartbeatInterval))
                guard !Task.isCancelled else { break }
                refreshSystemState()
            }
        }
        .onReceive(NotificationCenter.default
            .publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                refreshSystemState()
        }
    }

    /// Refresh out-of-process changes on return, without overwriting demo state.
    private func refreshSystemState() {
        #if DEBUG
            if ProcessInfo.processInfo.environment["CURFEW_DEMO_FIXTURE"] == "1" {
                return
            }
        #endif
        model.refreshAccessibilityTrust()
        model.privilegedHelperManager.refreshStatus()
        if model.featureFlags.privilegedHelperEnabled {
            Task { await model.privilegedHelperManager.reconcileDaemonStatus() }
        }
        registrationStatus = ClaudeDesktopRegistration.currentStatus()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings")
                .font(CurfewTypography.title(18))
                .padding(.horizontal, 24)
                .padding(.top, 20)
            List(selection: Binding<SettingsSection?>(
                get: { selection },
                set: {
                    if let section = $0 {
                        selection = section
                    }
                }
            )) {
                ForEach(SettingsSection.sidebarGroups, id: \.self) { group in
                    Section {
                        navigationGroup(group)
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .frame(width: 204)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(CurfewTheme.canvasStrong)
    }

    private func navigationGroup(_ sections: [SettingsSection]) -> some View {
        ForEach(sections) { section in
            Label(section.title, systemImage: section.icon)
                .font(CurfewTypography.bodyEmphasis(13))
                .tag(section)
                .accessibilityIdentifier("settings-category-\(section.id)")
        }
    }

    @ViewBuilder
    private var page: some View {
        switch selection {
        case .general:
            SettingsEnforcementHealthPanel()
            SettingsCurfewHelperPanel(
                model: model,
                restart: model.backgroundServiceManager,
                runtimePersistenceError: model.runtimePersistenceError
            )
            SettingsSetupPanel()
        case .enforcement:
            SettingsExtensionsPanel()
            SettingsWarningPanel(expandedDetails: expandedDetails)
            SettingsFullScreenLockoutPanel()
        case .restScreen:
            RestScreenSettingsView()
        case .sunrise: SunriseSettingsView()
        case .presence:
            SettingsPresencePanel(expandedDetails: expandedDetails)
        case .shutdown:
            SettingsShutdownPanel(shutdownPermission: $shutdownPermission)
        case .protectedWork:
            SettingsProtectedWorkPanel(expandedDetails: expandedDetails)
        case .account:
            SettingsSyncPanel(
                accountEnrollment: accountEnrollment, selection: $selection,
                accountRecoveryKey: $accountRecoveryKey,
                recoveryKeyExportMessage: $recoveryKeyExportMessage
            )
            if model.featureFlags.cloudSyncEnabled, !model.settings.accountSync.isEnrolled {
                SettingsCloudSyncDevicesPanel()
            }
        case .integrations:
            SettingsIntegrationsPanel(
                registrationStatus: $registrationStatus,
                expandedDetails: expandedDetails,
                showsBrowserIntegration: initialShowsBrowserIntegration
            )
        case .advanced:
            SettingsAdvancedPanel()
            SettingsUninstallPanel()
        case .about:
            SettingsAboutPanel()
        }
    }
}

final class SettingsWindowReaderView: NSView {
    var resolve: @MainActor (NSWindow?) -> Void

    init(resolve: @escaping @MainActor (NSWindow?) -> Void) {
        self.resolve = resolve
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resolve(window)
    }
}

private struct SettingsWindowReader: NSViewRepresentable {
    let resolve: @MainActor (NSWindow?) -> Void

    func makeNSView(context _: Context) -> SettingsWindowReaderView {
        SettingsWindowReaderView(resolve: resolve)
    }

    func updateNSView(_ view: SettingsWindowReaderView, context _: Context) {
        view.resolve = resolve
        resolve(view.window)
    }
}

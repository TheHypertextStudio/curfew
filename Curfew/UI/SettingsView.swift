import CurfewKit
import SwiftUI

/// Settings keeps each category on its own page while preserving shared account state.
struct SettingsView: View {
    /// Live app state shared across panels.
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var registrationStatus = ClaudeDesktopRegistration.currentStatus()
    @State private var shutdownPermission: ShutdownAutomationPermission.Result?
    private let initialSection: SettingsSection?

    /// Retain navigation while the Settings window remains open.
    @State private var selection: SettingsSection = .enforcement
    @State private var accountRecoveryKey = ""
    @State private var recoveryKeyExportMessage = ""
    private let accountEnrollment: AccountEnrollmentController

    @MainActor
    init(
        initialSection: SettingsSection? = nil,
        accountEnrollment: AccountEnrollmentController? = nil
    ) {
        self.initialSection = initialSection
        self.accountEnrollment = accountEnrollment
            ?? AccountEnrollmentController.settingsController()
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            let showsBrowserFixture = environment["CURFEW_DEMO_FIXTURE"] == "1" &&
                environment["CURFEW_DEMO_SCENARIO"] == DemoScenario.settings.rawValue
            _selection =
                State(
                    initialValue: initialSection ??
                        (showsBrowserFixture ? .workBlocks : .enforcement)
                )
        #else
            _selection = State(initialValue: initialSection ?? .enforcement)
        #endif
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                Text(selection.title)
                    .accessibilityIdentifier("settings-page-title")
                    .font(CurfewTypography.title(26))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, CurfewSpacing.xLarge)
                    .padding(.top, CurfewSpacing.xSmall)
                    .padding(.bottom, CurfewSpacing.xSmall)
                ZStack {
                    Form {
                        page
                    }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                    .id(selection)
                    .transition(.opacity)
                    .accessibilityIdentifier("settings-page-\(selection.id)")
                }
                .animation(
                    CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
                    value: selection
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(CurfewTheme.canvas)
        }
        .navigationSplitViewStyle(.balanced)
        // One title, the page's own. The window keeps its name for the Window
        // menu and Mission Control, but the bar does not draw it across the
        // sidebar.
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .tint(CurfewTheme.accent)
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
                await refreshSystemStateAsync()
            }
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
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
        if selection == .integrations {
            registrationStatus = ClaudeDesktopRegistration.currentStatus()
        }
        if model.featureFlags.privilegedHelperEnabled {
            Task { await model.privilegedHelperManager.reconcileDaemonStatus() }
        }
    }

    private func refreshSystemStateAsync() async {
        #if DEBUG
            if ProcessInfo.processInfo.environment["CURFEW_DEMO_FIXTURE"] == "1" {
                return
            }
        #endif
        model.refreshAccessibilityTrust()
        model.privilegedHelperManager.refreshStatus()
        if selection == .integrations {
            registrationStatus = ClaudeDesktopRegistration.currentStatus()
        }
        if model.featureFlags.privilegedHelperEnabled {
            await model.privilegedHelperManager.reconcileDaemonStatus()
        }
    }

    static let sidebarWidth: CGFloat = 232

    private var sidebar: some View {
        List(selection: Binding<SettingsSection?>(
            get: { selection },
            set: {
                if let section = $0 {
                    selection = section
                }
            }
        )) {
            ForEach(SettingsSection.sidebarGroups(for: model.featureFlags), id: \.self) { group in
                if let title = group.title {
                    Section(title) { navigationGroup(group.sections) }
                } else {
                    Section { navigationGroup(group.sections) }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        // The same opaque sidebar the main window uses off Today; a style
        // background already runs under the toolbar.
        .background(CurfewTheme.canvasStrong)
        // System Settings keeps its sidebar near 230 pt. The Settings scene
        // ignores an ideal width it is free to shrink, so the width is fixed:
        // every title fits, and none is ever truncated.
        .navigationSplitViewColumnWidth(Self.sidebarWidth)
        .frame(minWidth: Self.sidebarWidth)
        // Settings has too few pages to be worth hiding the list; the toggle
        // only works when applied to the sidebar column itself.
        .toolbar(removing: .sidebarToggle)
    }

    private func navigationGroup(_ sections: [SettingsSection]) -> some View {
        ForEach(sections) { section in
            Label {
                Text(section.title)
                    .sundownFont(.body, size: 13)
                    .lineLimit(1)
            } icon: {
                SettingsTile(systemImage: section.icon, tint: section.tileTint, size: 20)
            }
            .tag(section)
            .accessibilityIdentifier("settings-category-\(section.id)")
        }
    }

    /// Protection lists what needs the person first, with the most urgent
    /// fix as the page's one primary button.
    @ViewBuilder
    private var protectionPage: some View {
        let protection = ProtectionPage(.init(
            setupFinished: model.settings.hasCompletedInitialSetup,
            helper: helperStatus.tone,
            helperHasAction: helperStatus.action != nil,
            shortcuts: SettingsEnforcementHealthPanel.shortcuts(model.presentedEnforcementHealth)
        ))
        ProtectionVerdictCard(
            verdict: protection.verdict,
            reviewSetup: protection.offersReview ? { model.showGettingStarted() } : nil
        )
        ForEach(protection.order, id: \.self) { item in
            switch item {
            case .setup:
                SettingsSetupPanel(prominent: protection.prominent == .setup)
            case .helper:
                SettingsCurfewHelperPanel(
                    model: model,
                    restart: model.backgroundServiceManager,
                    runtimePersistenceError: model.runtimePersistenceError,
                    prominent: protection.prominent == .helper
                )
            case .shortcuts:
                SettingsEnforcementHealthPanel(prominent: protection.prominent == .shortcuts)
            }
        }
    }

    private var helperStatus: CurfewHelperStatus {
        CurfewHelperStatus(model: model, restart: model.backgroundServiceManager)
    }

    @ViewBuilder
    private var page: some View {
        switch selection {
        case .general:
            protectionPage
        case .enforcement:
            SettingsExtensionsPanel()
            SettingsWarningPanel()
            SettingsFullScreenLockoutPanel()
        case .restScreen:
            RestScreenSettingsView()
        case .sunrise: SunriseSettingsView()
        case .commitments:
            CommitmentSettingsPanel()
        case .presence:
            SettingsPresencePanel()
        case .shutdown:
            SettingsShutdownPanel(shutdownPermission: $shutdownPermission)
        case .protectedWork:
            SettingsProtectedWorkPanel()
        case .workBlocks:
            SettingsWorkBlocksPanel()
        case .account:
            SettingsSyncPanel(
                accountEnrollment: accountEnrollment, selection: $selection,
                accountRecoveryKey: $accountRecoveryKey,
                recoveryKeyExportMessage: $recoveryKeyExportMessage
            )
            if model.featureFlags.cloudSyncEnabled, !model.settings.accountSync.isEnrolled {
                SettingsCloudSyncDevicesPanel()
                    .transition(.opacity)
            }
        case .integrations:
            SettingsIntegrationsPanel(registrationStatus: $registrationStatus)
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

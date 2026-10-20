import SwiftUI

/// Settings keeps each category on its own page while preserving shared account state.
struct SettingsView: View {
    /// Live app state shared across panels.
    @EnvironmentObject var model: CurfewAppModel

    /// Retain navigation while the Settings window remains open.
    @State var selection: SettingsSection = .enforcement
    @StateObject var accountEnrollment = AccountEnrollmentController()
    @State var accountRecoveryKey = ""
    @State var showsBrowserIntegration = false
    @State var showsOtherIntegrations = false
    @State var showsAIPermissions = false
    @State var showsWarningTimes = false
    @State var showsPresencePrivacy = false
    @State var showsDeferringCommands = false
    @State var showsProtectedProcesses = false

    init(initialSection: SettingsSection? = nil, expandedDetails: Bool = false) {
        _showsAIPermissions = State(initialValue: expandedDetails)
        _showsWarningTimes = State(initialValue: expandedDetails)
        _showsPresencePrivacy = State(initialValue: expandedDetails)
        _showsDeferringCommands = State(initialValue: expandedDetails)
        _showsProtectedProcesses = State(initialValue: expandedDetails)
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            let showsBrowserFixture = environment["CURFEW_DEMO_FIXTURE"] == "1" &&
                environment["CURFEW_DEMO_SCENARIO"] == DemoScenario.settings.rawValue
            _selection =
                State(initialValue: initialSection ??
                    (showsBrowserFixture ? .integrations : .enforcement))
            _showsBrowserIntegration = State(initialValue: showsBrowserFixture)
        #else
            _selection = State(initialValue: initialSection ?? .enforcement)
        #endif
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: CurfewSpacing.large) {
                    Text(selection.title)
                        .font(CurfewTypography.title(26))
                        .accessibilityAddTraits(.isHeader)
                    page
                }
                .padding(24)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .id(selection)
            .accessibilityIdentifier("settings-page-\(selection.id)")
        }
        .tint(CurfewTheme.accent)
        .foregroundStyle(CurfewTheme.ink)
        .background(CurfewTheme.canvas)
        .background {
            SettingsWindowReader { window in
                accountEnrollment.presentationWindow = window
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Settings")
                .font(CurfewTypography.title(18))
                .padding(.horizontal, 12)
                .padding(.top, 8)
            navigationGroup([.enforcement, .presence, .shutdown, .protectedWork])
            navigationGroup([.account, .integrations])
            navigationGroup([.advanced, .about])
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 180)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(CurfewTheme.surfaceMuted.opacity(0.65))
    }

    private func navigationGroup(_ sections: [SettingsSection]) -> some View {
        VStack(spacing: 4) {
            ForEach(sections) { section in
                Button {
                    selection = section
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: section.icon)
                            .frame(width: 18)
                            .foregroundStyle(selection == section
                                ? CurfewTheme.accent : CurfewTheme.mutedInk)
                        Text(section.title)
                            .font(CurfewTypography.bodyEmphasis(13))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                    .background {
                        if selection == section {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(CurfewTheme.accent.opacity(0.12))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-category-\(section.id)")
                .accessibilityAddTraits(selection == section ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch selection {
        case .enforcement:
            enforcementHealthPanel
            extensionsPanel
            warningPanel
        case .presence:
            presencePanel
        case .shutdown:
            shutdownPanel
        case .protectedWork:
            protectedWorkPanel
        case .account:
            coordinatorSyncPanel
            if model.featureFlags.cloudSyncEnabled {
                devicesPanel
            }
        case .integrations:
            integrationsPanel
        case .advanced:
            advancedPanel
            uninstallPanel
        case .about:
            aboutPanel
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

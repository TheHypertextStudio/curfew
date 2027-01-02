@testable import Curfew
import Foundation
import Testing

struct PresentationStateTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test("Off describes the local schedule without promising the Mac cannot lock")
    func offAndRecoveryCopy() throws {
        let today = try source("Curfew/UI/Destinations/TodayView.swift")
        #expect(!today.contains("Your Mac won't lock tonight"))
        let removal = try source("Curfew/UI/Settings/SettingsUninstallPanel.swift")
        #expect(!removal.contains("Curfew could not remove its privileged helper."))
        let account = try source("Curfew/UI/Settings/SettingsSyncPanel.swift")
        #expect(account.contains("\"Get Curfew\""))
        #expect(account.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            .contains(
                "CurfewServiceEndpoints.production.accountPortal.deletingLastPathComponent()"
            ))
    }

    @Test("Remote readiness requires an authenticated helper, not only a heartbeat file")
    func remoteReadiness() throws {
        let helper = try source("Curfew/App/Infrastructure/PrivilegedHelperManager.swift")
        #expect(helper.contains("guard isDaemonResponding, connectionState == .ready"))
        let panel = try source("Curfew/UI/Settings/SettingsSyncPanel.swift")
        let settings = try source("Curfew/UI/SettingsView.swift")
        #expect(settings.contains("await model.privilegedHelperManager.reconcileDaemonStatus()"))
        #expect(!panel.contains("Install Privileged Helper"))
        let onboarding = try source("Curfew/UI/Settings/SettingsAccountOnboardingViews.swift")
        #expect(!onboarding.contains("Install Privileged Helper"))
        #expect(panel.contains("SMAppService.openSystemSettingsLoginItems()"))
    }

    @Test("Account errors never claim local protection is active without its state")
    func accountStatusCopy() throws {
        let copy = try source("Curfew/UI/AccountConnectionPresentation.swift")
        #expect(!copy.contains("still protected"))
        #expect(!copy.contains("Local protection continues"))
        #expect(!copy.contains("this Curfew build"))
        #expect(!copy.contains("Check its helper"))
    }

    @Test("State review rejects windows that run off the display")
    func uncroppedCapture() throws {
        let capture = try source("CurfewUITests/StateReviewTests.swift")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        #expect(capture.contains("screenshot.image.size.width / element.frame.width"))
        #expect(capture.contains("screenshot.image.size.height / element.frame.height"))
        #expect(capture.contains("XCTAssertEqual( horizontalScale, verticalScale"))
    }

    @Test("Contradictory states have isolated fixtures for remote review")
    func stateFixtures() throws {
        let fixtures = try source("Curfew/App/Model/CurfewAppModel+DemoReview.swift")
        for state in [
            "todayOffLocked",
            "setupReview",
            "assistantMalformed",
            "accountOffline",
            "accountSignInRequired",
            "accountHelperUnavailable",
            "accountUpdateFailed",
            "accountHelperHidden"
        ] {
            #expect(fixtures.contains(state))
        }
    }

    @Test("AI consent reads the live allowance and captures exhaustion separately")
    func aiExtensionAllowance() throws {
        let content = try source("Curfew/ContentView.swift")
        #expect(content.contains("model.consentPresentation(for: request)"))
        let consent = try source("Curfew/App/Model/CurfewAppModel+MCP.swift")
        #expect(consent.contains("extensionsRemaining: extensionsRemaining"))
        let fixture = try source("Curfew/App/Model/CurfewAppModel+DemoReview.swift")
        #expect(fixture.contains("case .assistantExhausted:"))
        let capture = try source("CurfewUITests/StateReviewTests+Consistency.swift")
        #expect(capture.contains("No extensions left this week."))
        #expect(capture.contains("testConsistencyExhaustedRequest"))
    }

    @Test("Unavailable shutdown explains the supported version without build jargon")
    func shutdownCopy() throws {
        let copy = try source("Curfew/UI/SystemSurfaceModels.swift")
        #expect(copy.contains("Install Curfew from the official website"))
        #expect(!copy.contains("unavailable in this build"))
        #expect(!copy.contains("signed release"))
    }

    @Test("Account sync enrollment hides the stopped legacy iCloud service")
    func canonicalSync() throws {
        let panel = try source("Curfew/UI/SettingsView.swift")
        #expect(panel
            .contains(
                "model.featureFlags.cloudSyncEnabled, !model.settings.accountSync.isEnrolled"
            ))
    }

    @Test("Long assistant explanations remain scrollable with decision buttons available")
    func consentLayout() throws {
        let sheet = try source("Curfew/UI/MCPConsentSheet.swift")
        #expect(sheet.contains("ScrollView"))
        #expect(sheet
            .contains("presentation.canApprove ? \"Allow this change?\" : \"Request unavailable\""))
    }

    @Test("Browser settings explain readiness without exposing diagnostic rows by default")
    func browserCopy() throws {
        let panel = try source("Curfew/UI/Settings/SettingsTaskBrowserEnforcementPanel.swift")
        #expect(panel.contains("private struct DocketDetail"))
        #expect(panel.contains("controller.viewModel.connectionSummary"))
        #expect(!panel.contains("retained active work session"))
    }

    @Test("Completed setup review does not depend on a stale walkthrough cursor")
    func setupReviewContent() throws {
        let setup = try source("Curfew/UI/GettingStartedView.swift")
        #expect(setup.contains("model.loadSetupFlow()"))
    }

    @Test("Finish Setup opens the walkthrough instead of arming defaults")
    func setupAction() throws {
        let today = try source("Curfew/UI/Destinations/TodayView.swift")
        #expect(today.contains("model.showGettingStarted()"))
        #expect(!today.contains("model.completeInitialSetup()"))
    }

    @Test("Returning setup review dismisses without changing protection")
    func returningSetup() throws {
        let setup = try source("Curfew/UI/GettingStartedView+Screens.swift")
        #expect(setup.contains("flow.isReview"))
        #expect(setup.contains(
            "SetupAction(title: GettingStartedCopy.done) { model.dismissGettingStarted() }"
        ))
    }

    @Test("Authentication failure explains the problem without blaming the user or build")
    func helperFailureCopy() throws {
        let health = EnforcementHealth.degradedHelperUnauthorized
        #expect(health.settingsStatusTitle == "Can't verify Curfew")
        #expect(health.bannerDetail?.contains("official website") == true)
        #expect(health.compactPopoverMessage?.contains("verify Curfew") == true)
        let panel = try source("Curfew/UI/Settings/SettingsCurfewHelperPanel.swift")
        #expect(!panel.contains("This build was rejected"))
        #expect(!panel.contains("reinstall a signed release"))
        #expect(!panel.contains("helper.lastError"))
        let uninstall = try source("Curfew/UI/Settings/SettingsUninstallPanel.swift")
        #expect(!uninstall.contains("privilegedHelperManager.lastError"))
    }

    @Test("Helper errors use plain UI copy instead of internal plumbing terms")
    func privilegedDaemonErrorCopy() {
        let banned = [
            "privileged helper",
            "privileged daemon",
            "heartbeat",
            "code signature",
            "this build",
            "Install or approve it in System Settings"
        ]
        for error in [
            PrivilegedDaemonRPCError.activeLockout,
            .invalidResponse,
            .stale,
            .unauthorized,
            .unavailable
        ] {
            let text = error.errorDescription ?? ""
            #expect(!text.isEmpty)
            for term in banned {
                #expect(
                    !text.localizedCaseInsensitiveContains(term),
                    "Unexpected term '\(term)' in '\(text)'"
                )
            }
        }
        #expect(
            PrivilegedDaemonRPCError.activeLockout.errorDescription ==
                "The Curfew helper can't be removed while this Mac is locked."
        )
    }
}

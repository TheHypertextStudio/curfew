@testable import Curfew
@testable import CurfewKit
import Testing

struct EnforcementHealthTests {
    @Test("Missing Accessibility trust degrades regardless of tap state")
    func untrustedAlwaysDegradesNoAccessibility() {
        for tapExpectedActive in [true, false] {
            for tapIsActive in [true, false] {
                let health = EnforcementHealth.resolve(
                    isAccessibilityTrusted: false,
                    tapExpectedActive: tapExpectedActive,
                    tapIsActive: tapIsActive
                )

                #expect(health == .degradedNoAccessibility)
                #expect(health.isFullyActive == false)
                #expect(health.bannerTitle != nil)
                #expect(health.bannerDetail != nil)
                #expect(health.menuBarBadgeSymbol != nil)
            }
        }
    }

    @Test("Trusted but a downed expected tap reports the keyboard shield is interrupted")
    func trustedWithDownedTapDegradesTapDown() {
        let health = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: true,
            tapIsActive: false
        )

        #expect(health == .degradedTapDown)
        #expect(health.isFullyActive == false)
        #expect(health.bannerTitle != nil)
        #expect(health.bannerDetail != nil)
        #expect(health.menuBarBadgeSymbol != nil)
    }

    @Test("Trusted with a live expected tap is fully active and surfaces no banner")
    func trustedWithLiveTapIsActive() {
        let health = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: true,
            tapIsActive: true
        )

        #expect(health == .active)
        #expect(health.isFullyActive)
        #expect(health.bannerTitle == nil)
        #expect(health.bannerDetail == nil)
        #expect(health.menuBarBadgeSymbol == nil)
    }

    @Test("An idle tap that is not expected to be running is still healthy")
    func trustedWithIdleUnexpectedTapIsActive() {
        let health = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: false,
            tapIsActive: false,
            helperAvailability: .ready
        )

        #expect(health == .active)
        #expect(health.isFullyActive)
        #expect(health.bannerTitle == nil)
        #expect(health.menuBarBadgeSymbol == nil)
    }

    @Test("Privileged helper failures degrade enforcement health")
    func helperFailuresDegradeEnforcementHealth() {
        let expected: [(PrivilegedEnforcementAvailability, EnforcementHealth)] = [
            (.unavailable, .degradedHelperUnavailable),
            (.unauthorized, .degradedHelperUnauthorized),
            (.stale, .degradedHelperStale),
            (.registrationFailed, .degradedHelperRegistration)
        ]

        for (availability, expectedHealth) in expected {
            let health = EnforcementHealth.resolve(
                isAccessibilityTrusted: true,
                tapExpectedActive: false,
                tapIsActive: false,
                helperAvailability: availability
            )

            #expect(health == expectedHealth)
            #expect(health.isFullyActive == false)
            #expect(health.bannerDetail?.contains("Curfew helper") == true)
            #expect(health.offersAccessibilityRemediation == false)
        }
    }

    @Test("A disabled helper feature does not degrade enforcement health")
    func helperNotRequiredIsHealthy() {
        let health = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: false,
            tapIsActive: false,
            helperAvailability: .notRequired
        )

        #expect(health == .active)
    }

    @Test("Degraded banner copy names the missing capability and how to fix it")
    func degradedCopyExplainsRemediation() {
        let noAccessibility = EnforcementHealth.degradedNoAccessibility
        #expect(noAccessibility.bannerTitle == "Keyboard shortcut blocking is unavailable")
        #expect(noAccessibility.bannerDetail?.contains("Accessibility") == true)

        let tapDown = EnforcementHealth.degradedTapDown
        #expect(tapDown.bannerTitle == "Keyboard shortcut blocking was interrupted")
        #expect(tapDown.bannerDetail?.isEmpty == false)
    }

    @Test("Degraded cases share the warning-triangle badge symbol")
    func degradedBadgeUsesWarningTriangle() {
        #expect(
            EnforcementHealth.degradedNoAccessibility.menuBarBadgeSymbol
                == "exclamationmark.triangle.fill"
        )
        #expect(
            EnforcementHealth.degradedTapDown.menuBarBadgeSymbol
                == "exclamationmark.triangle.fill"
        )
    }

    @Test("Compact popover message is nil when active and warns when degraded")
    func compactPopoverMessageTracksHealth() {
        #expect(EnforcementHealth.active.compactPopoverMessage == nil)

        let noAccessibility = EnforcementHealth.degradedNoAccessibility.compactPopoverMessage
        #expect(noAccessibility?.contains("block shortcuts") == true)

        let tapDown = EnforcementHealth.degradedTapDown.compactPopoverMessage
        #expect(tapDown?.isEmpty == false)
    }

    @Test("Settings status title is defined for every case and reads plainly")
    func settingsStatusTitleDefinedForEveryCase() {
        #expect(EnforcementHealth.active
            .settingsStatusTitle == "Keyboard shortcut blocking is available")
        #expect(
            EnforcementHealth.degradedNoAccessibility.settingsStatusTitle
                .contains("Keyboard shortcut blocking is unavailable")
        )
        #expect(EnforcementHealth.degradedTapDown
            .settingsStatusTitle == "Keyboard shortcut blocking was interrupted")
    }

    @Test("Missing device control guidance names current and older macOS settings")
    func accessibilityGuidanceNamesCurrentAndOlderSettings() {
        let detail = EnforcementHealth.degradedNoAccessibility.bannerDetail
        #expect(detail?.contains("Device Control and Data Access") == true)
        #expect(detail?.contains("Accessibility") == true)
    }

    @Test("Only degraded states offer the fix-it affordance")
    func fixItAffordanceOnlyWhenDegraded() {
        #expect(EnforcementHealth.active.offersAccessibilityRemediation == false)
        #expect(EnforcementHealth.degradedNoAccessibility.offersAccessibilityRemediation)
        #expect(EnforcementHealth.degradedTapDown.offersAccessibilityRemediation)
        #expect(EnforcementHealth.degradedSecureInput.offersAccessibilityRemediation == false)
    }

    @Test("Secure Keyboard Entry degrades health during lockout only and keeps priority order")
    func secureInputHealthAndPrecedence() {
        let locked = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: true,
            tapIsActive: true,
            isSecureInputEnabled: true
        )
        #expect(locked == .degradedSecureInput)
        #expect(locked.bannerTitle?.isEmpty == false)
        #expect(locked.bannerDetail?.isEmpty == false)
        #expect(locked.compactPopoverMessage?.isEmpty == false)
        #expect(locked.menuBarBadgeSymbol == "exclamationmark.triangle.fill")
        #expect(!locked.offersAccessibilityRemediation)

        let unlocked = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: false,
            tapIsActive: false,
            isSecureInputEnabled: true
        )
        #expect(unlocked == .active)

        let untrusted = EnforcementHealth.resolve(
            isAccessibilityTrusted: false,
            tapExpectedActive: true,
            tapIsActive: true,
            isSecureInputEnabled: true
        )
        #expect(untrusted == .degradedNoAccessibility)

        let tapDown = EnforcementHealth.resolve(
            isAccessibilityTrusted: true,
            tapExpectedActive: true,
            tapIsActive: false,
            isSecureInputEnabled: true
        )
        #expect(tapDown == .degradedTapDown)
    }

    @Test("Secure Keyboard Entry audit event keeps stable wire token")
    func secureInputAuditEventToken() {
        #expect(AuditEventType.lockoutSecureInputDetected
            .rawValue == "lockout.secure_input_detected")
    }
}

@testable import Curfew
import CurfewKit
import Foundation
import Testing

struct CurfewWidgetConfigurationTests {
    @Test("Palette override matches the app by default and overrides explicitly")
    func paletteResolution() {
        #expect(
            CurfewWidgetPaletteChoice.matchApp.resolvedPalette(appPalette: .coolTwilight)
                == .coolTwilight
        )
        #expect(
            CurfewWidgetPaletteChoice.sundown.resolvedPalette(appPalette: .coolTwilight)
                == .sundown
        )
        #expect(
            CurfewWidgetPaletteChoice.warmAmber.resolvedPalette(appPalette: .sundown)
                == .warmAmber
        )
        #expect(
            CurfewWidgetPaletteChoice.coolTwilight.resolvedPalette(appPalette: .warmAmber)
                == .coolTwilight
        )
        #expect(
            CurfewWidgetPaletteChoice.kyoto.resolvedPalette(appPalette: .sundown) == .kyoto
        )
        #expect(
            CurfewWidgetPaletteChoice.pacificFog.resolvedPalette(appPalette: .sundown)
                == .pacificFog
        )
        #expect(
            CurfewWidgetPaletteChoice.forest.resolvedPalette(appPalette: .sundown) == .forest
        )
        #expect(
            CurfewWidgetPaletteChoice.eclipse.resolvedPalette(appPalette: .sundown) == .eclipse
        )
        #expect(
            CurfewWidgetPaletteChoice.aurora.resolvedPalette(appPalette: .sundown) == .aurora
        )
    }

    @Test("More time button shows only on medium widgets during warning")
    func moreTimeButtonVisibility() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lock = now.addingTimeInterval(15 * 60)
        let unlock = now.addingTimeInterval(8 * 60 * 60)

        let warning = CurfewWidgetPresentation(
            phase: "warning",
            minutesRemaining: 15,
            lockDate: lock,
            unlockDate: unlock,
            date: now
        )
        #expect(warning.showsMoreTimeAction(isMedium: true))
        #expect(!warning.showsMoreTimeAction(isMedium: false))

        let pausedWarning = CurfewWidgetPresentation(
            phase: "warning",
            minutesRemaining: 15,
            lockDate: lock,
            unlockDate: unlock,
            isCountdownPaused: true,
            date: now
        )
        #expect(!pausedWarning.showsMoreTimeAction(isMedium: true))

        for phase in ["working", "locked", "released", "day_off"] {
            let presentation = CurfewWidgetPresentation(
                phase: phase,
                minutesRemaining: 120,
                lockDate: lock,
                unlockDate: unlock,
                date: now
            )
            #expect(!presentation.showsMoreTimeAction(isMedium: true))
            #expect(!presentation.showsMoreTimeAction(isMedium: false))
        }
    }

    @MainActor
    @Test("Widget more-time URL routes to Today without granting an extension")
    func handleIncomingMoreTimeURL() {
        let model = CurfewAppModel.demoModel(backgroundEnforcement: false, locksAtDeadline: false)
        model.requestedWorkspaceSection = .journal
        let grantedBefore = model.extensionMinutesGrantedToday
        let url = CurfewWidgetActionURL.moreTimeURL(for: .current)
        #expect(model.handleIncomingURL(url))
        #expect(model.requestedWorkspaceSection == .today)
        #expect(model.extensionMinutesGrantedToday == grantedBefore)
    }
}

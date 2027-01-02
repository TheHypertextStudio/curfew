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

    @Test("Widget face styles declare Plus gating and compute clamped day progress")
    func faceStylesAndDayProgress() {
        #expect(CurfewWidgetFaceStyle.allCases == [.horizon, .studio, .broadsheet, .orbital])
        #expect(!CurfewWidgetFaceStyle.horizon.requiresPlus)
        #expect(CurfewWidgetFaceStyle.studio.requiresPlus)
        #expect(CurfewWidgetFaceStyle.broadsheet.requiresPlus)
        #expect(CurfewWidgetFaceStyle.orbital.requiresPlus)
        #expect(CurfewWidgetFaceStyle.horizon.effective(isPlusUnlocked: false) == .horizon)
        #expect(CurfewWidgetFaceStyle.studio.effective(isPlusUnlocked: false) == .horizon)
        #expect(CurfewWidgetFaceStyle.broadsheet.effective(isPlusUnlocked: false) == .horizon)
        #expect(CurfewWidgetFaceStyle.orbital.effective(isPlusUnlocked: false) == .horizon)
        #expect(CurfewWidgetFaceStyle.studio.effective(isPlusUnlocked: true) == .studio)
        #expect(CurfewWidgetFaceStyle.broadsheet.effective(isPlusUnlocked: true) == .broadsheet)
        #expect(CurfewWidgetFaceStyle.orbital.effective(isPlusUnlocked: true) == .orbital)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let morning = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 480, lockDate: now, unlockDate: nil,
            dayMinutes: 480, date: now
        )
        #expect(morning.dayProgress == 0)

        let midday = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 240, lockDate: now, unlockDate: nil,
            dayMinutes: 480, date: now
        )
        #expect(abs(midday.dayProgress - 0.5) < 0.001)

        let warning = CurfewWidgetPresentation(
            phase: "warning", minutesRemaining: 12, lockDate: now, unlockDate: nil,
            dayMinutes: 480, date: now
        )
        #expect(warning.dayProgress > 0.95 && warning.dayProgress <= 1)

        let locked = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: now, date: now
        )
        #expect(locked.dayProgress == 1)

        let dayOff = CurfewWidgetPresentation(
            phase: "day_off", minutesRemaining: 0, lockDate: nil, unlockDate: nil, date: now
        )
        #expect(dayOff.dayProgress == 0)
    }

    @Test("Orbital night moon stays arched aloft across the night window")
    func orbitalNightProgress() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lock = now.addingTimeInterval(-3600)
        let unlock = now.addingTimeInterval(3600)
        let missingLock = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: now, date: now
        )
        #expect(missingLock.nightProgress == 0.5)
        let midnight = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: lock, unlockDate: unlock, date: now
        )
        #expect(abs(midnight.nightProgress - 0.5) < 0.001)
        let earlyLock = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: now, unlockDate: unlock, date: now
        )
        #expect(earlyLock.nightProgress == 0.18)
        let lateLock = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: lock, unlockDate: now, date: now
        )
        #expect(lateLock.nightProgress == 0.82)
    }

    private struct PhaseLabelCase {
        let phase: String
        let paused: Bool
        let label: String
    }

    @Test("Alternate widget faces share plain sentence-case phase labels")
    func sharedPhaseLabels() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lock = now.addingTimeInterval(15 * 60)
        let unlock = now.addingTimeInterval(8 * 60 * 60)
        let expected = [
            PhaseLabelCase(phase: "working", paused: false, label: "Working"),
            PhaseLabelCase(phase: "working", paused: true, label: "Paused"),
            PhaseLabelCase(phase: "warning", paused: false, label: "Curfew soon"),
            PhaseLabelCase(phase: "warning", paused: true, label: "Paused"),
            PhaseLabelCase(phase: "locked", paused: false, label: "Locked"),
            PhaseLabelCase(phase: "released", paused: false, label: "Unlocked"),
            PhaseLabelCase(phase: "day_off", paused: false, label: "Day off")
        ]
        for item in expected {
            let presentation = CurfewWidgetPresentation(
                phase: item.phase,
                minutesRemaining: 15,
                lockDate: lock,
                unlockDate: unlock,
                isCountdownPaused: item.paused,
                date: now
            )
            #expect(presentation.phaseLabel == item.label)
            for banned in ["WORKING", "SOON", "OPEN", "Sunday", "Evening", "Closed"] {
                #expect(presentation.phaseLabel != banned)
            }
        }
    }
}

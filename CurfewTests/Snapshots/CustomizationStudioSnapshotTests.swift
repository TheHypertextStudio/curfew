#if DEBUG
    import AppKit
    @testable import Curfew
    import CurfewAtmosphere
    import CurfewKit
    import SwiftUI
    import XCTest

    /// Renders the minimal resting Lockout screen, the override composer with
    /// unlock time in its header, and all four trays of the in-place Liquid
    /// Glass customization studio (`Sky`, `Layout`, `Type`, `Voice`) to
    /// `build/screenshots/curfew-*.png`.
    extension DestinationSnapshotTests {
        private static let studioCalendar = Calendar.current

        private static func studioTime(
            _ hour: Int, _ minute: Int, nextDay: Bool = false
        ) -> Date {
            let base = studioCalendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
            let day = nextDay
                ? studioCalendar.date(byAdding: .day, value: 1, to: base)! : base
            return studioCalendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }

        func testRenderCustomizationStudio() throws {
            let directory = try Self.snapshotsDirectory()
            try renderMinimalLockSnapshots(to: directory)
            try renderStudioState(
                scene: .today, tray: .sky, palette: .sundown,
                named: "studio-today-sky", to: directory
            )
            try renderStudioState(
                scene: .lock, tray: .layout, palette: .sundown, layout: .cornerAnchor,
                named: "studio-lock-layout", to: directory
            )
            try renderStudioState(
                scene: .lock, tray: .type, palette: .warmAmber, clockStyle: .serif,
                named: "studio-lock-type", to: directory
            )
            try renderStudioState(
                scene: .sunrise, tray: .voice, palette: .coolTwilight, voice: .gentle,
                named: "studio-sunrise-voice", to: directory
            )
        }

        private func renderMinimalLockSnapshots(to directory: URL) throws {
            let lockModel = LockSnapshotTests.lockedModel(now: Self.studioTime(21, 41))
            lockModel.updateTheme {
                $0.sceneLayout = .cornerAnchor
                $0.showsUnlockTimeAtRest = false
            }
            let display = DisplayReveal()
            display.isVisible = true
            let scene = LockScene()
            scene.settle(at: lockModel.currentTime)
            try renderHosted(
                RestScreenView(model: lockModel, display: display, scene: scene)
                    .curfewTheme(lockModel)
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                named: "lock-minimal-cornerAnchor", width: 1440, height: 900,
                settlingTime: 0.6, appearance: .darkAqua, to: directory
            )

            lockModel.overrideReasonDraft = "Checking a production deploy before turning in."
            lockModel.isOverrideComposerVisible = true
            try renderHosted(
                RestScreenView(model: lockModel, display: display, scene: scene)
                    .curfewTheme(lockModel)
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                named: "lock-minimal-override", width: 1440, height: 900,
                settlingTime: 0.6, appearance: .darkAqua, to: directory
            )
        }

        private func renderStudioState(
            scene: CustomizationScene,
            tray: CustomizationTray,
            palette: RestAppearancePreferences.Palette,
            layout: RestAppearancePreferences.SceneLayout = .centered,
            clockStyle: RestAppearancePreferences.ClockStyle = .rounded,
            voice: RestAppearancePreferences.Voice = .standard,
            named name: String,
            to directory: URL
        ) throws {
            let model = Self.demoModel()
            model.currentTime = Self.studioTime(15, 30)
            model.updateTheme {
                $0.palette = palette
                $0.sceneLayout = layout
                $0.clockStyle = clockStyle
                $0.voice = voice
                $0.showsUnlockTimeAtRest = false
            }
            try renderHosted(
                HorizonCustomizationStudioView(initialScene: scene, initialTray: tray)
                    .environment(model)
                    .curfewTheme(model)
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                named: name, width: 1200, height: 780,
                settlingTime: 0.6, appearance: .darkAqua, to: directory
            )
        }
    }
#endif

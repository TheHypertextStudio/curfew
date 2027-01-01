#if DEBUG
    import AppKit
    @testable import Curfew
    import CurfewAtmosphere
    import CurfewKit
    import SwiftUI
    import XCTest

    /// Renders real shipping app surfaces for visual review:
    /// - `curfew-today-onething-editing.png`: live `TodaySundownView` with the
    ///   inline multi-line One Thing editor open.
    /// - `curfew-lock-closeout.png`: live `RestScreenView` (`cornerAnchor`) with
    ///   the evening `Close out the day` card showing a long stacked One Thing.
    extension DestinationSnapshotTests {
        private static let longSampleOneThing =
            "Finish migrating the billing webhook retry handler, "
                + "confirm the backoff cap stops runaway retries under load, "
                + "and share rollout notes before dinner."

        private static func snapshotTime(_ hour: Int, _ minute: Int) -> Date {
            let calendar = Calendar.current
            let base = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
        }

        func testRenderOneThingStates() throws {
            let directory = try Self.snapshotsDirectory()
            try renderTodayOneThingEditor(to: directory)
            try renderLockCloseOut(to: directory)
        }

        private func renderTodayOneThingEditor(to directory: URL) throws {
            let calendar = Calendar.current
            let afternoon = HorizonMoment(
                now: Self.snapshotTime(15, 30),
                dayStart: Self.snapshotTime(7, 0),
                curfew: Self.snapshotTime(18, 0),
                nextUnlock: calendar.date(byAdding: .day, value: 1, to: Self.snapshotTime(7, 0))!
            ).frame
            let todayModel = Self.demoModel()
            let presentation = TodayPresentation.resolve(TodaySituation(
                setupComplete: true, enforcing: true, phase: .working,
                warningStage: .none, minutesRemaining: 150,
                upcomingCurfew: Self.snapshotTime(18, 0),
                unlockDate: nil, overrideEnds: nil,
                canRequestExtension: true, extensionsRemaining: 2, canCallItADay: true
            ), voice: todayModel.voice)
            let draft = String(Self.longSampleOneThing.prefix(108))
            try renderHosted(
                TodaySundownView(
                    horizon: afternoon,
                    presentation: presentation,
                    oneThing: TodayOneThing(text: draft, isDone: false),
                    oneThingStartsEditing: true,
                    voice: todayModel.voice,
                    sceneLayout: .centered,
                    extendsBackground: false
                )
                .curfewTheme(todayModel)
                .environment(\._accessibilityReduceTransparency, true)
                .transaction { $0.disablesAnimations = true },
                named: "today-onething-editing",
                width: 1280, height: 800, settlingTime: 0.5,
                appearance: .darkAqua, to: directory
            )
        }

        private func renderLockCloseOut(to directory: URL) throws {
            let lockModel = LockSnapshotTests.lockedModel(now: Self.snapshotTime(21, 41))
            lockModel.updateTheme {
                $0.sceneLayout = .cornerAnchor
                $0.showsUnlockTimeAtRest = false
            }
            lockModel.reflectionDraft(for: .evening).oneThingText = Self.longSampleOneThing
            let display = DisplayReveal()
            display.isVisible = true
            let scene = LockScene()
            scene.settle(at: lockModel.currentTime)
            let eveningStage = StagePresentation()
            eveningStage.beat = .curfew(CurfewNight(
                restriction: lockModel.restRestrictionStatus,
                leadMinutes: lockModel.restAppearance.sunriseLeadMinutes,
                panel: .eveningReflection,
                holdsEvening: true
            ))
            try renderHosted(
                RestScreenView(
                    model: lockModel, display: display, scene: scene, stage: eveningStage
                )
                .environment(\.eveningOneThingPreview, Self.longSampleOneThing)
                .curfewTheme(lockModel)
                .environment(\._accessibilityReduceTransparency, true)
                .transaction { $0.disablesAnimations = true },
                named: "lock-closeout",
                width: 1440, height: 900, settlingTime: 0.6,
                appearance: .darkAqua, to: directory
            )
        }
    }
#endif

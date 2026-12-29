#if DEBUG
    import AppKit
    @testable import Curfew
    import CurfewAtmosphere
    import CurfewKit
    import SwiftUI
    import XCTest

    /// Renders all four `SceneLayout` presets across Today, Lockout, and Sunrise
    /// plus a five-frame horizontal filmstrip for the Lockout arrival transition
    /// (`t = 0.0, 0.25, 0.5, 0.75, 1.0`) so both spatial presets and mid-flight
    /// motion can be audited visually.
    extension DestinationSnapshotTests {
        private static let layoutCalendar = Calendar.current

        private static func layoutTime(_ hour: Int, _ minute: Int, nextDay: Bool = false) -> Date {
            let base = layoutCalendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
            let day = nextDay
                ? layoutCalendar.date(byAdding: .day, value: 1, to: base)! : base
            return layoutCalendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }

        func testRenderSceneLayoutPresets() throws {
            let directory = try Self.snapshotsDirectory()
            let now = Self.layoutTime(15, 30)
            let curfew = Self.layoutTime(18, 0)
            let unlock = Self.layoutTime(7, 0, nextDay: true)
            let dayFrame = HorizonMoment(
                now: now, dayStart: Self.layoutTime(7, 0), curfew: curfew, nextUnlock: unlock
            ).frame
            let todayPresentation = TodayPresentation.resolve(TodaySituation(
                setupComplete: true, enforcing: true, phase: .working, warningStage: .none,
                minutesRemaining: 150, upcomingCurfew: curfew, unlockDate: unlock,
                overrideEnds: nil, canRequestExtension: true, extensionsRemaining: 2,
                canCallItADay: true
            ))
            let oneThing = TodayOneThing(text: "Ship the billing migration", isDone: false)
            for preset in RestAppearancePreferences.SceneLayout.allCases {
                try render(
                    TodaySundownView(
                        horizon: dayFrame, presentation: todayPresentation,
                        oneThing: oneThing, sceneLayout: preset
                    )
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                    named: "preset-today-\(preset.rawValue)",
                    width: 1080, height: 720, to: directory
                )

                let model = Self.demoModel()
                model.currentTime = Self.layoutTime(21, 41)
                model.updateTheme { $0.sceneLayout = preset }
                let lockScene = LockScene()
                lockScene.settle(at: model.currentTime)
                let preview = RestScreenPreview.tonight(.lock, near: model.currentTime)
                let display = DisplayReveal()
                display.isVisible = true
                try render(
                    RestScreenView(
                        model: model, display: display, scene: lockScene, preview: preview
                    )
                    .curfewTheme(model)
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                    named: "preset-lock-\(preset.rawValue)",
                    width: 1080, height: 720, to: directory
                )
            }
        }

        func testRenderLockoutOverrideExpanded() throws {
            let directory = try Self.snapshotsDirectory()
            let model = LockSnapshotTests.lockedModel(now: Self.layoutTime(21, 41))
            model.updateTheme { $0.sceneLayout = .cornerAnchor }
            model.isOverrideComposerVisible = true
            try renderHosted(
                LockSnapshotTests.lockWindow(model)
                    .curfewTheme(model)
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                named: "preset-lock-cornerAnchor-override",
                width: 1080, height: 720, settlingTime: 0.6,
                appearance: .darkAqua, to: directory
            )
        }

        private static func sampleSunriseNote() -> SunriseEveningNote {
            SunriseEveningNote(
                text: "Pick up the billing migration at the retry test. "
                    + "Check the backoff cap before deploying.",
                recordedAt: layoutTime(18, 2),
                ratingValue: 4,
                ratingScale: 5,
                mood: .good
            )
        }

        private static func sunriseScene(
            preset: RestAppearancePreferences.SceneLayout,
            isNoteExpanded: Bool
        ) -> some View {
            let now = layoutTime(7, 15, nextDay: true)
            let skySize = HorizonGeometry.fullBleedSkySize(for: CGSize(width: 1080, height: 720))
            let dayFrame = HorizonMoment(
                now: now, dayStart: layoutTime(7, 0, nextDay: true),
                curfew: layoutTime(18, 0, nextDay: true),
                nextUnlock: layoutTime(7, 0, nextDay: true).addingTimeInterval(86400)
            ).frame.framedForInteractiveFloor()
            let model = demoModel()
            model.currentTime = now
            model.updateTheme { $0.sceneLayout = preset }
            let preview = SunriseGateView.Preview(
                page: SunriseGatePage(
                    eveningNote: sampleSunriseNote(),
                    prompt: ReflectionPrompt(text: "What is today for?", kind: .text),
                    isRequired: false
                ),
                isLastPage: true,
                isNoteExpanded: isNoteExpanded
            )
            return ZStack(alignment: .top) {
                HorizonSkyView(frame: dayFrame, isDayRunning: false) { _ in
                    let frames = SunriseGateView.sceneFrames(
                        in: CGSize(width: 1080, height: 720), preset: preset
                    )
                    let (block, needs) = frames.legibility(
                        in: CGSize(width: 1080, height: 720), skySize: skySize, padding: 14
                    )
                    return HorizonLegibility.hush(
                        for: dayFrame, size: skySize, block: block, needs: needs
                    )
                }
                .frame(width: skySize.width, height: skySize.height)
                .frame(width: 1080, height: 720, alignment: .top)
                .clipped()
                SunriseGateView(preview: preview)
                    .frame(width: 1080, height: 720)
                    .environment(model)
                    .environment(\._accessibilityReduceTransparency, true)
            }
            .frame(width: 1080, height: 720)
            .clipped()
        }

        func testRenderSunrisePresets() throws {
            let directory = try Self.snapshotsDirectory()
            for preset in RestAppearancePreferences.SceneLayout.allCases {
                let scene = Self.sunriseScene(preset: preset, isNoteExpanded: false)
                try renderHosted(
                    scene.transaction { $0.disablesAnimations = true },
                    named: "preset-sunrise-\(preset.rawValue)",
                    width: 1080, height: 720, settlingTime: 0.6,
                    appearance: .darkAqua, to: directory
                )
            }
        }

        func testRenderSunriseNoteExpanded() throws {
            let directory = try Self.snapshotsDirectory()
            let scene = Self.sunriseScene(preset: .cornerAnchor, isNoteExpanded: true)
            try renderHosted(
                scene.transaction { $0.disablesAnimations = true },
                named: "preset-sunrise-cornerAnchor-note-expanded",
                width: 1080, height: 720, settlingTime: 0.6,
                appearance: .darkAqua, to: directory
            )
        }

        func testRenderLockoutArrivalFilmstrip() throws {
            let directory = try Self.snapshotsDirectory()
            let start = Self.layoutTime(18, 0)
            let unlock = Self.layoutTime(7, 0, nextDay: true)
            let startFrame = HorizonMoment(
                now: start, dayStart: Self.layoutTime(7, 0), curfew: start, nextUnlock: unlock
            ).frame
            let scene = LockScene()
            scene.begin(at: start, startingFrame: startFrame)
            scene.seen(at: start, reduceMotion: false)
            let model = Self.demoModel()
            model.currentTime = start
            model.state = CurfewEvaluation(
                phase: .locked, warningStage: .none, minutesRemaining: 0,
                canRequestExtension: false, lockDate: start, unlockDate: unlock
            )
            let context = ArrivalContext(
                start: start, unlock: unlock, startFrame: startFrame, scene: scene, model: model
            )
            let strip = HStack(spacing: 2) {
                ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { progress in
                    Self.arrivalFrame(progress: progress, context: context)
                }
            }
            .background(Color.black)
            try render(
                strip
                    .environment(\._accessibilityReduceTransparency, true)
                    .transaction { $0.disablesAnimations = true },
                named: "motion-lockout-arrival-filmstrip",
                width: 2408, height: 300, to: directory
            )
        }

        private struct ArrivalContext {
            let start: Date
            let unlock: Date
            let startFrame: HorizonFrame
            let scene: LockScene
            let model: CurfewAppModel
        }

        private static func arrivalFrame(
            progress: Double, context: ArrivalContext
        ) -> some View {
            let frameDate = context.start.addingTimeInterval(progress * 2.0)
            let blended = LockSceneSky.blend(
                context.startFrame,
                LockSceneSky.frame(for: HorizonMoment(
                    now: frameDate, dayStart: layoutTime(7, 0),
                    curfew: context.start, nextUnlock: context.unlock
                )),
                amount: context.scene.timeline.sky(at: frameDate)
            ).framedForInteractiveFloor()
            let frameSize = CGSize(width: 480, height: 300)
            let fullSky = HorizonGeometry.fullBleedSkySize(for: frameSize)
            return ZStack(alignment: .top) {
                HorizonSkyView(frame: blended, isDayRunning: false)
                    .frame(width: fullSky.width, height: fullSky.height)
                    .frame(width: frameSize.width, height: frameSize.height, alignment: .top)
                    .clipped()
                LockoutScreenView(scene: context.scene, date: frameDate)
                    .environment(context.model)
            }
            .frame(width: frameSize.width, height: frameSize.height)
            .clipped()
        }
    }
#endif

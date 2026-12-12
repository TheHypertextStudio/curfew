#if DEBUG
    import AppKit
    @testable import Curfew
    import CurfewKit
    import SwiftUI
    import XCTest

    /// Every beat of the day's script as the stage draws it, through the one
    /// root every stage window hosts, to `build/screenshots/curfew-stage-*.png`.
    /// Dusk renders the backdrop and the notice over a light and a dark
    /// desktop, with and without the notice, at the moments the dim changes
    /// character: T-30 and T-5, T-2, T-1 with its border, and ten seconds out.
    /// Each beat comes from the model's own resolver, so the image shows what
    /// that state puts on screen.
    @MainActor
    final class StageSnapshotTests: XCTestCase {
        private static let curfew = Calendar.current.date(from: DateComponents(
            year: 2026, month: 11, day: 16, hour: 18
        ))!

        private static func duskModel(secondsLeft: Int, stage: WarningStage) -> CurfewAppModel {
            let model = CurfewAppModel.demoModel()
            model.currentTime = curfew.addingTimeInterval(-TimeInterval(secondsLeft))
            model.state = CurfewEvaluation(
                phase: .warning, warningStage: stage,
                minutesRemaining: (secondsLeft + 59) / 60, canRequestExtension: true,
                lockDate: curfew, unlockDate: curfew.addingTimeInterval(13 * 3600)
            )
            return model
        }

        private struct Moment {
            let name: String
            let seconds: Int
            let stage: WarningStage
        }

        private struct CoveringBeat {
            let name: String
            let model: CurfewAppModel
            let isExpected: KeyPath<CurfewBeat, Bool>
        }

        func testRenderDuskBeats() throws {
            let directory = try DestinationSnapshotTests.snapshotsDirectory()
            let moments = [
                Moment(name: "30", seconds: 1799, stage: .thirtyMinutes),
                Moment(name: "5", seconds: 290, stage: .fiveMinutes),
                Moment(name: "2", seconds: 110, stage: .twoMinutes),
                Moment(name: "1", seconds: 45, stage: .oneMinute),
                Moment(name: "10s", seconds: 8, stage: .oneMinute)
            ]
            for moment in moments {
                let name = moment.name
                let model = Self.duskModel(secondsLeft: moment.seconds, stage: moment.stage)
                guard case .dusk(let dusk) = model.beat else {
                    return XCTFail("T-\(name) should be dusk, got \(model.beat)")
                }
                let backdrop = WarningOverlayState()
                backdrop.stage = dusk.stage
                backdrop.secondsRemaining = dusk.secondsRemaining
                backdrop.curfew = dusk.curfew
                backdrop.pinnedNow = model.currentTime
                let notice = WarningNoticeState()
                if let request = dusk.notice {
                    notice.apply(request)
                }
                for suffix in ["light", "dark"] {
                    for showsNotice in [true, false] where showsNotice ? dusk.notice != nil : true {
                        let plain = showsNotice ? "" : "-dim-only"
                        try render(
                            Self.desktop(
                                isLight: suffix == "light", backdrop: backdrop,
                                notice: showsNotice ? notice : nil
                            ),
                            named: "stage-dusk-\(name)\(plain)-\(suffix)",
                            appearance: suffix == "light" ? .aqua : .darkAqua,
                            reduceTransparency: false, to: directory
                        )
                    }
                }
            }
        }

        /// A desktop with one window, under the dusk backdrop and the notice.
        private static func desktop(
            isLight: Bool, backdrop: WarningOverlayState, notice: WarningNoticeState?
        ) -> some View {
            ZStack(alignment: .topTrailing) {
                Color(white: isLight ? 0.90 : 0.12)
                RoundedRectangle(cornerRadius: 12)
                    .fill(isLight ? Color.white : Color(white: 0.2))
                    .frame(width: 900, height: 520)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                CurfewStageView(layer: .backdrop(backdrop))
                if let notice {
                    // The headless rasteriser has no compositor for the
                    // notice's glass, so it draws the Reduce Transparency
                    // panel; the dim keeps its full-transparency vignette.
                    CurfewStageView(layer: .notice(notice))
                        .environment(\.colorScheme, .dark)
                        .environment(\._accessibilityReduceTransparency, true)
                        .frame(width: DuskNoticeLayer.size.width)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 24 + CurfewSpacing.xLarge)
                        .padding(.trailing, CurfewSpacing.xLarge)
                }
            }
        }

        func testRenderCoveringBeats() throws {
            let directory = try DestinationSnapshotTests.snapshotsDirectory()
            let night = LockSnapshotTests.lockedModel(now: Self.curfew.addingTimeInterval(3 * 3600))
            let closeOut = LockSnapshotTests.lockedModel(now: Self.curfew.addingTimeInterval(240))
            closeOut.reflectionState.isEveningReflectionPending = true
            let composer = LockSnapshotTests.lockedModel(now: Self.curfew.addingTimeInterval(3600))
            composer.isOverrideComposerVisible = true
            composer.overrideReasonDraft = "The deploy is failing and I am on call."
            let carryover = LockSnapshotTests
                .lockedModel(now: Self.curfew.addingTimeInterval(14 * 3600))
            carryover.state = CurfewEvaluation(
                phase: .working, warningStage: .none, minutesRemaining: 600,
                canRequestExtension: true, lockDate: Self.curfew.addingTimeInterval(24 * 3600),
                unlockDate: nil
            )
            carryover.reflectionState.isEveningReflectionPending = true
            let prompt = ReflectionPrompt(
                text: "What would you like to leave here for tomorrow?",
                kind: .text
            )
            carryover.reflectionState.eveningDraft = ReflectionDraft(prompts: [prompt])
            carryover.reflectionState.eveningDraft
                .values[prompt.id] = .text("Finish the release notes")
            let morning = CurfewAppModel.demoModel()
            morning.applyDemoRestState(.restMorning)
            let beats = [
                CoveringBeat(name: "night", model: night, isExpected: \.scene.isCurfew),
                CoveringBeat(name: "close-out", model: closeOut, isExpected: \.scene.isCurfew),
                CoveringBeat(name: "override", model: composer, isExpected: \.scene.isCurfew),
                CoveringBeat(name: "evening", model: carryover, isExpected: \.scene.isEvening),
                CoveringBeat(name: "sunrise", model: morning, isExpected: \.scene.isSunrise)
            ]
            for beat in beats {
                let name = beat.name
                let model = beat.model
                XCTAssertTrue(
                    model.beat[keyPath: beat.isExpected],
                    "\(name) resolved to \(model.beat)"
                )
                // A covering window always draws the night's dark appearance,
                // so a light system must not reach the scene's controls.
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let suffix = appearance == .aqua ? "light" : "dark"
                    try render(
                        scene(model), named: "stage-\(name)-\(suffix)", appearance: appearance,
                        configuration: CurfewStage.lockoutWindowConfiguration, to: directory
                    )
                }
            }
        }

        /// The covering scene as a stage window hosts it, settled.
        func scene(_ model: CurfewAppModel) -> some View {
            let display = DisplayReveal()
            display.isVisible = true
            let scene = LockScene()
            scene.settle(at: model.currentTime)
            let presentation = StagePresentation()
            presentation.beat = model.beat
            return CurfewStageView(layer: .scene(
                model: model, display: display, scene: scene, presentation: presentation
            ))
        }

        func render(
            _ view: some View, named name: String, appearance: NSAppearance.Name = .darkAqua,
            reduceTransparency: Bool = true, configuration: OverlayWindowConfiguration? = nil,
            to directory: URL
        ) throws {
            let frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
            let host = NSHostingView(
                rootView: view
                    .environment(\.horizonSkyRendering, .reference)
                    .environment(\._accessibilityReduceTransparency, reduceTransparency)
                    .transaction { $0.disablesAnimations = true }
                    .frame(width: frame.width, height: frame.height)
            )
            let window = NSWindow(
                contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: appearance)
            if let configuration {
                CurfewStage.apply(configuration: configuration, to: window)
            }
            host.appearance = window.appearance
            window.contentView = host
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            host.displayIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: directory.appendingPathComponent("curfew-\(name).png"))
        }
    }
#endif

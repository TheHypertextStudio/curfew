#if DEBUG
    import AppKit
    @testable import Curfew
    import CurfewAtmosphere
    import CurfewKit
    import SwiftUI
    import XCTest

    /// Writes the warnings, the lock and its panels to
    /// `build/screenshots/curfew-lock-*.png` and `curfew-notice-*.png` for
    /// review against the Horizon prototype. The lock is always the night sky,
    /// so it renders once; the notice floats over the desktop and renders over
    /// a light and a dark desktop. The headless rasteriser has no compositor
    /// for Liquid Glass, so captures use the defined Reduce Transparency
    /// alternative, where glass becomes a solid night panel.
    @MainActor
    final class LockSnapshotTests: XCTestCase {
        private static let calendar = Calendar.current
        private static let day = calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 16
        ))!

        private static func at(_ hour: Int, _ minute: Int, nextDay: Bool = false) -> Date {
            let base = nextDay ? calendar.date(byAdding: .day, value: 1, to: day)! : day
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
        }

        /// A demo model locked from 6 PM to 7 AM, at `now`.
        static func lockedModel(now: Date) -> CurfewAppModel {
            let model = CurfewAppModel.demoModel()
            model.currentTime = now
            model.state = CurfewEvaluation(
                phase: .locked, warningStage: .lockout, minutesRemaining: 0,
                canRequestExtension: false, lockDate: at(18, 0), unlockDate: at(7, 0, nextDay: true)
            )
            model.lockoutMessage = VoicePack.standard.lockedHeadline
            return model
        }

        /// The full lock window for `model`, settled.
        static func lockWindow(_ model: CurfewAppModel) -> some View {
            let display = DisplayReveal()
            display.isVisible = true
            let scene = LockScene()
            scene.settle(at: model.currentTime)
            return RestScreenView(model: model, display: display, scene: scene)
                .environment(\.eveningOneThingPreview, "Ship the billing migration")
        }

        func testRenderLockStates() throws {
            let directory = try DestinationSnapshotTests.snapshotsDirectory()

            let night = Self.lockedModel(now: Self.at(21, 41))
            try render(Self.lockWindow(night), named: "lock-night", to: directory)

            let closeOut = Self.lockedModel(now: Self.at(18, 4))
            closeOut.reflectionState.isEveningReflectionPending = true
            try render(Self.lockWindow(closeOut), named: "lock-close-out", to: directory)
            let closeOutPNG = directory.appendingPathComponent("curfew-lock-close-out.png")
            let closeOutImage = try XCTUnwrap(NSImage(contentsOf: closeOutPNG))
            let closeOutRep = try XCTUnwrap(
                closeOutImage.representations.first as? NSBitmapImageRep
            )
            let panel = LockoutScreenView.sceneFrames(
                in: CGSize(width: 1440, height: 900),
                preset: closeOut.restAppearance.sceneLayout,
                compact: true
            ).panel
            let hasTopTitlePixels = closeOutRep.containsBrightPixels(
                in: CGRect(
                    x: panel.minX + 16,
                    y: panel.minY + 16,
                    width: panel.width - 32,
                    height: 56
                )
            )
            XCTAssertTrue(
                hasTopTitlePixels,
                "Close-out title pixels are missing from the top of the panel"
            )

            let lead = Self.lockedModel(now: Self.at(6, 48, nextDay: true))
            try render(Self.lockWindow(lead), named: "lock-lead-in", to: directory)

            let reason = "The production deploy is failing and I am the only one on call tonight."
            for (name, text, waited) in [
                ("typing", String(reason.prefix(32)), 1.0),
                ("cooling", reason, 250.0),
                ("ready", reason, 400.0)
            ] {
                let model = Self.lockedModel(now: Self.at(21, 41))
                model.overrideRequestedAt = model.currentTime.addingTimeInterval(-waited)
                model.overrideReasonDraft = text
                model.isOverrideComposerVisible = true
                try render(Self.lockWindow(model), named: "lock-override-\(name)", to: directory)
            }
        }

        func testRenderWarningNotices() throws {
            let directory = try DestinationSnapshotTests.snapshotsDirectory()
            let curfew = Self.at(18, 0)
            let stages: [(WarningStage, Int)] = [
                (.thirtyMinutes, 30), (.fifteenMinutes, 15), (.fiveMinutes, 5),
                (.twoMinutes, 2), (.oneMinute, 1)
            ]
            for (stage, minutes) in stages {
                let state = WarningNoticeState()
                state.stage = stage
                state.curfew = curfew
                state.actions = WarningNoticeContent.actions(
                    for: stage,
                    presentation: TodayPresentation.resolve(TodaySituation(
                        setupComplete: true, enforcing: true, phase: .warning,
                        warningStage: stage, minutesRemaining: minutes, upcomingCurfew: curfew,
                        unlockDate: nil, overrideEnds: nil,
                        canRequestExtension: minutes >= 15,
                        extensionsRemaining: 2, canCallItADay: true
                    ))
                )
                let now = curfew.addingTimeInterval(-Double(minutes) * 60 + 1)
                for (appearance, backdrop) in [
                    (NSAppearance.Name.aqua, Color(white: 0.93)),
                    (.darkAqua, Color(white: 0.12))
                ] {
                    let notice = ZStack(alignment: .topTrailing) {
                        backdrop
                        WarningNoticeView(state: state, now: now)
                            .environment(\.colorScheme, .dark)
                            .frame(width: DuskNoticeLayer.size.width)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(CurfewSpacing.xLarge)
                    }
                    let suffix = appearance == .darkAqua ? "dark" : "light"
                    try render(
                        notice, named: "notice-\(minutes)-\(suffix)", width: 480, height: 240,
                        appearance: appearance, to: directory
                    )
                }
            }
        }

        /// The fifteen-minute notice with the pointer over it: the panel
        /// lifts a step and the close button brightens.
        func testRenderWarningNoticeHover() throws {
            let directory = try DestinationSnapshotTests.snapshotsDirectory()
            let curfew = Self.at(18, 0)
            let state = WarningNoticeState()
            state.stage = .fifteenMinutes
            state.curfew = curfew
            state.actions = WarningNoticeContent.actions(
                for: .fifteenMinutes,
                presentation: TodayPresentation.resolve(TodaySituation(
                    setupComplete: true, enforcing: true, phase: .warning,
                    warningStage: .fifteenMinutes, minutesRemaining: 15, upcomingCurfew: curfew,
                    unlockDate: nil, overrideEnds: nil, canRequestExtension: true,
                    extensionsRemaining: 2, canCallItADay: true
                ))
            )
            let notice = ZStack(alignment: .topTrailing) {
                Color(white: 0.12)
                WarningNoticeView(state: state, now: curfew.addingTimeInterval(-14 * 60 - 59))
                    .environment(\.colorScheme, .dark)
                    .environment(\.warningNoticeShowsHover, true)
                    .frame(width: DuskNoticeLayer.size.width)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(CurfewSpacing.xLarge)
            }
            try render(
                notice,
                named: "notice-15-hover-dark",
                width: 480,
                height: 240,
                to: directory
            )
        }

        private struct WarningOverlaySnapshotCase {
            let name: String
            let stage: WarningStage
            let secondsRemaining: Int
            let reduceTransparency: Bool
        }

        func testRenderWarningOverlays() throws {
            let directory = try DestinationSnapshotTests.snapshotsDirectory()
            let cases = [
                WarningOverlaySnapshotCase(
                    name: "warning-5", stage: .fiveMinutes, secondsRemaining: 290,
                    reduceTransparency: false
                ),
                WarningOverlaySnapshotCase(
                    name: "warning-2", stage: .twoMinutes, secondsRemaining: 110,
                    reduceTransparency: false
                ),
                WarningOverlaySnapshotCase(
                    name: "warning-1", stage: .oneMinute, secondsRemaining: 45,
                    reduceTransparency: false
                ),
                WarningOverlaySnapshotCase(
                    name: "warning-10s", stage: .oneMinute, secondsRemaining: 8,
                    reduceTransparency: false
                ),
                WarningOverlaySnapshotCase(
                    name: "warning-reduce-transparency", stage: .twoMinutes, secondsRemaining: 110,
                    reduceTransparency: true
                ),
                WarningOverlaySnapshotCase(
                    name: "warning-1-reduce-transparency", stage: .oneMinute, secondsRemaining: 45,
                    reduceTransparency: true
                )
            ]
            for item in cases {
                let now = Self.at(17, 55)
                let state = WarningOverlayState()
                state.stage = item.stage
                state.secondsRemaining = item.secondsRemaining
                state.curfew = now.addingTimeInterval(TimeInterval(item.secondsRemaining))
                state.pinnedNow = now
                let overlay = ZStack {
                    Color(white: 0.90)
                    VStack(alignment: .leading, spacing: 16) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white)
                            .frame(width: 900, height: 520)
                    }
                    ImmersiveWarningOverlayView(state: state)
                }
                try render(
                    overlay, named: item.name, reduceTransparency: item.reduceTransparency,
                    to: directory
                )
            }
        }

        private func render(
            _ view: some View, named name: String, width: CGFloat = 1440, height: CGFloat = 900,
            appearance: NSAppearance.Name = .darkAqua, reduceTransparency: Bool = true,
            to directory: URL
        ) throws {
            let host = NSHostingView(
                rootView: view
                    .environment(\.horizonSkyRendering, .reference)
                    .environment(\._accessibilityReduceTransparency, reduceTransparency)
                    .transaction { $0.disablesAnimations = true }
                    .frame(width: width, height: height)
            )
            let frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(
                contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: appearance)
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

    private extension NSBitmapImageRep {
        func containsBrightPixels(in region: CGRect) -> Bool {
            let scaleX = CGFloat(pixelsWide) / 1440.0
            let scaleY = CGFloat(pixelsHigh) / 900.0
            let minX = max(0, Int((region.minX * scaleX).rounded()))
            let maxX = min(pixelsWide - 1, Int((region.maxX * scaleX).rounded()))
            let minY = max(0, Int((region.minY * scaleY).rounded()))
            let maxY = min(pixelsHigh - 1, Int((region.maxY * scaleY).rounded()))
            for posY in minY ... maxY {
                for posX in minX ... maxX {
                    guard let color = colorAt(x: posX, y: posY)?.usingColorSpace(.sRGB)
                    else { continue }
                    let luminance = 0.2126 * color.redComponent
                        + 0.7152 * color.greenComponent
                        + 0.0722 * color.blueComponent
                    if luminance >= 0.65 {
                        return true
                    }
                }
            }
            return false
        }
    }
#endif

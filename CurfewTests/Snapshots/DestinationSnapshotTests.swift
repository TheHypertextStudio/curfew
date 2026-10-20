#if DEBUG
    import AppKit
    @testable import Curfew
    import SwiftUI
    import XCTest

    /// Headless snapshot tier for the marketing / debug capture system.
    ///
    /// Renders each main-window destination straight to a PNG with SwiftUI's
    /// `ImageRenderer`, driven by the demo fixture. Unlike `MarketingCaptureTests`
    /// (the XCUITest tier), this needs no UI-test-runner authorization and no
    /// Screen Recording permission, never takes over the desktop, and runs on a
    /// headless CI machine — so it's the low-friction way to *see* a UX change.
    ///
    /// Output lands in `build/snapshots/curfew-<name>.png` (gitignored). The
    /// directory is resolved from `#filePath`, so the test doesn't depend on the
    /// working directory or any environment plumbing.
    @MainActor
    final class DestinationSnapshotTests: XCTestCase {
        func testRenderLiteralCopySurfaces() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            for enforcing in [false, true] {
                let copy = TodayView.control(needsSetup: false, enforcing: enforcing)
                try render(
                    TodaySundownView(
                        statusLine: copy.line, statusDetail: copy.detail,
                        isEnforcing: enforcing, primaryActionLabel: copy.action
                    ),
                    named: enforcing ? "copy-today-on" : "copy-today-off",
                    width: 900, height: 680, to: directory
                )
            }
            let copy = TodayView.control(needsSetup: false, enforcing: true)
            try render(
                TodaySundownView(
                    statusLine: copy.line, statusDetail: copy.detail,
                    isEnforcing: true, showAccessibilityWarning: true
                ),
                named: "copy-today-permission", width: 600, height: 740, to: directory
            )
            try renderHosted(
                SettingsView().environmentObject(model),
                named: "copy-settings", width: 900, height: 680, to: directory
            )
            try renderHosted(
                EveningReflectionCard(usesSolidPanels: true).environmentObject(model)
                    .background(SundownSky(moment: model.skyMoment)),
                named: "copy-reflection", width: 650, height: 650, to: directory
            )
            try renderHosted(
                DaybreakReflectionView().environmentObject(model)
                    .transaction { $0.disablesAnimations = true },
                named: "copy-start-reflection", width: 900, height: 950,
                settlingTime: 1.1, to: directory
            )
            try render(
                LockoutSundownView(message: "Rest well."),
                named: "copy-lockout", width: 1200, height: 800, to: directory
            )
            try render(
                LockoutSundownView(message: EncouragementMessageCatalog.next(after: nil)),
                named: "copy-remote-lockout", width: 1200, height: 800, to: directory
            )
            try render(
                JournalSundownView(), named: "copy-journal", width: 900, to: directory
            )
        }

        func testRenderCurrentMarketingScreens() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            try renderHosted(
                JournalView().environmentObject(model),
                named: "marketing-journal", width: 1080, height: 720, to: directory
            )
            try renderHosted(
                ScheduleView().environmentObject(model),
                named: "marketing-schedule", width: 1080, height: 720, to: directory
            )
            try render(
                LockoutSundownView(message: "Rest well."),
                named: "marketing-lockout", width: 960, height: 600, to: directory
            )
        }

        func testRenderPresenceReminderControls() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            // The fixture is never started, so stored intent does not open the camera.
            model.settings.presence.cameraEnabled = true
            model.settings.presence.warnsWhenDistracted = true
            XCTAssertFalse(model.isPresenceCameraLive)
            try renderHosted(
                SettingsView(initialSection: .presence).environmentObject(model),
                named: "copy-presence-reminders", width: 760, height: 580, to: directory
            )
            XCTAssertFalse(model.isPresenceCameraLive)
        }

        /// Native controls need an AppKit host for rasterization.
        func renderHosted(
            _ view: some View, named name: String, width: CGFloat, height: CGFloat,
            settlingTime: TimeInterval = 0.1,
            appearance: NSAppearance.Name = .aqua,
            to directory: URL
        ) throws {
            let host = NSHostingView(rootView: view.environment(
                \.colorScheme, appearance == .darkAqua ? .dark : .light
            ).frame(
                width: width, height: height, alignment: .topLeading
            ))
            let frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(
                contentRect: frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: appearance)
            host.appearance = window.appearance
            window.contentView = host
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(settlingTime))
            host.displayIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: directory.appendingPathComponent("curfew-\(name).png"))
        }

        func testRenderAccessibilityPermissionStates() throws {
            let directory = try Self.snapshotsDirectory()
            let suite = "CurfewPermissionSnapshot-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = CurfewSettingsStore(defaults: defaults)
            store.save(DemoFixture.demoSettings())
            let trust = FakeAccessibilityAuthorization(trusted: false)
            let model = CurfewAppModel(
                settingsStore: store,
                appRouter: AppRouterSpy(),
                gettingStartedPresenter: GettingStartedPresenterSpy(),
                activityRecorder: NullActivityRecording(),
                lockoutDeadlineStore: ModelTestSupport.lockoutDeadlineStore(),
                accessibilityAuthorization: trust
            )
            model.state = DemoFixture.evaluation(for: .overview, now: Date())
            XCTAssertFalse(model.isAccessibilityTrusted)
            try render(
                TodayView(selectedSection: .constant(.today)).environmentObject(model),
                named: "permission-missing", width: 900, height: 680, to: directory
            )
            trust.trusted = true
            model.refreshAccessibilityTrust()
            XCTAssertTrue(model.isAccessibilityTrusted)
            try render(
                TodayView(selectedSection: .constant(.today)).environmentObject(model),
                named: "permission-granted", width: 900, height: 680, to: directory
            )
        }

        /// Renders the three spine destinations (Today, Schedule, Journal) with
        /// a mid-workday demo state so the countdown, schedule, and weekly
        /// streak all read as populated.
        func testRenderSpineDestinations() throws {
            let outputDirectory = try Self.snapshotsDirectory()

            let model = Self.demoModel()

            try render(
                ScheduleContent().environmentObject(model),
                named: "schedule",
                width: 880,
                to: outputDirectory
            )
            try render(
                TodaySundownView(),
                named: "today-sundown",
                width: 900,
                to: outputDirectory
            )
            try render(
                emptyToday(),
                named: "today-empty",
                width: 900,
                to: outputDirectory
            )
            try render(
                JournalSundownView(),
                named: "journal-sundown",
                width: 900,
                to: outputDirectory
            )
            try render(
                ContentView().environmentObject(model),
                named: "menubar",
                width: 320,
                to: outputDirectory
            )
            try render(
                LockoutSundownView(),
                named: "lockout-sundown",
                width: 1440,
                height: 900,
                to: outputDirectory
            )

            print("==> Snapshots written to \(outputDirectory.path)")
        }

        /// A demo model pinned to a flattering mid-workday state.
        static func demoModel() -> CurfewAppModel {
            let model = CurfewAppModel.demoModel()
            model.currentTime = DemoFixture.referenceTime(for: .overview, now: Date())
            model.state = DemoFixture.evaluation(for: .overview, now: model.currentTime)
            return model
        }

        /// The not-set-up Today state (empty hero + accessibility warning).
        private func emptyToday() -> TodaySundownView {
            TodaySundownView(
                greeting: "Good evening",
                timeRemaining: "",
                emptyNote: "Set your schedule to begin.",
                statusLine: "Finish setting up Curfew",
                statusDetail: "Set your schedule, then turn Curfew on.",
                showAccessibilityWarning: true,
                primaryActionLabel: "Finish Setup"
            )
        }

        /// Renders `view` at a fixed `width` (natural height, 2× scale) onto the
        /// canvas background and writes it as a PNG. Throws rather than crashes
        /// if the platform hands back no bitmap, so a render hiccup can't take
        /// down the suite.
        private func render(
            _ view: some View,
            named name: String,
            width: CGFloat,
            height: CGFloat? = nil,
            to directory: URL
        ) throws {
            let content = view
                .frame(width: width, height: height, alignment: .topLeading)
                .background(CurfewTheme.canvas)

            let renderer = ImageRenderer(content: content)
            renderer.scale = 2

            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:])
            else {
                throw XCTSkip("ImageRenderer produced no bitmap for \(name)")
            }

            try png.write(to: directory.appendingPathComponent("curfew-\(name).png"))
        }

        /// `<repo>/build/snapshots`, derived from this file's location so the
        /// output path is stable regardless of the test's working directory.
        static func snapshotsDirectory() throws -> URL {
            var url = URL(fileURLWithPath: #filePath)
            url.deleteLastPathComponent() // Snapshots/
            url.deleteLastPathComponent() // CurfewTests/
            url.deleteLastPathComponent() // <repo>/
            let directory = url
                .appendingPathComponent("build", isDirectory: true)
                .appendingPathComponent("snapshots", isDirectory: true)
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            return directory
        }
    }
#endif

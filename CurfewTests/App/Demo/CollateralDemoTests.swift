import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import HypertextCollateral
import ServiceManagement
import Testing

/// What a collateral capture shows, without launching one.
@MainActor
struct CollateralDemoTests {
    private let environment = [
        "HYPERTEXT_COLLATERAL": "1",
        "HYPERTEXT_COLLATERAL_MOMENT": "today",
        "HYPERTEXT_COLLATERAL_CLOCK": "2026-01-06T09:41:00"
    ]

    @Test("Only the isolated demo fixture answers a capture")
    func captureNeedsTheFixture() {
        #expect(CurfewCollateralHost.makeSession(
            environment: environment, isDemoFixture: false
        ) == nil)
        #expect(CurfewCollateralHost.makeSession(environment: [:], isDemoFixture: true) == nil)
        #expect(CurfewCollateralHost.makeSession(
            environment: environment, isDemoFixture: true
        )?.mode.id == "today")
    }

    @Test("A workspace capture shows the given time, with that morning answered")
    func workspaceFollowsTheClock() throws {
        let clock = try date(day: 6, hour: 9, minute: 41)
        let model = CurfewAppModel.demoModel(clock: clock)
        model.applyDemoScenario(.overview, clock: clock)
        #expect(model.currentTime == clock)
        #expect(model.todaysOneThing?.text == JournalSampleData.todaysThing)
        #expect(!model.isEnforcementRunning)
    }

    @Test("Schedule is on wherever Today counts down to a curfew")
    func scheduleIsOnInACapture() throws {
        let clock = try date(day: 6, hour: 9, minute: 41)
        let model = CurfewAppModel.demoModel(showsFirstRun: false, clock: clock)
        model.applyDemoScenario(.configuration, clock: clock)
        #expect(model.automaticScheduleEnabled)
        #expect(!model.isEnforcementRunning)
        let setup = CurfewAppModel.demoModel(showsFirstRun: true, clock: clock)
        #expect(!setup.automaticScheduleEnabled)
    }

    @Test("Setup's last screen names tonight's curfew, counted from the capture's clock")
    func setupReadyFollowsTheClock() throws {
        let clock = try date(day: 6, hour: 9, minute: 41)
        let model = CurfewAppModel.demoModel(clock: clock)
        let curfew = try #require(model.nextCurfew(after: clock, usesWeeklySchedule: true))
        #expect(Calendar.current.isDate(curfew, inSameDayAs: clock))
        #expect(GettingStartedCopy.readyLine(curfew: curfew, now: clock)
            .hasPrefix("This Mac locks tonight at"))
    }

    @Test("The setup recording ends with the helper installed, so nothing is left to warn about")
    func setupRecordingEndsFinished() {
        let model = CurfewAppModel.demoModel(showsFirstRun: true)
        model.installDemoHelper()
        #expect(model.privilegedHelperManager.daemonStatus == .enabled)
        #expect(model.privilegedHelperManager.connectionState == .ready)
        #expect(model.helperAbsenceNote == nil)
    }

    @Test("Work blocks show Docket answering, and an allow list for its task")
    func workBlocksAreHealthyInACapture() throws {
        let clock = try date(day: 6, hour: 9, minute: 41)
        let model = CurfewAppModel.demoModel(clock: clock)
        model.taskBrowserEnforcement.refresh()
        #expect(model.taskBrowserEnforcement.viewModel.connectionSummary
            == "Connected · Draft the spring fundraiser posts")
        let workBlocks = model.browserNativeRuntime.workBlocks
        let policy = try #require(workBlocks.currentPolicy(at: Date()))
        #expect(policy.state == .active)
        #expect(policy.allowList.applicationBundleIDs.count == 3)
        #expect(policy.allowList.webScopes.count == 2)
        #expect(workBlocks.profiles.map(\.name) == ["Fundraiser", "Story time", "Everyday work"])
    }

    @Test("The theme preview unlocks when the schedule does")
    func themePreviewFollowsTheSchedule() throws {
        let clock = try date(day: 6, hour: 9, minute: 41)
        let model = CurfewAppModel.demoModel(clock: clock)
        #expect(model.previewUnlockMinutes == 8 * 60)
    }

    @Test("Before the morning questions, the day has no one thing yet")
    func earlyCaptureHasNoAnswer() throws {
        let clock = try date(day: 6, hour: 7, minute: 30)
        let model = CurfewAppModel.demoModel(clock: clock)
        model.applyDemoScenario(.overview, clock: clock)
        #expect(model.todaysOneThing == nil)
    }

    @Test("A night capture sits inside the scheduled night around its clock", arguments: [
        (18, 4), (21, 41)
    ])
    func nightFollowsTheSchedule(hour: Int, minute: Int) throws {
        let clock = try date(day: 6, hour: hour, minute: minute)
        let model = CurfewAppModel.demoModel(clock: clock)
        model.applyDemoScenario(.lockout, clock: clock)
        #expect(model.currentTime == clock)
        #expect(model.state.phase == .locked)
        #expect(try model.state.lockDate == date(day: 6, hour: 18, minute: 0))
        #expect(try model.state.unlockDate == date(day: 7, hour: 8, minute: 0))
        #expect(!model.isEnforcementRunning)
    }

    @Test("A Sunrise capture belongs to the night before it")
    func sunriseFollowsLastNight() throws {
        let clock = try date(day: 6, hour: 8, minute: 1)
        let model = CurfewAppModel.demoModel(clock: clock)
        model.applyDemoRestState(.restMorning, clock: clock)
        let night = try #require(model.reflectionState.scheduledInterval)
        #expect(model.currentTime == clock)
        #expect(try night.start == date(day: 5, hour: 18, minute: 0))
        #expect(try night.end == date(day: 6, hour: 8, minute: 0))
        #expect(model.reflectionState.isDaybreakPresented)
    }

    @Test("Setup resumes on any screen a capture names", arguments: FirstRunStep.order)
    func setupOpensOnTheNamedStep(step: FirstRunStep) {
        #expect(DemoFixture.setupStep(named: "\(step)") == step)
        let progress = DemoFixture.setupProgress(at: step)
        #expect(progress.isUnfinishedAfterCommit == FirstRunStep.afterCommit.contains(step))
        let flow = progress.isUnfinishedAfterCommit
            ? FirstRunFlow.continuing(progress, isAccessibilityGranted: true)
            : FirstRunFlow.resuming(progress)
        #expect(flow.currentStep == step)
    }

    @Test("A capture uses the sharpest display, and the main one when they match")
    func capturesOnTheSharpestDisplay() {
        let scales: [CGFloat] = [1, 2]
        #expect(CurfewCollateralHost.sharpest(of: scales, scale: { $0 }) == 2)
        let matching = [("main", CGFloat(2)), ("second", CGFloat(2))]
        #expect(CurfewCollateralHost.sharpest(of: matching, scale: \.1)?.0 == "main")
        #expect(CurfewCollateralHost.sharpest(of: [CGFloat](), scale: { $0 }) == nil)
    }

    @Test("A recorded window has no buttons for macOS to cover with its sharing badge")
    func recordedWindowHidesItsButtons() throws {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        CurfewCollateralHost.hideButtons(of: window)
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            #expect(try #require(window.standardWindowButton(kind)).isHidden)
        }
    }

    @Test("A capture's text fields offer no Writing Tools button")
    func writingToolsAreOff() {
        CurfewCollateralHost.turnOffWritingTools()
        let editor = NSTextView()
        editor.writingToolsBehavior = .complete
        #expect(editor.writingToolsBehavior == .none)
    }

    @Test("A captured window can open over another app's full-screen Space")
    func capturedWindowJoinsEverySpace() {
        let window = NSWindow()
        window.isReleasedWhenClosed = false
        // What SwiftUI gives the setup window.
        window.collectionBehavior = [.fullScreenNone, .fullScreenAuxiliary]
        CurfewCollateralHost.keepInView(window)
        #expect(window.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary])
    }

    @Test("An unknown setup screen is ignored")
    func unknownSetupStep() {
        #expect(DemoFixture.setupStep(named: "nowhere") == nil)
        #expect(DemoFixture.setupStep(named: nil) == nil)
    }

    private func date(day: Int, hour: Int, minute: Int) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(
            year: 2026, month: 1, day: day, hour: hour, minute: minute
        )))
    }
}

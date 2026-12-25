import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Stands in for AppKit around ``CurfewStage``: windows are real panels that
/// never reach the screen, and ordering, key focus, activation and display
/// sleep are recorded or scripted here.
@MainActor
final class StageRig {
    var displays = [
        RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 1440, height: 900)),
        RestDisplay(id: 2, frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080))
    ]
    var onScreen: Set<ObjectIdentifier> = []
    /// Windows made on a Space the person has since left.
    var offSpace: Set<ObjectIdentifier> = []
    var keyWindow: ObjectIdentifier?
    var isActive = false
    var awake: Set<CGDirectDisplayID> = [1, 2]
    var sessionOwnedBySystem = false
    /// How many more times making a window key or activating fails.
    var failedKeyAttempts = 0
    var activations = 0
    var kioskWrites = 0
    var options: NSApplication.PresentationOptions = []
    let focusCenter = NotificationCenter()

    /// How many times the stage asked Curfew's own dialogs to close.
    var dialogCloses = 0
    /// What the stage wrote about the input its gates received.
    var inputLines: [String] = []

    var environment: StageEnvironment {
        StageEnvironment(
            presentsWindows: true, observesSystem: false,
            displays: { [unowned self] in displays },
            isOnActiveSpace: { [unowned self] in !offSpace.contains(ObjectIdentifier($0)) },
            isOnScreen: { [unowned self] in onScreen.contains(ObjectIdentifier($0)) },
            orderFront: { [unowned self] in onScreen.insert(ObjectIdentifier($0)) },
            makeKey: { [unowned self] window in
                onScreen.insert(ObjectIdentifier(window))
                guard failedKeyAttempts == 0 else {
                    failedKeyAttempts -= 1
                    return
                }
                keyWindow = ObjectIdentifier(window)
            },
            isKey: { [unowned self] in isActive && keyWindow == ObjectIdentifier($0) },
            isDisplayAwake: { [unowned self] in awake.contains($0) },
            isSessionOwnedBySystem: { [unowned self] in sessionOwnedBySystem },
            fade: { window, _, done in
                window.orderOut(nil)
                done()
            },
            focus: LockoutFocusController.System(
                activate: { [unowned self] in
                    activations += 1
                    isActive = true
                },
                unhide: {},
                presentationOptions: { [unowned self] in options },
                setPresentationOptions: { [unowned self] in
                    options = $0
                    kioskWrites += 1
                }
            ),
            focusCenter: focusCenter,
            coverage: .inert,
            workspaceCenter: NotificationCenter(),
            logInput: { [unowned self] in inputLines.append($0) },
            closeOwnDialogs: { [unowned self] in dialogCloses += 1 }
        )
    }

    func covering(_ stage: CurfewStage) -> [CGDirectDisplayID] {
        stage.report.displays.filter(\.value.covering).map(\.key).sorted()
    }
}

extension LockoutCoverageMonitor.System {
    /// Checks nothing and changes nothing.
    static var inert: Self {
        Self(
            uptime: { 0 }, frontmostPID: { nil }, secondsSinceLastInput: { 0 },
            displays: { _ in [] }, addWindowList: { displays, _ in displays },
            reattach: { _ in }, exitApp: { _ in }, sleepDisplays: {}, schedule: { _, _ in }
        )
    }
}

/// The stage against the beat it renders: every display carries what the
/// beat requires, a covering beat holds the keyboard and shows its scene,
/// and a stage that falls short recovers by itself.
@MainActor
struct CurfewStageTests {
    private let sunrise = SunriseGateTests()

    /// Lets the stage's observation render the change that just happened.
    private func settle() async {
        for _ in 0 ..< 5 {
            await Task.yield()
        }
    }

    private func locked(_ model: CurfewAppModel) {
        model.started = true
        model.reflectionState.isDaybreakPresented = false
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .lockout, minutesRemaining: 0,
            canRequestExtension: false, lockDate: SunriseGateTests.localDate(19, 8),
            unlockDate: SunriseGateTests.localDate(20, 6)
        )
    }

    @Test("A relaunch into an unresolved Sunrise covers every display and takes the keyboard")
    func relaunchIntoSunrise() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel(now: SunriseGateTests.localDate(19, 8, 53))
        try #require(model.beat.isSunrise)
        #expect(!model.isEnforcementRunning)
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)

        #expect(stage.report == stage.expectedReport)
        #expect(rig.covering(stage) == [1, 2])
        #expect(stage.report.hasKeyCoveringWindow)
        #expect(rig.isActive)
        // Sunrise holds the keyboard without the lock's kiosk options.
        #expect(rig.kioskWrites == 0)
    }

    @Test("A covering window on an awake display shows its scene at once")
    func gateShowsAtOnce() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)

        #expect(stage.report.displays[1]?.revealed == true)
        #expect(stage.report.displays[2]?.revealed == true)
        #expect(stage.report == stage.expectedReport)
    }

    @Test("A sleep that ends without a wake notice shows the scene at the next check")
    func cancelledSleepShowsScene() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)

        // The displays never went dark, and no wake notice follows.
        stage.restDisplaysHidden()
        stage.check()

        #expect(stage.report.displays[1]?.revealed == true)
        #expect(stage.report.displays[2]?.revealed == true)
        #expect(stage.report == stage.expectedReport)
    }

    @Test("A session that resigns and never reports its return still shows the scene")
    func lostSessionNoticeShowsScene() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)

        stage.restSessionResigned()
        stage.check()

        #expect(stage.report.displays[1]?.revealed == true)
        #expect(stage.report == stage.expectedReport)
    }

    @Test("An asleep display shows nothing until it wakes, then shows its scene")
    func asleepDisplayShowsOnWake() throws {
        let rig = StageRig()
        rig.awake = [1]
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        #expect(stage.report.displays[2]?.revealed == false)
        #expect(stage.report == stage.expectedReport)

        rig.awake = [1, 2]
        stage.check()

        #expect(stage.report.displays[2]?.revealed == true)
        #expect(stage.report == stage.expectedReport)
    }

    @Test("A stage that fails to become key keeps trying until it holds the keyboard")
    func keyFocusRecovers() throws {
        let rig = StageRig()
        rig.failedKeyAttempts = 3
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        #expect(!stage.report.hasKeyCoveringWindow)
        #expect(stage.repairAttempts == 1)

        stage.check()
        #expect(!stage.report.hasKeyCoveringWindow)
        #expect(stage.repairAttempts == 2)
        stage.check()

        #expect(stage.report.hasKeyCoveringWindow)
        #expect(stage.report == stage.expectedReport)
        stage.check()
        #expect(stage.repairAttempts == 0)
    }

    @Test("Curfew taking focus elsewhere is taken back while the gate is up")
    func resignedFocusReturns() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        let before = rig.activations
        rig.isActive = false
        rig.focusCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
        #expect(rig.activations == before + 1)
        #expect(stage.report.hasKeyCoveringWindow)
    }

    @Test("Starting the day takes the gate down without a tick")
    func resolvingSunriseRendersWithoutTick() async throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        try #require(rig.covering(stage) == [1, 2])

        model.skipReflection(gate: .morning)
        await settle()

        #expect(stage.renderedBeat == .offstage)
        #expect(rig.covering(stage).isEmpty)
        #expect(stage.report == stage.expectedReport)
    }

    @Test("Sunrise leaves as Sunrise: its windows draw it until they are gone")
    func departingSceneKeepsItsBeat() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        #expect(stage.coveringPresentation.beat.isSunrise)

        model.skipReflection(gate: .morning)
        stage.follow(model)

        #expect(stage.renderedBeat == .offstage)
        #expect(stage.coveringPresentation.beat.isSunrise)
    }

    @Test("A lock follows the phase while no tick runs, as during helper maintenance")
    func lockFollowsPhaseWithoutTick() async throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        model.skipReflection(gate: .morning)
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        try #require(stage.renderedBeat == .offstage)

        locked(model)
        await settle()
        #expect(stage.renderedBeat.isCurfew)
        #expect(rig.covering(stage) == [1, 2])
        #expect(rig.kioskWrites == 1)

        sunrise.working(model)
        await settle()
        #expect(stage.renderedBeat == .offstage)
        #expect(rig.covering(stage).isEmpty)
        #expect(rig.options == [])
    }

    @Test("A display attached during the night is covered at once")
    func attachedDisplayIsCovered() throws {
        let rig = StageRig()
        rig.displays.removeLast()
        let model = try sunrise.makeModel()
        model.skipReflection(gate: .morning)
        locked(model)
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        try #require(rig.covering(stage) == [1])

        rig.displays.append(RestDisplay(
            id: 3,
            frame: NSRect(x: -800, y: 0, width: 800, height: 600)
        ))
        rig.focusCenter.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)

        #expect(rig.covering(stage) == [1, 3])
        #expect(stage.report == stage.expectedReport)
    }

    @Test("Arriving on a new Space gives it its own covering window")
    func newSpaceIsCovered() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        rig.offSpace = rig.onScreen
        #expect(rig.covering(stage).isEmpty)

        stage.check()

        #expect(rig.covering(stage) == [1, 2])
        #expect(stage.report == stage.expectedReport)
    }

    @Test("Dusk puts the click-through dim and the notice on every display")
    func duskReport() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel(now: SunriseGateTests.localDate(19, 21, 57))
        model.skipReflection(gate: .morning)
        model.started = true
        model.state = CurfewEvaluation(
            phase: .warning, warningStage: .fiveMinutes, minutesRemaining: 3,
            canRequestExtension: true, lockDate: SunriseGateTests.localDate(19, 22),
            unlockDate: nil
        )
        try #require(model.beat.isDusk)
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        let expected = StageReport.Display(backdrop: true, notice: true)
        #expect(stage.report.displays == [1: expected, 2: expected])
        #expect(stage.report == stage.expectedReport)
        #expect(rig.activations == 0)
    }

    @Test(
        "A screen-locked session yields focus without logging repairs, then reclaims it on unlock"
    )
    func systemOwnedSessionYieldsFocusWithoutRepair() throws {
        let rig = StageRig()
        rig.sessionOwnedBySystem = true
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)

        #expect(rig.activations == 0)
        #expect(!stage.expectedReport.hasKeyCoveringWindow)
        #expect(stage.report == stage.expectedReport)
        stage.check()
        stage.check()
        #expect(stage.repairAttempts == 0)

        locked(model)
        stage.follow(model)
        #expect(rig.activations == 0)
        #expect(!stage.expectedReport.hasKeyCoveringWindow)
        #expect(stage.report == stage.expectedReport)
        stage.check()
        #expect(stage.repairAttempts == 0)

        rig.sessionOwnedBySystem = false
        stage.restSessionActivated()
        #expect(stage.report.hasKeyCoveringWindow)
        #expect(stage.report == stage.expectedReport)
        #expect(stage.repairAttempts == 0)
        #expect(rig.isActive)
    }

    @Test("Asleep displays yield focus without logging repairs until one wakes")
    func asleepDisplaysYieldFocusUntilWake() throws {
        let rig = StageRig()
        rig.awake = []
        let model = try sunrise.makeModel()
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)

        #expect(rig.activations == 0)
        #expect(!stage.expectedReport.hasKeyCoveringWindow)
        #expect(stage.report == stage.expectedReport)
        stage.check()
        #expect(stage.repairAttempts == 0)

        rig.awake = [1]
        stage.restDisplaysWoke()
        #expect(stage.report.displays[1]?.revealed == true)
        #expect(stage.report.hasKeyCoveringWindow)
        #expect(stage.report == stage.expectedReport)
        #expect(stage.repairAttempts == 0)
    }
}

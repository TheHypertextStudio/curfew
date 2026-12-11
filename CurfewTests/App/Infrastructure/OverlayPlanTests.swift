import AppKit
@testable import Curfew
@testable import CurfewKit
import Testing

/// The single arbiter for what Curfew presents. Only a lockout that this
/// build is enforcing may cover the screen and capture input, at most one
/// surface is presented at a time, and reflection lives in an ordinary window.
@MainActor
struct OverlayPlanTests {
    private static let phases: [EnforcementPhase] = [.working, .warning, .locked, .dayOff]
    private static let stages: [WarningStage] = [
        .none, .thirtyMinutes, .fifteenMinutes, .fiveMinutes, .twoMinutes, .oneMinute, .lockout
    ]

    private struct Case: CustomStringConvertible {
        let phase: EnforcementPhase
        let standingBy: Bool
        let daybreak: Bool
        let evening: Bool
        let stage: WarningStage

        var isEnforcingLockout: Bool {
            phase == .locked && !standingBy
        }

        var plan: OverlayPlan {
            OverlayPlan.resolve(
                phase: phase, isEnforcingLockout: isEnforcingLockout, warningStage: stage,
                isDaybreakPresented: daybreak, isContinuingEveningReflection: evening
            )
        }

        var description: String {
            "phase \(phase) standingBy \(standingBy) daybreak \(daybreak) "
                + "evening \(evening) stage \(stage) -> \(plan)"
        }
    }

    private static var allCases: [Case] {
        phases.flatMap { phase in
            [false, true].flatMap { standingBy in
                [false, true].flatMap { daybreak in
                    [false, true].flatMap { evening in
                        stages.map {
                            Case(
                                phase: phase, standingBy: standingBy, daybreak: daybreak,
                                evening: evening, stage: $0
                            )
                        }
                    }
                }
            }
        }
    }

    @Test("Only an enforced lockout covers the screen, in every combination")
    func onlyEnforcedLockoutCovers() {
        for item in Self.allCases {
            #expect(item.plan.coversScreen == item.isEnforcingLockout, "\(item)")
        }
    }

    @Test("At most one surface is presented in every combination")
    func atMostOneSurface() {
        for item in Self.allCases {
            let plan = item.plan
            let presented = (plan.surface == .none ? 0 : 1) + (plan.reflectionWindow == nil ? 0 : 1)
            #expect(presented <= 1, "\(item)")
        }
    }

    @Test("The working day and a day off never present an overlay")
    func workingNeverCovers() {
        for item in Self.allCases where item.phase == .working || item.phase == .dayOff {
            #expect(item.plan.surface == .none, "\(item)")
        }
    }

    @Test("A locked phase this build enforces presents exactly the lockout")
    func lockedIsExactlyLockout() {
        for item in Self.allCases where item.isEnforcingLockout {
            #expect(item.plan == OverlayPlan(surface: .lockout, reflectionWindow: nil), "\(item)")
        }
    }

    @Test("Morning reflection during the working day is an ordinary window")
    func morningIsAWindow() {
        let plan = OverlayPlan.resolve(
            phase: .working, isEnforcingLockout: false, warningStage: .none,
            isDaybreakPresented: true, isContinuingEveningReflection: true
        )
        #expect(plan == OverlayPlan(surface: .none, reflectionWindow: .morning))
    }

    @Test("An evening close-out continued after unlock is an ordinary window")
    func eveningAfterUnlockIsAWindow() {
        let plan = OverlayPlan.resolve(
            phase: .working, isEnforcingLockout: false, warningStage: .none,
            isDaybreakPresented: false, isContinuingEveningReflection: true
        )
        #expect(plan == OverlayPlan(surface: .none, reflectionWindow: .evening))
    }

    @Test("The reflection window is an ordinary, closable, activating window")
    func reflectionWindowIsOrdinary() {
        let configuration = OverlayCoordinator.reflectionWindowConfiguration
        #expect(configuration.level == .normal)
        #expect(!configuration.ignoresMouseEvents)
        #expect(configuration.styleMask.contains(.titled))
        #expect(configuration.styleMask.contains(.closable))
        #expect(!configuration.styleMask.contains(.nonactivatingPanel))
        #expect(configuration.isMovable)
    }
}

/// The 08:53 report: a relaunch in the working day with the morning
/// unanswered must leave the Mac usable.
extension SunriseGateTests {
    @Test("A cold start in the working day opens Sunrise in a window, never over the screen")
    func coldStartDoesNotCover() throws {
        let model = try makeModel(now: Self.localDate(19, 8, 53))
        try #require(model.reflectionState.isDaybreakPresented)
        #expect(model.overlayPlan == OverlayPlan(surface: .none, reflectionWindow: .morning))
        #expect(!model.overlayPlan.coversScreen)
    }

    @Test("Closing the reflection window skips Sunrise for the rest of the day")
    func closingTheWindowSkips() throws {
        let model = try makeModel()
        try #require(model.reflectionState.isDaybreakPresented)
        let controller = ReflectionWindowController(present: { _ in })
        controller.sync(.morning, model: model)
        let window = try #require(controller.window)
        #expect(window.level == .normal)
        #expect(window.styleMask.contains(.closable))

        window.close()

        #expect(!model.reflectionState.isDaybreakPresented)
        #expect(model.reflectionState.gatesResolvedToday.contains(.morning))
        #expect(model.overlayPlan.reflectionWindow == nil)
        #expect(controller.window == nil)
    }

    @Test("Resolving Sunrise closes the window without counting as a second skip")
    func resolvingClosesWindow() throws {
        let model = try makeModel()
        let controller = ReflectionWindowController(present: { _ in })
        controller.sync(.morning, model: model)
        model.skipReflection(gate: .morning)
        controller.sync(model.overlayPlan.reflectionWindow, model: model)
        #expect(controller.window == nil)
    }
}

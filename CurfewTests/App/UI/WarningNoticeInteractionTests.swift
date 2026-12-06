import AppKit
@testable import Curfew
import CurfewAtmosphere
@testable import CurfewKit
import Foundation
import Testing

/// The floating warning notice as something the person can act on: when it
/// leaves, what it offers at each stage, and how its controls answer.
@MainActor
struct WarningNoticeInteractionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Lifetime

    @Test("A notice whose countdown has run out is never shown")
    func expiredNoticeIsNotLive() {
        #expect(WarningNoticeLifetime.isLive(curfew: now.addingTimeInterval(60), now: now))
        #expect(!WarningNoticeLifetime.isLive(curfew: now, now: now))
        #expect(!WarningNoticeLifetime.isLive(curfew: now.addingTimeInterval(-1), now: now))
        #expect(!WarningNoticeLifetime.isLive(curfew: nil, now: now))
    }

    @Test("The notice finishes leaving as the countdown reaches zero, so it never reads 0:00")
    func noticeLeavesBeforeZero() {
        let curfew = now.addingTimeInterval(90)
        let leave = WarningNoticeLifetime.leaveStart(curfew: curfew, reduceMotion: false)
        #expect(leave == curfew.addingTimeInterval(-WarningNoticeLifetime.leaveDuration(
            reduceMotion: false
        )))
        #expect(WarningNoticeLifetime.leaveDuration(reduceMotion: false) > 0)
        #expect(WarningNoticeLifetime.leaveDuration(reduceMotion: false) < 1)
        #expect(WarningNoticeLifetime.leaveDuration(reduceMotion: true)
            <= WarningNoticeLifetime.leaveDuration(reduceMotion: false))
    }

    @Test("Early notices step aside on their own; the last five minutes stay")
    func earlyNoticesAutoDismiss() {
        #expect(WarningNoticeLifetime.autoDismissDelay(for: .thirtyMinutes) == 20)
        #expect(WarningNoticeLifetime.autoDismissDelay(for: .fifteenMinutes) == 20)
        #expect(WarningNoticeLifetime.autoDismissDelay(for: .fiveMinutes) == nil)
        #expect(WarningNoticeLifetime.autoDismissDelay(for: .twoMinutes) == nil)
        #expect(WarningNoticeLifetime.autoDismissDelay(for: .oneMinute) == nil)
    }

    // MARK: Actions

    private func presentation(stage: WarningStage, extension canExtend: Bool) -> TodayPresentation {
        TodayPresentation.resolve(TodaySituation(
            setupComplete: true, enforcing: true, phase: .warning, warningStage: stage,
            minutesRemaining: 15, upcomingCurfew: now.addingTimeInterval(900), unlockDate: nil,
            overrideEnds: nil, canRequestExtension: canExtend, extensionsRemaining: 2,
            canCallItADay: true
        ))
    }

    @Test("Early notices offer more time and an early night, as Today does")
    func earlyNoticeOffersBoth() throws {
        let actions = try #require(WarningNoticeContent.actions(
            for: .fifteenMinutes,
            presentation: presentation(stage: .fifteenMinutes, extension: true)
        ))
        #expect(actions.moreTime == .available(extensionsLeft: 2))
        #expect(actions.callsItADay)
        #expect(!actions.offersTurnOn)
    }

    @Test("Once more time is off the table the notice offers only an early night")
    func closingNoticeOffersCallItADay() throws {
        let actions = try #require(WarningNoticeContent.actions(
            for: .fiveMinutes,
            presentation: presentation(stage: .fiveMinutes, extension: false)
        ))
        #expect(actions.moreTime == nil)
        #expect(actions.callsItADay)
    }

    @Test("The final minute offers nothing to decide: it is for saving work")
    func finalMinuteOffersNothing() {
        #expect(WarningNoticeContent.actions(
            for: .oneMinute, presentation: presentation(stage: .oneMinute, extension: false)
        ) == nil)
    }

    @Test("A notice with nothing to offer shows no action row")
    func nothingOfferedMeansNoRow() {
        var bare = presentation(stage: .fiveMinutes, extension: false)
        bare.callsItADay = false
        #expect(WarningNoticeContent.actions(for: .fiveMinutes, presentation: bare) == nil)
    }

    // MARK: Model wiring

    @Test("During an override that re-locks later, the notice counts to the override's end")
    func noticeCountsToTheRealDeadline() {
        let model = makeTrustedModel()
        model.started = true
        let lock = now
        let unlock = lock.addingTimeInterval(13 * 3600)
        let relock = lock.addingTimeInterval(45 * 60)
        model.currentTime = lock.addingTimeInterval(40 * 60)
        model.overrideUntil = relock
        model.state = CurfewEvaluation(
            phase: .warning, warningStage: .fiveMinutes, minutesRemaining: 5,
            canRequestExtension: false, lockDate: lock, unlockDate: unlock
        )
        #expect(model.warningNoticeRequest.curfew == relock)
        #expect(model.warningNoticeRequest.stage == .fiveMinutes)
    }

    // MARK: Controls

    @Test("The close button answers hover and press")
    func closeButtonStates() {
        let rest = NoticeCloseButtonStyle.fillOpacity(isHovered: false, isPressed: false)
        let hover = NoticeCloseButtonStyle.fillOpacity(isHovered: true, isPressed: false)
        let press = NoticeCloseButtonStyle.fillOpacity(isHovered: true, isPressed: true)
        #expect(rest < hover)
        #expect(hover < press)
        #expect(NoticeCloseButtonStyle.scale(isPressed: true) < 1)
        #expect(NoticeCloseButtonStyle.scale(isPressed: false) == 1)
    }

    @Test("The notice's buttons stand a stop above its panel, so none vanish into it")
    func actionButtonsStandOffThePanel() {
        let palette = HorizonPalette.standard
        let raised = WarningNoticeView.raised(palette)
        #expect(raised.night[1] != palette.night[1])
        #expect(raised.night[1] == palette.night[2])
    }

    @Test("The close button sits concentric with the panel's corner, with an even gap")
    func closeButtonIsConcentric() {
        let radius = NoticeCloseButtonStyle.diameter / 2
        #expect(WarningNoticeView.closeInset + radius == CurfewRadius.panel)
        #expect(CurfewSpacing.steps.contains(WarningNoticeView.closeInset))
    }

    @Test("The notice takes the first click and keyboard focus without activating Curfew")
    func noticeWindowIsInteractive() {
        let window = WarningNoticeCoordinator.makeWindow(
            frame: NSRect(x: 0, y: 0, width: 32, height: 32), screen: nil,
            state: WarningNoticeState()
        )
        defer { window.orderOut(nil) }
        #expect(window.canBecomeKey)
        #expect(!window.canBecomeMain)
        #expect(window.styleMask.contains(.nonactivatingPanel))
        #expect(window.contentView?.acceptsFirstMouse(for: nil) == true)
    }

    private func makeTrustedModel() -> CurfewAppModel {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true)
        )
    }
}

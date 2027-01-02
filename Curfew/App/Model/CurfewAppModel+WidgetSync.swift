import CurfewKit
import Foundation

@MainActor
extension CurfewAppModel {
    /// Builds the widget's mirror. Nil, so nothing touches the App Group
    /// container, unless the widget is enabled: a non-sandboxed app touching
    /// the shared container raises the macOS "access data from other apps"
    /// prompt, so a default install (widget off) must never write there. Demo
    /// sessions and the unit-test host never write it either, unless a test
    /// injects its own sink.
    static func makeWidgetMirror(
        sink: (any WidgetMirrorSink)?,
        widgetEnabled: Bool,
        isDemo: Bool
    ) -> WidgetMirror? {
        guard widgetEnabled, !isDemo else { return nil }
        if let sink {
            return WidgetMirror(sink: sink)
        }
        guard !RuntimeEnvironment.isUnitTestHost else { return nil }
        return WidgetMirror(sink: SystemWidgetMirrorSink())
    }

    /// Hands the widget what this tick settled. Runs last in every tick,
    /// armed or not, so a schedule edit, extension, override, Call it a day,
    /// lock, unlock, Sunrise or arming change reaches the widget within a
    /// second without any of them reloading it.
    func mirrorWidgetState() {
        guard let widgetMirror else { return }
        var mirrored = settings
        mirrored.schedule = settings.hasCompletedInitialSetup ? effectiveSchedule : .allDaysOff
        let isCountdownPaused = (state.phase == .working || state.phase == .warning)
            && state.trigger == .hours
            && isUserIdle
            && overrideReleaseEnd == nil
        widgetMirror.publish(WidgetPublication(
            settings: mirrored,
            evaluation: state,
            deadline: state.phase == .locked ? state.lockDate : upcomingCurfew,
            overrideUntil: overrideReleaseEnd,
            isCountdownPaused: isCountdownPaused,
            palette: restAppearance.palette,
            voice: restAppearance.voice,
            customLockedHeadline: restAppearance.customLines[.lockedHeadline],
            enforcementRunning: isEnforcementRunning,
            now: currentTime,
            calendar: .autoupdatingCurrent
        ))
    }
}

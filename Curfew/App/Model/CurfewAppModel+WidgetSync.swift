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
        let calendar = Calendar.autoupdatingCurrent
        let remaining = Double(max(0, state.minutesRemaining))
        let todayProgress = state.phase == .locked
            ? 1.0
            : min(1, max(0, 1 - remaining / 480.0))
        let weekRhythm = cachedWidgetWeekRhythm(
            schedule: mirrored.schedule,
            todayProgress: todayProgress,
            calendar: calendar
        )
        widgetMirror.publish(WidgetPublication(
            settings: mirrored,
            evaluation: state,
            deadline: state.phase == .locked ? state.lockDate : upcomingCurfew,
            overrideUntil: overrideReleaseEnd,
            isCountdownPaused: isCountdownPaused,
            palette: restAppearance.palette,
            voice: restAppearance.voice,
            customLockedHeadline: restAppearance.customLines[.lockedHeadline],
            weekRhythm: weekRhythm,
            isPlusUnlocked: licenseGate.isPlusUnlocked,
            enforcementRunning: isEnforcementRunning,
            now: currentTime,
            calendar: calendar
        ))
    }

    private func cachedWidgetWeekRhythm(
        schedule: WeeklySchedule,
        todayProgress: Double,
        calendar: Calendar
    ) -> [WidgetDayRhythm] {
        let key = WidgetWeekRhythmCacheKey(
            dayToken: currentDayToken,
            activityMutations: activityRecorder.mutationCount,
            reflectionMutations: reflectionState.recorder.mutationCount,
            schedule: schedule,
            progressBucket: Int((todayProgress * 200).rounded())
        )
        if let cached = runtimeState.widgetWeekRhythmCache, cached.key == key {
            return cached.value
        }
        let weekStart = calendar.date(byAdding: .day, value: -7, to: currentTime) ?? currentTime
        let records = journalDayRecords(in: weekStart ... currentTime, calendar: calendar)
        let built = WidgetWeekRhythmBuilder.build(
            now: currentTime,
            records: records,
            schedule: schedule,
            todayProgress: todayProgress,
            calendar: calendar
        )
        runtimeState.widgetWeekRhythmCache = (key, built)
        return built
    }
}

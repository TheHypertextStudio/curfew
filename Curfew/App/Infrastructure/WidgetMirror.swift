import AppKit
import CurfewKit
import Foundation
import OSLog
import WidgetKit

private let widgetMirrorLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "widget-mirror"
)

/// Where the app's widget state goes: the App Group files the widget reads,
/// and WidgetKit's reload. Tests substitute a recorder.
@MainActor
protocol WidgetMirrorSink: AnyObject {
    func write(settings: CurfewSettings) throws
    func write(enforcement snapshot: WidgetEnforcementSnapshot) throws
    func reloadTimelines()
    func reloadControls()
}

/// Everything the widget computes its timeline from, as the app sees it on
/// one tick.
struct WidgetPublication {
    /// The settings the widget reads, with the schedule in force: no curfew
    /// while the weekly schedule is off or setup is unfinished.
    var settings: CurfewSettings
    var evaluation: CurfewEvaluation
    /// When the countdown reaches zero: the curfew, or the end of an override
    /// that locks the Mac again tonight.
    var deadline: Date?
    /// End of an override or release that holds the Mac unlocked without
    /// re-locking tonight.
    var overrideUntil: Date?
    /// True when an hours-based countdown is paused while the user is idle.
    var isCountdownPaused: Bool
    /// The sky palette chosen in Settings so the desktop widget matches the app.
    var palette: RestAppearancePreferences.Palette
    /// The voice pack chosen in Settings so widget copy matches the app.
    var voice: RestAppearancePreferences.Voice
    /// Optional custom locked headline written by the user in Settings.
    var customLockedHeadline: String?
    /// Seven-day curfew rhythm displayed by the Large desktop widget.
    var weekRhythm: [WidgetDayRhythm]
    /// Whether Curfew Plus is currently unlocked for Plus palettes and faces.
    var isPlusUnlocked: Bool
    var enforcementRunning: Bool
    var now: Date
    var day: Date
    var timeZone: TimeZone

    init(
        settings: CurfewSettings,
        evaluation: CurfewEvaluation,
        deadline: Date?,
        overrideUntil: Date? = nil,
        isCountdownPaused: Bool = false,
        palette: RestAppearancePreferences.Palette = .sundown,
        voice: RestAppearancePreferences.Voice = .standard,
        customLockedHeadline: String? = nil,
        weekRhythm: [WidgetDayRhythm] = [],
        isPlusUnlocked: Bool = false,
        enforcementRunning: Bool,
        now: Date,
        calendar: Calendar
    ) {
        self.settings = settings
        self.evaluation = evaluation
        self.deadline = deadline
        self.overrideUntil = overrideUntil
        self.isCountdownPaused = isCountdownPaused
        self.palette = palette
        self.voice = voice
        self.customLockedHeadline = customLockedHeadline
        self.weekRhythm = weekRhythm
        self.isPlusUnlocked = isPlusUnlocked
        self.enforcementRunning = enforcementRunning
        self.now = now
        self.day = calendar.startOfDay(for: now)
        self.timeZone = calendar.timeZone
    }

    var snapshot: WidgetEnforcementSnapshot {
        WidgetEnforcementSnapshot(
            phase: Self.token(evaluation.phase),
            minutesRemaining: evaluation.phase == .dayOff ? 0 : max(0, evaluation.minutesRemaining),
            canRequestExtension: evaluation.canRequestExtension,
            lockDate: evaluation.lockDate,
            unlockDate: evaluation.unlockDate,
            updatedAt: now,
            deadline: deadline,
            overrideUntil: overrideUntil,
            isCountdownPaused: isCountdownPaused,
            palette: palette,
            voice: voice,
            customLockedHeadline: customLockedHeadline,
            weekRhythm: weekRhythm,
            isPlusUnlocked: isPlusUnlocked
        )
    }

    /// Whether the widget would build the same timeline from both. Only the
    /// settings the widget reads count, so a sync or limit change elsewhere
    /// in settings does not spend WidgetKit's reload budget. Times within a
    /// minute of each other count as the same: an hours-mode curfew creeps by
    /// seconds as the work total rounds, and the widget shows whole minutes.
    /// While an hours-mode countdown is paused for idle time, a drifting
    /// projected deadline does not reload the widget as long as remaining work
    /// minutes stay the same.
    func drawsLike(_ other: WidgetPublication) -> Bool {
        let sameTiming = if isCountdownPaused, other.isCountdownPaused {
            evaluation.minutesRemaining == other.evaluation.minutesRemaining
        } else {
            Self.sameMinute(deadline, other.deadline)
                && Self.sameMinute(evaluation.lockDate, other.evaluation.lockDate)
        }
        return settings.schedule == other.settings.schedule
            && settings.warningIntervals == other.settings.warningIntervals
            && evaluation.phase == other.evaluation.phase
            && isCountdownPaused == other.isCountdownPaused
            && palette == other.palette
            && voice == other.voice
            && customLockedHeadline == other.customLockedHeadline
            && weekRhythm == other.weekRhythm
            && isPlusUnlocked == other.isPlusUnlocked
            && enforcementRunning == other.enforcementRunning
            && day == other.day
            && timeZone.identifier == other.timeZone.identifier
            && sameTiming
            && Self.sameMinute(overrideUntil, other.overrideUntil)
            && Self.sameMinute(evaluation.unlockDate, other.evaluation.unlockDate)
    }

    /// Whether the Control Center control shows the same state and minute.
    /// Control Center does not run a timeline, so minute ticks refresh the
    /// control without spending desktop widget timeline reloads.
    func controlDrawsLike(_ other: WidgetPublication) -> Bool {
        drawsLike(other) && evaluation.minutesRemaining == other.evaluation.minutesRemaining
    }

    /// The `curfew.status` vocabulary, so the widget reads the same labels an
    /// AI assistant would.
    private static func token(_ phase: EnforcementPhase) -> String {
        switch phase {
        case .working: "working"
        case .warning: "warning"
        case .locked: "locked"
        case .dayOff: "day_off"
        }
    }

    private static func sameMinute(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): true
        case (let lhs?, let rhs?): abs(lhs.timeIntervalSince(rhs)) < 60
        default: false
        }
    }
}

/// Keeps the widget in step with the app. The app hands it what it sees on
/// every tick, and it writes the App Group files and reloads the widget only
/// when that differs from what it last published. So every change reaches the
/// widget within a tick, whichever feature made it, and none has to remember
/// to reload it.
@MainActor
final class WidgetMirror {
    private let sink: any WidgetMirrorSink
    private var published: WidgetPublication?
    private var lastFailure: String?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(sink: any WidgetMirrorSink) {
        self.sink = sink
    }

    /// Publishes `publication` unless the widget and Control Center already
    /// show the same state.
    func publish(_ publication: WidgetPublication) {
        let desktopChanged = published.map { !$0.drawsLike(publication) } ?? true
        let controlChanged = published.map { !$0.controlDrawsLike(publication) } ?? true
        guard desktopChanged || controlChanged else {
            return
        }
        do {
            if desktopChanged {
                try sink.write(settings: publication.settings)
            }
            try sink.write(enforcement: publication.snapshot)
        } catch {
            // Left unpublished so the next tick tries again; logged once per
            // distinct failure so a container that stays unwritable does not
            // log every second.
            let message = error.localizedDescription
            if message != lastFailure {
                widgetMirrorLogger.error(
                    "failed to mirror widget state: \(message, privacy: .public)"
                )
                lastFailure = message
            }
            return
        }
        lastFailure = nil
        published = publication
        if desktopChanged {
            sink.reloadTimelines()
        }
        if controlChanged {
            sink.reloadControls()
        }
    }

    /// Republishes on the next tick even if nothing the app sees changed.
    func invalidate() {
        published = nil
    }

    /// Republishes after the Mac wakes or someone sets its clock. Neither
    /// changes what the app sees, but the widget may have stopped on a
    /// timeline WidgetKit built before.
    func observeSystemEvents() {
        guard observers.isEmpty, !RuntimeEnvironment.isUnitTestHost else { return }
        let events: [(NotificationCenter, Notification.Name)] = [
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
            (.default, .NSSystemClockDidChange),
            (.default, .NSSystemTimeZoneDidChange)
        ]
        for (center, name) in events {
            let token = center.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.invalidate() }
            }
            observers.append((center, token))
        }
    }
}

/// The App Group files and WidgetKit itself.
@MainActor
final class SystemWidgetMirrorSink: WidgetMirrorSink {
    private let store = WidgetSharedStateStore()

    func write(settings: CurfewSettings) throws {
        try store.sync(settings: settings)
    }

    func write(enforcement snapshot: WidgetEnforcementSnapshot) throws {
        try store.sync(enforcement: snapshot)
    }

    func reloadTimelines() {
        WidgetCenter.shared.reloadTimelines(ofKind: CurfewWidgetIdentity.kind)
    }

    func reloadControls() {
        ControlCenter.shared.reloadControls(ofKind: CurfewWidgetIdentity.controlKind)
    }
}

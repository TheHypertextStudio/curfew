import CurfewKit
import Foundation
import WidgetKit

/// One moment of the widget's timeline: the phase, the time left, and the
/// two times the widget can name.
struct CurfewWidgetEntry: TimelineEntry {
    let date: Date
    /// `working`, `warning`, `locked`, `released` or `day_off`.
    let phase: String
    /// Whole minutes until curfew; never negative.
    let minutesRemaining: Int
    /// Today's curfew, or `nil` on a day off or release.
    let lockDate: Date?
    /// When this Mac unlocks, or `nil` on a day off.
    let unlockDate: Date?
    /// Length of the waking day the sun is measured against.
    let dayMinutes: Int
    /// Live countdown range rendered directly by WidgetKit.
    let countdownRange: Range<Date>?
    /// True when an hours-based countdown is paused while the user is idle.
    let isCountdownPaused: Bool
    /// The sky palette mirrored from Settings.
    let palette: RestAppearancePreferences.Palette
    /// Resolved voice pack shaping widget copy.
    let voice: CurfewWidgetVoice
    /// Optional custom locked headline mirrored from Settings.
    let customLockedHeadline: String?
    /// Visual face selected in Edit Widget.
    let face: CurfewWidgetFaceStyle
    /// Seven-day curfew rhythm displayed by the Large desktop widget.
    let weekRhythm: [WidgetDayRhythm]

    init(
        _ moment: CurfewWidgetMoment,
        palette: RestAppearancePreferences.Palette = .sundown,
        voice: CurfewWidgetVoice = .standard,
        customLockedHeadline: String? = nil,
        face: CurfewWidgetFaceStyle = .horizon,
        weekRhythm: [WidgetDayRhythm] = []
    ) {
        self.date = moment.date
        self.phase = moment.phase
        self.minutesRemaining = moment.minutesRemaining
        self.lockDate = moment.lockDate
        self.unlockDate = moment.unlockDate
        self.dayMinutes = moment.dayMinutes
        self.countdownRange = moment.countdownRange
        self.isCountdownPaused = moment.isCountdownPaused
        self.palette = palette
        self.voice = voice
        self.customLockedHeadline = customLockedHeadline
        self.face = face
        self.weekRhythm = weekRhythm
    }

    static var placeholder: CurfewWidgetEntry {
        let now = Date()
        return CurfewWidgetEntry(
            CurfewWidgetMoment(
                date: now,
                phase: "working",
                minutesRemaining: 150,
                lockDate: now.addingTimeInterval(150 * 60),
                unlockDate: nil,
                dayMinutes: CurfewWidgetPresentation.dayLengthMinutes
            ),
            weekRhythm: WidgetDayRhythm.placeholderWeek
        )
    }
}

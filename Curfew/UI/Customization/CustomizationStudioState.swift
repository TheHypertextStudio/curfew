import CurfewAtmosphere
import CurfewKit
import Foundation

/// Live surface shown inside the in-place Horizon customization studio.
enum CustomizationScene: String, CaseIterable, Identifiable, Sendable {
    case today
    case warning
    case lock
    case sunrise
    case screenSaver

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .today: "Today"
        case .warning: "Warning"
        case .lock: "Lock"
        case .sunrise: "Sunrise"
        case .screenSaver: "Saver"
        }
    }

    /// Canonical hour of day when no manual scrubber position is active.
    var defaultHour: Double {
        switch self {
        case .today: 15.5
        case .warning: 17.8
        case .lock: 21 + 41.0 / 60.0
        case .sunrise: 7 + 4.0 / 60.0
        case .screenSaver: 22.5
        }
    }

    /// Maps a `VoicePack.Line` to the studio scene where it appears.
    init(_ line: VoicePack.Line) {
        switch line {
        case .lockedHeadline, .overrideQuestion: self = .lock
        case .thirtyMinutes, .fifteenMinutes, .fiveMinutes, .lastMinute: self = .warning
        case .sunriseGreeting, .sunriseQuestion: self = .sunrise
        }
    }
}

/// Bottom floating dock tabs for the customization studio.
enum CustomizationTray: String, CaseIterable, Identifiable, Sendable {
    case sky
    case layout
    case type
    case voice

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .sky: "Sky"
        case .layout: "Layout"
        case .type: "Type"
        case .voice: "Voice"
        }
    }

    var symbolName: String {
        switch self {
        case .sky: "sun.horizon"
        case .layout: "rectangle.3.group"
        case .type: "textformat"
        case .voice: "quote.bubble"
        }
    }
}

/// Mutable value state for the in-place customization studio, including the
/// 24-hour time scrubber and bounded undo/redo history for instant live edits.
struct CustomizationStudioState: Equatable, Sendable {
    var scene: CustomizationScene
    var activeTray: CustomizationTray = .sky
    var scrubHour: Double?
    var warningStage: WarningStage = .fifteenMinutes
    var isClockPopoverOpen = false
    var inlineEditingLine: VoicePack.Line?
    var isVoiceLinesOpen = false
    var isDockHidden = false
    var undoStack: [RestAppearancePreferences] = []
    var redoStack: [RestAppearancePreferences] = []

    static let historyLimit = 40

    var canUndo: Bool {
        !undoStack.isEmpty
    }

    var canRedo: Bool {
        !redoStack.isEmpty
    }

    /// Selects a bottom dock tray and closes any overlapping center popover.
    mutating func selectTray(_ tray: CustomizationTray) {
        activeTray = tray
        isClockPopoverOpen = false
    }

    /// Toggles the inline clock style popover while closing inline text editing.
    mutating func toggleClockPopover() {
        isClockPopoverOpen.toggle()
        if isClockPopoverOpen {
            inlineEditingLine = nil
        }
    }

    /// Opens inline headline editing while closing the clock style popover.
    mutating func openInlineHeadline(_ line: VoicePack.Line) {
        isClockPopoverOpen = false
        inlineEditingLine = line
    }

    /// The active hour displayed by the scrubber and sky preview.
    var displayHour: Double {
        scrubHour ?? scene.defaultHour
    }

    /// Pushes `current` onto the undo stack before applying a mutation and
    /// clears redo history.
    mutating func recordBeforeChange(_ current: RestAppearancePreferences) {
        if undoStack.last == current {
            return
        }
        undoStack.append(current)
        if undoStack.count > Self.historyLimit {
            undoStack.removeFirst(undoStack.count - Self.historyLimit)
        }
        redoStack.removeAll()
    }

    /// Pops the previous preferences snapshot and saves `current` for redo.
    mutating func undo(current: RestAppearancePreferences) -> RestAppearancePreferences? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    /// Re-applies the next undone preferences snapshot.
    mutating func redo(current: RestAppearancePreferences) -> RestAppearancePreferences? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    /// Resolves the preview timestamp for the active scene and scrubber hour.
    func resolvedDate(
        near reference: Date,
        unlockMinutes: Int = 7 * 60,
        calendar: Calendar = .current
    ) -> Date {
        let day = calendar.startOfDay(for: reference)
        let hour = min(23.99, max(0, displayHour))
        if scene == .sunrise, scrubHour == nil {
            let minutes = unlockMinutes + 4
            return calendar.date(
                bySettingHour: (minutes / 60) % 24,
                minute: minutes % 60,
                second: 0,
                of: day
            ) ?? reference
        }
        let totalMinutes = Int((hour * 60).rounded()) % (24 * 60)
        return calendar.date(
            bySettingHour: totalMinutes / 60,
            minute: totalMinutes % 60,
            second: 0,
            of: day
        ) ?? reference
    }

    /// Resolves the `HorizonFrame` corresponding to the active scene and hour
    /// on a representative 7:00 AM to 6:00 PM day.
    func resolvedHorizonFrame(
        near reference: Date,
        unlockMinutes: Int = 7 * 60,
        calendar: Calendar = .current
    ) -> HorizonFrame {
        let now = resolvedDate(near: reference, unlockMinutes: unlockMinutes, calendar: calendar)
        let day = calendar.startOfDay(for: now)
        let start = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? day
        let curfew = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? day
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let unlock = calendar.date(
            bySettingHour: (unlockMinutes / 60) % 24,
            minute: unlockMinutes % 60,
            second: 0,
            of: tomorrow
        ) ?? tomorrow
        return HorizonMoment(
            now: now, dayStart: start, curfew: curfew, nextUnlock: unlock
        ).frame
    }

    /// Short localized time label shown beside the scrubber thumb.
    func formattedScrubTime(
        near reference: Date,
        unlockMinutes: Int = 7 * 60,
        calendar: Calendar = .current
    ) -> String {
        let date = resolvedDate(near: reference, unlockMinutes: unlockMinutes, calendar: calendar)
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened))
    }

    /// Canonical curfew and unlock dates around `reference` for previews.
    func previewSchedule(
        near reference: Date,
        unlockMinutes: Int = 7 * 60,
        calendar: Calendar = .current
    ) -> (curfew: Date, unlock: Date) {
        let day = calendar.startOfDay(for: reference)
        let curfew = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? day
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let unlock = calendar.date(
            bySettingHour: (unlockMinutes / 60) % 24,
            minute: unlockMinutes % 60,
            second: 0,
            of: tomorrow
        ) ?? tomorrow
        return (curfew, unlock)
    }
}

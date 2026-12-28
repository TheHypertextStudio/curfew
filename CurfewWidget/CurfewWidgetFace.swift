import CurfewAtmosphere
import CurfewKit
import SwiftUI
import WidgetKit

/// What the widget says for one moment, free of WidgetKit so it can be
/// tested and rendered anywhere.
struct CurfewWidgetPresentation: Equatable {
    enum Phase: String {
        case working
        case warning
        case locked
        case released
        case dayOff = "day_off"
    }

    let phase: Phase
    /// Big rounded numerals: "2:30" before curfew, otherwise a short word.
    let headline: String
    /// Whether the headline is a countdown (numerals) or words.
    let headlineIsCountdown: Bool
    /// "until curfew at 6:00 PM", "Unlocks at 7:00 AM", "No curfew today."
    let line: String
    /// Height of the sun above the horizon, 0 (at the line) to 1. `nil`
    /// hides the sun entirely, as it does while this Mac is locked.
    let sunHeight: Double?
    /// One sentence VoiceOver reads for the whole widget.
    let accessibilityLabel: String
    /// Live countdown interval rendered by WidgetKit when the countdown is
    /// actively running; `nil` falls back to the static `headline` string.
    let liveCountdownRange: ClosedRange<Date>?
    /// True when an hours-based countdown is paused while the user is idle.
    let isPaused: Bool
    /// Sky palette mirrored from Settings.
    let palette: RestAppearancePreferences.Palette
    /// SF Symbol shown beside the ground status line.
    let statusSymbol: String
    /// Visual sky mood derived from phase, sun height, and pause state.
    let skyMood: CurfewWidgetSkyMood
    /// Instant this entry represents, used for tonight's real moon phase.
    let date: Date

    /// The day the sun's height is measured against when the waking day's
    /// length is unknown.
    static let dayLengthMinutes = 8 * 60

    init(
        phase rawPhase: String,
        minutesRemaining: Int,
        lockDate: Date?,
        unlockDate: Date?,
        dayMinutes: Int = dayLengthMinutes,
        countdownRange: Range<Date>? = nil,
        isCountdownPaused: Bool = false,
        palette: RestAppearancePreferences.Palette = .sundown,
        date: Date = Date(),
        timeFormatter: (Date) -> String = { $0.formatted(date: .omitted, time: .shortened) }
    ) {
        let phase = Phase(rawValue: rawPhase) ?? .working
        self.phase = phase
        self.isPaused = isCountdownPaused
        self.palette = palette
        self.date = date

        let resolved = Self.resolve(Input(
            phase: phase,
            minutesRemaining: minutesRemaining,
            formattedLock: lockDate.map(timeFormatter),
            formattedUnlock: unlockDate.map(timeFormatter),
            dayMinutes: dayMinutes,
            countdownRange: countdownRange,
            isCountdownPaused: isCountdownPaused
        ))
        self.headline = resolved.headline
        self.headlineIsCountdown = resolved.headlineIsCountdown
        self.line = resolved.line
        self.sunHeight = resolved.sunHeight
        self.accessibilityLabel = resolved.accessibilityLabel
        self.liveCountdownRange = resolved.liveCountdownRange
        self.statusSymbol = resolved.statusSymbol
        self.skyMood = CurfewWidgetSkyMood(
            phase: phase, sunHeight: resolved.sunHeight, isPaused: isCountdownPaused
        )
    }

    private struct Input {
        let phase: Phase
        let minutesRemaining: Int
        let formattedLock: String?
        let formattedUnlock: String?
        let dayMinutes: Int
        let countdownRange: Range<Date>?
        let isCountdownPaused: Bool
    }

    private struct Resolved {
        let headline: String
        let headlineIsCountdown: Bool
        let line: String
        let sunHeight: Double?
        let accessibilityLabel: String
        let liveCountdownRange: ClosedRange<Date>?
        let statusSymbol: String
    }

    private static func resolve(_ input: Input) -> Resolved {
        switch input.phase {
        case .working, .warning:
            let minutes = max(0, input.minutesRemaining)
            let line = input.formattedLock.map { "until curfew at \($0)" } ?? "until curfew"
            let candidate = input.isCountdownPaused ? nil : input.countdownRange
            let liveRange = candidate.flatMap {
                $0.lowerBound < $0.upperBound ? $0.lowerBound ... $0.upperBound : nil
            }
            return Resolved(
                headline: countdown(minutes: minutes), headlineIsCountdown: true,
                line: line, sunHeight: min(1, Double(minutes) / Double(max(1, input.dayMinutes))),
                accessibilityLabel: "\(spokenDuration(minutes: minutes)) \(line).",
                liveCountdownRange: liveRange,
                statusSymbol: input.isCountdownPaused ? "pause.circle" : "sunset"
            )
        case .locked:
            let line = input.formattedUnlock.map { "Unlocks at \($0)" } ?? "Locked"
            return Resolved(
                headline: "That's the day.", headlineIsCountdown: false,
                line: line, sunHeight: nil, accessibilityLabel: "Locked. \(line).",
                liveCountdownRange: nil,
                statusSymbol: input.formattedUnlock == nil ? "moon.stars" : "sunrise"
            )
        case .released:
            let line = input.formattedUnlock.map { "Until \($0)" } ?? "No curfew tonight."
            return Resolved(
                headline: "Unlocked", headlineIsCountdown: false,
                line: line, sunHeight: 1, accessibilityLabel: "Unlocked. \(line).",
                liveCountdownRange: nil, statusSymbol: "lock.open"
            )
        case .dayOff:
            return Resolved(
                headline: "Day off", headlineIsCountdown: false,
                line: "No curfew today.", sunHeight: 1,
                accessibilityLabel: "Day off. No curfew today.",
                liveCountdownRange: nil, statusSymbol: "sun.max"
            )
        }
    }

    /// Hours and minutes as the app shows them: "2:30", "0:05".
    static func countdown(minutes: Int) -> String {
        let minutes = max(0, minutes)
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    static func spokenDuration(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        func unit(_ value: Int, _ name: String) -> String {
            "\(value) \(name)\(value == 1 ? "" : "s")"
        }
        switch (hours, rest) {
        case (0, _): return unit(rest, "minute")
        case (_, 0): return unit(hours, "hour")
        default: return "\(unit(hours, "hour")) \(unit(rest, "minute"))"
        }
    }
}

/// What the Control Center control renders for one moment, kept free of
/// WidgetKit so unit tests can cover every phase and live-countdown gate.
struct CurfewControlPresentation: Equatable {
    let label: String
    let symbolName: String
    let liveCountdownRange: ClosedRange<Date>?

    init(
        phase: String,
        minutesRemaining: Int,
        countdownRange: Range<Date>?,
        isCountdownPaused: Bool
    ) {
        switch phase {
        case "locked":
            self.label = "Locked"
            self.symbolName = "lock.fill"
            self.liveCountdownRange = nil
        case "released":
            self.label = "Unlocked"
            self.symbolName = "lock.open"
            self.liveCountdownRange = nil
        case "day_off":
            self.label = "Day off"
            self.symbolName = "sun.max"
            self.liveCountdownRange = nil
        default:
            self.label = CurfewWidgetPresentation.countdown(minutes: minutesRemaining)
            self.symbolName = "sun.horizon"
            if !isCountdownPaused,
               let range = countdownRange,
               range.lowerBound < range.upperBound {
                self.liveCountdownRange = range.lowerBound ... range.upperBound
            } else {
                self.liveCountdownRange = nil
            }
        }
    }
}

/// The widget's face for the small and medium sizes. In full-color mode the
/// countdown and status line form one tight lockup above Curfew's quiet
/// horizon ground; in tinted mode it switches to a clean native symbol-and-type
/// hierarchy.
struct CurfewWidgetFace: View {
    enum Size {
        case small
        case medium
    }

    let presentation: CurfewWidgetPresentation
    let size: Size
    var isFullColor = true
    var includesBackground = false

    private var isMedium: Bool {
        size == .medium
    }

    private var horizontalPadding: CGFloat {
        isMedium ? 18 : 14
    }

    var body: some View {
        ZStack {
            if includesBackground {
                CurfewWidgetSky(
                    mood: presentation.skyMood,
                    palette: presentation.palette,
                    date: presentation.date,
                    isMedium: isMedium,
                    isFullColor: isFullColor
                )
            }
            if isFullColor {
                fullColorContent
            } else {
                tintedContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private var fullColorContent: some View {
        GeometryReader { proxy in
            let groundHeight = proxy.size.height * HorizonGeometry.horizon
            let bottomPadding = groundHeight + (isMedium ? 12 : 10)
            let trailingPadding = max(
                horizontalPadding,
                proxy.size.width * (isMedium ? 0.24 : 0.28)
            )

            VStack(alignment: .leading, spacing: 0) {
                if presentation.isPaused {
                    pausedLabel
                        .padding(.top, isMedium ? 14 : 12)
                }
                Spacer(minLength: 4)
                lockup(fullColor: true)
                    .padding(.bottom, bottomPadding)
            }
            .padding(.leading, horizontalPadding)
            .padding(.trailing, trailingPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    private var tintedContent: some View {
        let padding: CGFloat = isMedium ? 18 : 16
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: presentation.statusSymbol)
                    .font(.system(size: isMedium ? 22 : 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .widgetAccentable()
                if presentation.isPaused {
                    Text("Paused")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            lockup(fullColor: false)
        }
        .padding(padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private var pausedLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: "pause.fill")
                .font(.system(size: 8.5, weight: .semibold))
            Text("Paused")
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(AtmospherePalette.warmWhite.opacity(0.90))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(AtmospherePalette.warmWhite.opacity(0.14), in: Capsule())
    }

    private func lockup(fullColor: Bool) -> some View {
        let spacing: CGFloat = presentation.headlineIsCountdown
            ? (isMedium ? -4 : -2)
            : 3
        return VStack(alignment: .leading, spacing: spacing) {
            headline(fullColor: fullColor)
            statusLine(fullColor: fullColor)
        }
    }

    @ViewBuilder
    private func headline(fullColor: Bool) -> some View {
        let countdownSize: CGFloat = isMedium ? 52 : 40
        let statementSize: CGFloat = isMedium ? 30 : 22
        let countdownFont = Font.system(size: countdownSize, weight: .semibold, design: .rounded)
        let textColor: Color = fullColor ? AtmospherePalette.warmWhite : .primary

        if let liveRange = presentation.liveCountdownRange {
            Text(timerInterval: liveRange, countsDown: true, showsHours: true)
                .font(countdownFont)
                .monospacedDigit()
                .tracking(-0.03 * countdownSize)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .modifier(WidgetAccentModifier(enabled: !fullColor))
        } else if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(countdownFont)
                .monospacedDigit()
                .tracking(-0.03 * countdownSize)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .modifier(WidgetAccentModifier(enabled: !fullColor))
        } else {
            Text(presentation.headline)
                .font(.system(size: statementSize, weight: .bold, design: .rounded))
                .foregroundStyle(textColor)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder
    private func statusLine(fullColor: Bool) -> some View {
        let fontSize: CGFloat = isMedium ? 13.5 : 11.5
        let color: Color = fullColor ? AtmospherePalette.warmWhite.opacity(0.92) : .secondary
        if isMedium {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: presentation.statusSymbol)
                    .font(.system(size: fontSize - 0.5, weight: .medium))
                Text(presentation.line)
                    .font(.system(size: fontSize, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            .foregroundStyle(color)
        } else {
            Text(presentation.line)
                .font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(2)
                .minimumScaleFactor(0.88)
        }
    }
}

private struct WidgetAccentModifier: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.widgetAccentable()
        } else {
            content
        }
    }
}

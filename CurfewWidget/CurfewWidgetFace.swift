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
        timeFormatter: (Date) -> String = { $0.formatted(date: .omitted, time: .shortened) }
    ) {
        let phase = Phase(rawValue: rawPhase) ?? .working
        self.phase = phase
        self.isPaused = isCountdownPaused
        self.palette = palette

        switch phase {
        case .working, .warning:
            let minutes = max(0, minutesRemaining)
            self.headline = Self.countdown(minutes: minutes)
            self.headlineIsCountdown = true
            self.line = lockDate.map { "until curfew at \(timeFormatter($0))" } ?? "until curfew"
            self.sunHeight = min(1, Double(minutes) / Double(max(1, dayMinutes)))
            self.accessibilityLabel = "\(Self.spokenDuration(minutes: minutes)) \(line)."
            if !isCountdownPaused,
               let range = countdownRange,
               range.lowerBound < range.upperBound {
                self.liveCountdownRange = range.lowerBound ... range.upperBound
            } else {
                self.liveCountdownRange = nil
            }
            self.statusSymbol = isCountdownPaused ? "pause.circle" : "sunset"
        case .locked:
            self.headline = "That's the day."
            self.headlineIsCountdown = false
            self.line = unlockDate.map { "Unlocks at \(timeFormatter($0))" } ?? "Locked"
            self.sunHeight = nil
            self.accessibilityLabel = "Locked. \(line)."
            self.liveCountdownRange = nil
            self.statusSymbol = unlockDate == nil ? "moon.stars" : "sunrise"
        case .released:
            self.headline = "Unlocked"
            self.headlineIsCountdown = false
            self.line = unlockDate.map { "Until \(timeFormatter($0))" } ?? "No curfew tonight."
            self.sunHeight = 1
            self.accessibilityLabel = "Unlocked. \(line)."
            self.liveCountdownRange = nil
            self.statusSymbol = "lock.open"
        case .dayOff:
            self.headline = "Day off"
            self.headlineIsCountdown = false
            self.line = "No curfew today."
            self.sunHeight = 1
            self.accessibilityLabel = "Day off. No curfew today."
            self.liveCountdownRange = nil
            self.statusSymbol = "sun.max"
        }

        self.skyMood = CurfewWidgetSkyMood(
            phase: phase,
            sunHeight: sunHeight,
            isPaused: isCountdownPaused
        )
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

/// The widget's face for the small and medium sizes, aligned with
/// ``CurfewWidgetSky`` so the headline sits above the horizon line and the
/// status line rests inside the dark ground band below it.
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
                    isMedium: isMedium,
                    isFullColor: isFullColor
                )
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private var content: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let groundHeight = height * CurfewWidgetSky.groundRatio
            let skyHeight = height - groundHeight

            VStack(spacing: 0) {
                skyZone(width: proxy.size.width)
                    .frame(height: skyHeight)
                groundZone
                    .frame(height: groundHeight)
            }
        }
    }

    private func skyZone(width: CGFloat) -> some View {
        let trailingClearance = isMedium ? width * 0.28 : 22
        return VStack(alignment: .leading, spacing: 0) {
            if presentation.isPaused {
                pausedBadge
                    .padding(.top, isMedium ? 14 : 12)
            }
            Spacer(minLength: 4)
            headline
                .padding(.bottom, isMedium ? 10 : 9)
        }
        .padding(.leading, horizontalPadding)
        .padding(.trailing, trailingClearance)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private var pausedBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "pause.fill")
                .font(.system(size: 8.5, weight: .bold))
            Text("Paused")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(isFullColor ? AtmospherePalette.warmWhite : .primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            isFullColor ? AtmospherePalette.warmWhite.opacity(0.18) : Color.primary.opacity(0.12),
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(
                isFullColor ? AtmospherePalette.warmWhite.opacity(0.28) : Color.primary
                    .opacity(0.20),
                lineWidth: 0.75
            )
        )
    }

    @ViewBuilder
    private var headline: some View {
        let countdownSize: CGFloat = isMedium ? 54 : 38
        let statementSize: CGFloat = isMedium ? 30 : 21
        let countdownFont = Font.system(size: countdownSize, weight: .semibold, design: .rounded)
        let textColor: Color = isFullColor ? AtmospherePalette.warmWhite : .primary
        let shadowColor: Color = isFullColor ? Color.black.opacity(0.24) : .clear

        if let liveRange = presentation.liveCountdownRange {
            Text(timerInterval: liveRange, countsDown: true, showsHours: true)
                .font(countdownFont)
                .monospacedDigit()
                .tracking(-0.02 * countdownSize)
                .foregroundStyle(textColor)
                .shadow(color: shadowColor, radius: 3, y: 1)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .modifier(WidgetAccentModifier(enabled: !isFullColor))
        } else if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(countdownFont)
                .monospacedDigit()
                .tracking(-0.02 * countdownSize)
                .foregroundStyle(textColor)
                .shadow(color: shadowColor, radius: 3, y: 1)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .modifier(WidgetAccentModifier(enabled: !isFullColor))
        } else {
            Text(presentation.headline)
                .font(.system(size: statementSize, weight: .semibold, design: .rounded))
                .foregroundStyle(textColor)
                .shadow(color: shadowColor, radius: 3, y: 1)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
    }

    private var groundZone: some View {
        let fontSize: CGFloat = isMedium ? 13 : 11.5
        return HStack(spacing: 5) {
            Image(systemName: presentation.statusSymbol)
                .font(.system(size: fontSize - 0.5, weight: .semibold))
            Text(presentation.line)
                .font(.system(size: fontSize, weight: .medium, design: .rounded))
                .lineLimit(isMedium ? 1 : 2)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(
            isFullColor ? AtmospherePalette.warmWhite.opacity(0.94) : .secondary
        )
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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

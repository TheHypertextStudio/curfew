import SwiftUI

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
        timeFormatter: (Date) -> String = { $0.formatted(date: .omitted, time: .shortened) }
    ) {
        let phase = Phase(rawValue: rawPhase) ?? .working
        switch phase {
        case .working, .warning:
            let minutes = max(0, minutesRemaining)
            let countdown = Self.countdown(minutes: minutes)
            self.headline = countdown
            self.headlineIsCountdown = true
            if let lockDate {
                self.line = "until curfew at \(timeFormatter(lockDate))"
            } else {
                self.line = "until curfew"
            }
            self.sunHeight = min(1, Double(minutes) / Double(max(1, dayMinutes)))
            self.accessibilityLabel = "\(Self.spokenDuration(minutes: minutes)) \(line)."
            if !isCountdownPaused,
               let range = countdownRange,
               range.lowerBound < range.upperBound {
                self.liveCountdownRange = range.lowerBound ... range.upperBound
            } else {
                self.liveCountdownRange = nil
            }
        case .locked:
            self.headline = "That's the day."
            self.headlineIsCountdown = false
            self.line = unlockDate.map { "Unlocks at \(timeFormatter($0))" } ?? "Locked"
            self.sunHeight = nil
            self.accessibilityLabel = "Locked. \(line)."
            self.liveCountdownRange = nil
        case .released:
            self.headline = "Unlocked"
            self.headlineIsCountdown = false
            self.line = unlockDate.map { "Until \(timeFormatter($0))" } ?? "No curfew tonight."
            self.sunHeight = 1
            self.accessibilityLabel = "Unlocked. \(line)."
            self.liveCountdownRange = nil
        case .dayOff:
            self.headline = "Day off"
            self.headlineIsCountdown = false
            self.line = "No curfew today."
            self.sunHeight = 1
            self.accessibilityLabel = "Day off. No curfew today."
            self.liveCountdownRange = nil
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

/// The app's ember accent. The widget cannot import the app's theme, so the
/// two values are repeated here and kept identical to `CurfewTheme.accent`.
enum CurfewWidgetPalette {
    static let ember = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return dark
            ? NSColor(srgbRed: 0.800, green: 0.545, blue: 0.408, alpha: 1)
            : NSColor(srgbRed: 0.608, green: 0.310, blue: 0.188, alpha: 1)
    })
}

/// A sun over a line. The sun sits lower as curfew nears and is gone while
/// this Mac is locked, leaving only the line. Uses pure SwiftUI shapes rather
/// than `Canvas` so WidgetKit archives each timeline entry quickly.
struct CurfewHorizonGlyph: View {
    let sunHeight: Double?

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let lineY = height * 0.78
            let lineWidth = max(1.5, height * 0.06)
            let radius = height * 0.22
            let lowest = lineY - radius * 0.35
            let highest = radius + lineWidth
            let clipHeight = max(0, lineY - lineWidth / 2)

            ZStack(alignment: .topLeading) {
                if let sunHeight {
                    let centerY = lowest - (lowest - highest) * sunHeight
                    Circle()
                        .fill(CurfewWidgetPalette.ember)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: width / 2, y: centerY)
                        .frame(width: width, height: clipHeight, alignment: .top)
                        .clipped()
                }
                Capsule(style: .continuous)
                    .fill(.secondary)
                    .frame(width: width, height: lineWidth)
                    .position(x: width / 2, y: lineY)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The widget's face for the small and medium sizes.
struct CurfewWidgetFace: View {
    enum Size {
        case small
        case medium
    }

    let presentation: CurfewWidgetPresentation
    let size: Size

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            CurfewHorizonGlyph(sunHeight: presentation.sunHeight)
                .frame(width: 64, height: 40)
            Spacer(minLength: 6)
            headline(.largeTitle)
            Text(presentation.line)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private var medium: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Spacer(minLength: 0)
                headline(.system(size: 48, weight: .semibold, design: .rounded), scales: true)
                Text(presentation.line)
                    .font(.headline.weight(.regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            CurfewHorizonGlyph(sunHeight: presentation.sunHeight)
                .frame(width: 112, height: 72)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    @ViewBuilder
    private func headline(_ style: Font, scales: Bool = false) -> some View {
        let countdownFont = scales ? style : .system(.largeTitle, design: .rounded)
            .weight(.semibold)
        if let liveRange = presentation.liveCountdownRange {
            Text(timerInterval: liveRange, countsDown: true, showsHours: true)
                .font(countdownFont)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        } else if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(countdownFont)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        } else {
            Text(presentation.headline)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
    }
}

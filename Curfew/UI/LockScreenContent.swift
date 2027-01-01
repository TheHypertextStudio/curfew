import CurfewAtmosphere
import CurfewKit
import Foundation

/// What the lock says right now, from the restriction status and the voice
/// pack. Pure, so tests read the words without SwiftUI.
struct LockScreenContent: Equatable {
    let headline: String
    let line: String?
    let symbol: HorizonSymbol
    let isLeadIn: Bool
    /// One sentence for VoiceOver as the lock appears.
    let accessibilitySummary: String

    /// Returns true when the lock screen's unlock line belongs on the main
    /// resting surface. By default a normal scheduled lock stays minimal and
    /// reveals the unlock time on hover, keyboard interaction, or inside the
    /// override composer.
    static func showsUnlockLineAtRest(
        status: RestRestrictionStatus,
        isLeadIn: Bool,
        showsUnlockTimeAtRest: Bool,
        isInteracting: Bool
    ) -> Bool {
        if isLeadIn || showsUnlockTimeAtRest || isInteracting {
            return true
        }
        return switch status {
        case .stillLocked, .unknown:
            true
        case .lockedUntil, .released:
            false
        }
    }

    static func resolve(
        status: RestRestrictionStatus, now: Date, leadMinutes: Int, voice: VoicePack
    ) -> LockScreenContent {
        switch status {
        case .lockedUntil(let unlock):
            let seconds = unlock.timeIntervalSince(now)
            if leadMinutes > 0, seconds <= TimeInterval(leadMinutes) * 60 {
                let minutes = Int((seconds / 60).rounded(.up))
                return LockScreenContent(
                    headline: voice.leadInHeadline, line: voice.unlocksIn(minutes: minutes),
                    symbol: .sunrise, isLeadIn: true,
                    accessibilitySummary: voice.leadInSummary(minutes: minutes)
                )
            }
            return LockScreenContent(
                headline: voice.lockedHeadline, line: voice.unlocksAt(unlock), symbol: .locked,
                isLeadIn: false, accessibilitySummary: voice.lockedSummary(until: unlock)
            )
        case .stillLocked:
            return LockScreenContent(
                headline: voice.lockedHeadline, line: voice.unlockPassed, symbol: .locked,
                isLeadIn: false, accessibilitySummary: voice.unlockPassed
            )
        case .unknown:
            return LockScreenContent(
                headline: voice.lockedHeadline, line: voice.unlockUnknown, symbol: .locked,
                isLeadIn: false, accessibilitySummary: voice.unlockUnknown
            )
        case .released:
            return LockScreenContent(
                headline: voice.released, line: nil, symbol: .override, isLeadIn: false,
                accessibilitySummary: voice.released
            )
        }
    }
}

/// Accessibility-driven visual tuning for the lock screen.
struct LockoutVisualConfiguration: Equatable {
    /// When `false`, moves are replaced by short fades.
    var animateBackground: Bool
    /// When `true`, translucent panels switch to solid fills.
    var usesSolidPanels: Bool

    static func resolve(
        reduceMotion: Bool,
        reduceTransparency: Bool
    ) -> LockoutVisualConfiguration {
        LockoutVisualConfiguration(
            animateBackground: !reduceMotion,
            usesSolidPanels: reduceTransparency
        )
    }
}

/// The clock's numerals and day period, ordered from locale-aware
/// `Date.FormatStyle.attributed` runs so leading-period locales (such as
/// Japanese or Arabic) keep the day period before the numerals.
enum LockClockText {
    struct Segment: Equatable {
        let text: String
        let isPeriod: Bool
    }

    static func parts(_ date: Date, locale: Locale = .autoupdatingCurrent) -> [Segment] {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        let attributed = style.attributedStyle.format(date)
        var numeralBuffer = ""
        var segments: [Segment] = []

        func flushNumerals() {
            let trimmed = numeralBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                segments.append(Segment(text: trimmed, isPeriod: false))
            }
            numeralBuffer = ""
        }

        for run in attributed.runs {
            let text = String(attributed[run.range].characters)
            if run.dateField == .amPM {
                flushNumerals()
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    segments.append(Segment(text: trimmed, isPeriod: true))
                }
            } else {
                numeralBuffer += text
            }
        }
        flushNumerals()
        return segments
    }

    static func numerals(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        parts(date, locale: locale)
            .first(where: { !$0.isPeriod })?.text ?? date.formatted(
                Date.FormatStyle.dateTime.hour(.defaultDigits(amPM: .omitted))
                    .minute(.twoDigits).locale(locale)
            )
    }

    static func period(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String? {
        parts(date, locale: locale).first(where: \.isPeriod)?.text
    }
}

import CurfewKit
import Foundation

/// Resolved voice pack driving desktop widget and Control Center copy.
enum CurfewWidgetVoice: String, CaseIterable, Sendable {
    case standard
    case gentle
    case playful
    case minimal

    init(_ appVoice: RestAppearancePreferences.Voice) {
        switch appVoice {
        case .standard: self = .standard
        case .gentle: self = .gentle
        case .playful: self = .playful
        }
    }
}

/// Per-widget voice override stored by Edit Widget configuration.
enum CurfewWidgetVoiceChoice: String, CaseIterable, Sendable {
    case matchApp
    case standard
    case gentle
    case playful
    case minimal

    func resolved(appVoice: RestAppearancePreferences.Voice) -> CurfewWidgetVoice {
        switch self {
        case .matchApp: CurfewWidgetVoice(appVoice)
        case .standard: .standard
        case .gentle: .gentle
        case .playful: .playful
        case .minimal: .minimal
        }
    }
}

/// Localized widget copy for each voice pack and phase. Kept separate from
/// `CurfewWidgetPresentation` so both files stay focused and under length caps.
enum CurfewWidgetVoiceCopy {
    static func activeLine(
        voice: CurfewWidgetVoice,
        isWarning: Bool,
        formattedLock: String?,
        locale: Locale
    ) -> String {
        switch voice {
        case .standard:
            return standardActiveLine(formattedLock: formattedLock, locale: locale)
        case .gentle:
            if isWarning, let time = formattedLock {
                return CurfewWidgetStrings.string(
                    "Wind down by \(time)",
                    locale: locale,
                    comment: "Gentle warning status line naming today's curfew time."
                )
            }
            return standardActiveLine(formattedLock: formattedLock, locale: locale)
        case .playful:
            if isWarning, let time = formattedLock {
                return CurfewWidgetStrings.string(
                    "Save your work by \(time)",
                    locale: locale,
                    comment: "Playful warning status line naming today's curfew time."
                )
            }
            return standardActiveLine(formattedLock: formattedLock, locale: locale)
        case .minimal:
            return formattedLock ?? CurfewWidgetStrings.string(
                "Curfew",
                locale: locale,
                comment: "Minimal status line when curfew clock time is unavailable."
            )
        }
    }

    static func lockedHeadline(
        voice: CurfewWidgetVoice,
        customHeadline: String?,
        locale: Locale
    ) -> String {
        if let trimmed = customHeadline?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmed.isEmpty {
            return trimmed
        }
        return switch voice {
        case .standard, .playful:
            CurfewWidgetStrings.string(
                "Still up, are we?",
                locale: locale,
                comment: "Widget headline while the Mac is locked."
            )
        case .gentle:
            CurfewWidgetStrings.string(
                "Rest well",
                locale: locale,
                comment: "Gentle widget headline while locked."
            )
        case .minimal:
            VoicePack.standard.menuLocked
        }
    }

    static func lockedLine(
        voice: CurfewWidgetVoice,
        formattedUnlock: String?,
        locale: Locale
    ) -> String {
        guard let time = formattedUnlock else {
            return VoicePack.standard.menuLocked
        }
        return switch voice {
        case .standard:
            CurfewWidgetStrings.string(
                "Unlocks at \(time)",
                locale: locale,
                comment: "Widget status line naming morning unlock time."
            )
        case .gentle, .playful:
            CurfewWidgetStrings.string(
                "Back at \(time)",
                locale: locale,
                comment: "Warm widget status line naming morning unlock time."
            )
        case .minimal:
            time
        }
    }

    static func releasedCopy(
        voice: CurfewWidgetVoice,
        formattedUnlock: String?,
        locale: Locale
    ) -> (headline: String, line: String) {
        let headline = releasedHeadline(voice: voice, locale: locale)
        guard let time = formattedUnlock else {
            let fallback = CurfewWidgetStrings.string(
                "No curfew tonight.",
                locale: locale,
                comment: "Widget status line when released with no curfew tonight."
            )
            return (headline, voice == .minimal ? "—" : fallback)
        }
        return (headline, releasedLine(voice: voice, time: time, locale: locale))
    }

    private static func releasedHeadline(voice: CurfewWidgetVoice, locale: Locale) -> String {
        switch voice {
        case .standard:
            CurfewWidgetStrings.string(
                "Unlocked",
                locale: locale,
                comment: "Widget headline while released past curfew."
            )
        case .gentle:
            CurfewWidgetStrings.string(
                "Take care",
                locale: locale,
                comment: "Gentle widget headline while released past curfew."
            )
        case .playful:
            CurfewWidgetStrings.string(
                "One more",
                locale: locale,
                comment: "Playful widget headline while released past curfew."
            )
        case .minimal:
            CurfewWidgetStrings.string(
                "Open",
                locale: locale,
                comment: "Minimal widget headline while released past curfew."
            )
        }
    }

    private static func releasedLine(
        voice: CurfewWidgetVoice,
        time: String,
        locale: Locale
    ) -> String {
        switch voice {
        case .standard:
            CurfewWidgetStrings.string(
                "Until \(time)",
                locale: locale,
                comment: "Widget status line naming when a release ends."
            )
        case .gentle:
            CurfewWidgetStrings.string(
                "Open until \(time)",
                locale: locale,
                comment: "Gentle widget status line naming when a release ends."
            )
        case .playful:
            CurfewWidgetStrings.string(
                "Until \(time) sharp.",
                locale: locale,
                comment: "Playful widget status line naming when a release ends."
            )
        case .minimal:
            time
        }
    }

    static func dayOffCopy(
        voice: CurfewWidgetVoice,
        locale: Locale
    ) -> (headline: String, line: String) {
        switch voice {
        case .standard:
            (CopyDeck.Phase.dayOff, VoicePack.standard.noCurfewToday)
        case .gentle:
            (
                CurfewWidgetStrings.string(
                    "Easy day",
                    locale: locale,
                    comment: "Gentle widget headline on a day off."
                ),
                CurfewWidgetStrings.string(
                    "Nothing scheduled today.",
                    locale: locale,
                    comment: "Gentle widget status line on a day off."
                )
            )
        case .playful:
            (
                CurfewWidgetStrings.string(
                    "Off duty",
                    locale: locale,
                    comment: "Playful widget headline on a day off."
                ),
                VoicePack.standard.noCurfewToday
            )
        case .minimal:
            (
                CurfewWidgetStrings.string(
                    "Off",
                    locale: locale,
                    comment: "Minimal widget headline on a day off."
                ),
                "—"
            )
        }
    }

    private static func standardActiveLine(formattedLock: String?, locale: Locale) -> String {
        formattedLock.map {
            CurfewWidgetStrings.string(
                "until curfew at \($0)",
                locale: locale,
                comment: "Widget status line naming today's curfew time."
            )
        } ?? CurfewWidgetStrings.string(
            "until curfew",
            locale: locale,
            comment: "Widget status line when curfew clock time is unavailable."
        )
    }
}

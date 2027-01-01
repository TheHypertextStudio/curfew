import AppIntents
import CurfewKit
import WidgetKit

/// Per-widget sky palette override exposed in Edit Widget.
enum CurfewWidgetPaletteOption: String, AppEnum, Sendable {
    case matchApp
    case sundown
    case warmAmber
    case coolTwilight
    case kyoto
    case pacificFog
    case forest
    case eclipse
    case aurora

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sky Palette"

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .matchApp: "Match app",
        .sundown: "Sundown",
        .warmAmber: "Desert",
        .coolTwilight: "Polar",
        .kyoto: "Kyoto",
        .pacificFog: "Coast",
        .forest: "Forest",
        .eclipse: "Eclipse",
        .aurora: "Aurora"
    ]

    var choice: CurfewWidgetPaletteChoice {
        switch self {
        case .matchApp: .matchApp
        case .sundown: .sundown
        case .warmAmber: .warmAmber
        case .coolTwilight: .coolTwilight
        case .kyoto: .kyoto
        case .pacificFog: .pacificFog
        case .forest: .forest
        case .eclipse: .eclipse
        case .aurora: .aurora
        }
    }

    func resolvedPalette(
        appPalette: RestAppearancePreferences.Palette
    ) -> RestAppearancePreferences.Palette {
        choice.resolvedPalette(appPalette: appPalette)
    }
}

/// Configuration intent allowing each desktop widget to mirror the app's sky
/// palette or pin its own palette.
struct CurfewWidgetConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Curfew"
    static let description = IntentDescription("Choose the sky palette for this Curfew widget.")

    @Parameter(title: "Sky Palette", default: .matchApp)
    var palette: CurfewWidgetPaletteOption
}

/// Sandbox-safe action for the Medium warning pill and Control Center button.
/// Opens Today in Curfew via a flavor-scoped URL so the user confirms any
/// extension using the app's hold-to-confirm control with no auto-approve path.
struct WidgetRequestExtensionIntent: AppIntent {
    static let title: LocalizedStringResource = "More time"
    static let description = IntentDescription("Opens Curfew to ask for more time before curfew.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(CurfewWidgetActionURL.moreTimeURL(for: .current)))
    }
}

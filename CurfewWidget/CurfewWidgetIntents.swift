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
        .kyoto: DisplayRepresentation(title: "Kyoto", subtitle: "Curfew Plus"),
        .pacificFog: DisplayRepresentation(title: "Coast", subtitle: "Curfew Plus"),
        .forest: DisplayRepresentation(title: "Forest", subtitle: "Curfew Plus"),
        .eclipse: DisplayRepresentation(title: "Eclipse", subtitle: "Curfew Plus"),
        .aurora: DisplayRepresentation(title: "Aurora", subtitle: "Curfew Plus")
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

/// Per-widget voice override exposed in Edit Widget.
enum CurfewWidgetVoiceOption: String, AppEnum, Sendable {
    case matchApp
    case standard
    case gentle
    case playful
    case minimal

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Voice"

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .matchApp: "Match app",
        .standard: "Standard",
        .gentle: "Gentle",
        .playful: "Playful",
        .minimal: "Minimal"
    ]

    var choice: CurfewWidgetVoiceChoice {
        switch self {
        case .matchApp: .matchApp
        case .standard: .standard
        case .gentle: .gentle
        case .playful: .playful
        case .minimal: .minimal
        }
    }
}

/// Per-widget visual style exposed in Edit Widget.
enum CurfewWidgetFaceOption: String, AppEnum, Sendable {
    case horizon
    case studio
    case broadsheet
    case orbital

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .horizon: "Horizon",
        .studio: DisplayRepresentation(title: "Studio", subtitle: "Curfew Plus"),
        .broadsheet: DisplayRepresentation(title: "Broadsheet", subtitle: "Curfew Plus"),
        .orbital: DisplayRepresentation(title: "Orbital", subtitle: "Curfew Plus")
    ]

    var style: CurfewWidgetFaceStyle {
        switch self {
        case .horizon: .horizon
        case .studio: .studio
        case .broadsheet: .broadsheet
        case .orbital: .orbital
        }
    }
}

/// Configuration intent allowing each desktop widget to pick its face, sky
/// palette, and voice pack independently.
struct CurfewWidgetConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Curfew"
    static let description = IntentDescription(
        "Choose the style, sky palette, and voice for this widget."
    )

    @Parameter(title: "Style", default: .horizon)
    var face: CurfewWidgetFaceOption

    @Parameter(title: "Sky Palette", default: .matchApp)
    var palette: CurfewWidgetPaletteOption

    @Parameter(title: "Voice", default: .matchApp)
    var voice: CurfewWidgetVoiceOption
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

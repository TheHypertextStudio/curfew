import CurfewKit
import SwiftUI
import WidgetKit

/// WidgetKit bundle entry point: the desktop timeline widget and the Control
/// Center controls.
@main
struct CurfewWidgetBundle: WidgetBundle {
    var body: some Widget {
        CurfewWidget()
        CurfewControlWidget()
        CurfewMoreTimeControlWidget()
    }
}

/// The time left until curfew, and the curfew time.
struct CurfewWidget: Widget {
    /// Stable widget identifier. Used by `WidgetCenter` to reload
    /// timelines from the host app.
    let kind = CurfewWidgetIdentity.kind

    /// `AppIntentConfiguration` allowing per-widget sky palette overrides.
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: CurfewWidgetConfigurationIntent.self,
            provider: CurfewWidgetProvider()
        ) { entry in
            CurfewWidgetView(entry: entry)
        }
        .configurationDisplayName(
            CurfewWidgetStrings.string("Curfew", comment: "Widget gallery display name.")
        )
        .description(
            CurfewWidgetStrings.string(
                "Time left until curfew.",
                comment: "Widget gallery description."
            )
        )
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Preview

#Preview(as: .systemSmall) {
    CurfewWidget()
} timeline: {
    CurfewWidgetEntry.placeholder
}

import CurfewKit
import SwiftUI

/// Developer-only assistant diagnostics under Settings → Advanced.
struct SettingsAdvancedPanel: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if SettingsDeveloperDetail.isVisible {
            assistantDiagnosticsPanel
        }
    }

    private var assistantDiagnosticsPanel: some View {
        @Bindable var model = model
        return SettingsGroup("Assistant diagnostics", footer: "Most assistants don't need this.") {
            SettingsToggleRow(
                title: "Local HTTP server",
                detail: "For MCP clients that can't launch the bundled server. "
                    + "Listens on 127.0.0.1 only.",
                isOn: $model.settings.mcpHTTPEnabled
            )
            if model.settings.mcpHTTPEnabled {
                SettingsRow(title: "Port", detail: "Restart Curfew to apply a change.") {
                    TextField("9847", value: $model.settings.mcpHTTPPort, format: .number)
                        .labelsHidden()
                        .frame(width: 80)
                }
                .transition(.opacity)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.settings.mcpHTTPEnabled
        )
    }
}

/// The first thing to do while setup is unfinished. Once setup is finished
/// the way back is the verdict card's "Review setup…" button instead.
struct SettingsSetupPanel: View {
    @Environment(CurfewAppModel.self) private var model
    var prominent = false

    var body: some View {
        SettingsGroup("Setup") {
            SettingsActionRow(
                title: "Not finished",
                detail: "Choose your hours and let Curfew lock this Mac.",
                tone: .warning,
                actionTitle: "Continue setup…",
                identifier: "settings-setup-action",
                prominent: prominent
            ) {
                model.showGettingStarted()
            }
        }
    }
}

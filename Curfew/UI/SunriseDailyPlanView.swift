import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Renders the optional Docket `day_start` directive step inside Sunrise.
struct SunriseDailyPlanView<Actions: View>: View {
    @Environment(CurfewAppModel.self) private var model
    let isPreview: Bool
    let isRequired: Bool
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            switch model.sunriseRuntime.docketDirectiveState {
            case .idle, .loading:
                loadingBody
            case .connected(let directive) where directive.isDayStartOpen:
                openBody(directive)
            case .connected(let directive):
                holdingBody(directive)
            case .notConnected:
                notConnectedBody
            case .unavailable(let message):
                unavailableBody(message)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sunrise-daily-plan")
    }

    @ViewBuilder
    private var loadingBody: some View {
        Text("Checking today's plan in Docket…")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
        HStack(spacing: CurfewSpacing.medium) {
            checkAgainButton
            actions()
        }
    }

    @ViewBuilder
    private func openBody(_ directive: DocketDirective) -> some View {
        Text(openHeading(directive))
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
            .fixedSize(horizontal: false, vertical: true)
        ForEach(Array(directive.plan.prefix(4).enumerated()), id: \.offset) { _, item in
            Text("• \(item.title)")
                .sundownFont(.body, size: 16)
                .foregroundStyle(SundownPalette.supportingText)
                .lineLimit(1)
        }
        actions()
    }

    @ViewBuilder
    private func holdingBody(_ directive: DocketDirective) -> some View {
        Text("Commit today's plan before starting.")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
            .fixedSize(horizontal: false, vertical: true)
        if !directive.reason.isEmpty {
            Text(directive.reason)
                .sundownFont(.body, size: 15)
                .foregroundStyle(SundownPalette.supportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: CurfewSpacing.large) {
            Button("Open Docket") {
                NSWorkspace.shared.open(DocketServiceEndpoints.current.webOrigin)
            }
            .buttonStyle(.plain)
            .sundownFont(.button, size: 15)
            .foregroundStyle(SundownPalette.warmWhite)
            .accessibilityIdentifier("sunrise-open-docket")
            checkAgainButton
            actions()
        }
        .coveringControl()
    }

    @ViewBuilder
    private var notConnectedBody: some View {
        Text("Docket isn't connected.")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
        Text("Connect Docket in Settings to hold Sunrise until today's plan is ready.")
            .sundownFont(.body, size: 15)
            .foregroundStyle(SundownPalette.supportingText)
        fallbackRow
    }

    @ViewBuilder
    private func unavailableBody(_ message: String) -> some View {
        Text("Couldn't check today's plan.")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
        Text(message)
            .sundownFont(.body, size: 15)
            .foregroundStyle(SundownPalette.supportingText)
        fallbackRow
    }

    private var checkAgainButton: some View {
        Button("Check again") {
            guard !isPreview else { return }
            Task { await model.refreshSunriseDirective() }
        }
        .buttonStyle(.plain)
        .sundownFont(.button, size: 15)
        .foregroundStyle(SundownPalette.supportingText)
        .accessibilityIdentifier("sunrise-check-docket")
    }

    private var fallbackRow: some View {
        HStack(spacing: CurfewSpacing.large) {
            Button("Retry") {
                guard !isPreview else { return }
                Task { await model.refreshSunriseDirective() }
            }
            .buttonStyle(.plain)
            .sundownFont(.button, size: 15)
            .foregroundStyle(SundownPalette.supportingText)
            if isRequired, !model.sunriseRuntime.docketFallbackAcknowledged {
                Button("Continue without Docket") {
                    guard !isPreview else { return }
                    model.acknowledgeDocketFallback()
                }
                .buttonStyle(.plain)
                .sundownFont(.button, size: 15)
                .foregroundStyle(SundownPalette.warmWhite)
                .accessibilityIdentifier("sunrise-docket-fallback")
            }
            actions()
        }
        .coveringControl()
    }

    private func openHeading(_ directive: DocketDirective) -> String {
        let count = directive.plan.count
        if count == 0 {
            return "Today's plan is open."
        }
        return count == 1
            ? "1 item planned for today."
            : "\(count) items planned for today."
    }
}

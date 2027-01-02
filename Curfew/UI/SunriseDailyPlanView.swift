import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Renders the optional external daily-plan gate step inside Sunrise.
struct SunriseDailyPlanView<Actions: View>: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isPreview: Bool
    let isRequired: Bool
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            switch model.sunriseRuntime.planGateStatus {
            case .idle, .checking:
                checkingBody
            case .resolved(let snapshot) where snapshot.isOpen:
                openBody(snapshot)
            case .resolved(let snapshot):
                holdingBody(snapshot)
            case .unconfigured:
                unconfiguredBody
            case .unavailable(let message):
                unavailableBody(message)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.sunriseRuntime.planGateStatus
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.sunriseRuntime.planGateFallbackAcknowledged
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sunrise-daily-plan")
    }

    @ViewBuilder
    private var checkingBody: some View {
        Text("Checking today's plan…")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
        HStack(spacing: CurfewSpacing.medium) {
            checkAgainButton
            actions()
        }
    }

    @ViewBuilder
    private func openBody(_ snapshot: SunrisePlanGateSnapshot) -> some View {
        Text(openHeading(snapshot))
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
            .fixedSize(horizontal: false, vertical: true)
        ForEach(Array(snapshot.items.prefix(4).enumerated()), id: \.offset) { _, item in
            Text("• \(item.title)")
                .sundownFont(.body, size: 16)
                .foregroundStyle(SundownPalette.supportingText)
                .lineLimit(1)
        }
        actions()
    }

    @ViewBuilder
    private func holdingBody(_ snapshot: SunrisePlanGateSnapshot) -> some View {
        Text("Commit today's plan before starting.")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
            .fixedSize(horizontal: false, vertical: true)
        if !snapshot.summary.isEmpty {
            Text(snapshot.summary)
                .sundownFont(.body, size: 15)
                .foregroundStyle(SundownPalette.supportingText)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: CurfewSpacing.large) {
            if let actionTitle = snapshot.actionTitle, let actionURL = snapshot.actionURL {
                Button(actionTitle) {
                    NSWorkspace.shared.open(actionURL)
                }
                .buttonStyle(.plain)
                .sundownFont(.button, size: 15)
                .foregroundStyle(SundownPalette.warmWhite)
                .accessibilityIdentifier("sunrise-open-plan-provider")
            }
            checkAgainButton
            actions()
        }
        .coveringControl()
    }

    @ViewBuilder
    private var unconfiguredBody: some View {
        Text("No daily plan provider is connected.")
            .sundownFont(.title, size: 28)
            .foregroundStyle(SundownPalette.warmWhite)
        Text(
            "Add a daily plan plugin in Curfew's Plugins folder, or continue without checking today's plan."
        )
        .sundownFont(.body, size: 15)
        .foregroundStyle(SundownPalette.supportingText)
        .fixedSize(horizontal: false, vertical: true)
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
            Task { await model.refreshSunrisePlanGate() }
        }
        .buttonStyle(.plain)
        .sundownFont(.button, size: 15)
        .foregroundStyle(SundownPalette.supportingText)
        .accessibilityIdentifier("sunrise-check-plan-gate")
    }

    private var fallbackRow: some View {
        HStack(spacing: CurfewSpacing.large) {
            Button("Retry") {
                guard !isPreview else { return }
                Task { await model.refreshSunrisePlanGate() }
            }
            .buttonStyle(.plain)
            .sundownFont(.button, size: 15)
            .foregroundStyle(SundownPalette.supportingText)
            if isRequired, !model.sunriseRuntime.planGateFallbackAcknowledged {
                Button("Continue without plan check") {
                    guard !isPreview else { return }
                    model.acknowledgePlanGateFallback()
                }
                .buttonStyle(.plain)
                .sundownFont(.button, size: 15)
                .foregroundStyle(SundownPalette.warmWhite)
                .transition(.opacity)
                .accessibilityIdentifier("sunrise-plan-gate-fallback")
            }
            actions()
        }
        .coveringControl()
    }

    private func openHeading(_ snapshot: SunrisePlanGateSnapshot) -> String {
        let count = snapshot.items.count
        if count == 0 {
            return "Today's plan is open."
        }
        return count == 1
            ? "1 item planned for today."
            : "\(count) items planned for today."
    }
}

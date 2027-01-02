import AppKit
import CurfewAtmosphere
import CurfewKit
import Observation
import SwiftUI

/// What the blocked-app notice shows and what its buttons do. The enforcer
/// fills it each time it turns an app away.
@MainActor
@Observable
final class WorkBlockBlockedState {
    var appName = ""
    var appIcon: NSImage?
    var bundleID = ""
    var blockTitle = ""
    var canRequestBreak = true
    var kind: WorkBlockBlockedKind = .app
    /// The judge's answer when it, not the list, turned the app away.
    var verdict: WorkBlockVerdict?
    var reason = ""
    var onAdd: (String) -> Void = { _ in }
    var onBreak: () -> Void = {}
    var onDismiss: () -> Void = {}

    var title: String {
        switch kind {
        case .app, .otherBrowser: "\(appName) is blocked during this work block"
        case .chromeProfile: "This Chrome profile is blocked during this work block"
        }
    }

    /// Nil when a reason cannot let this app through.
    var reasonPrompt: String? {
        kind == .app ? "To allow it until the block ends, give a reason." : nil
    }

    var explanation: String? {
        switch kind {
        case .app: nil
        case .otherBrowser: "Use Chrome for websites during a work block."
        case .chromeProfile: "Install the Curfew extension in this profile, or use a profile that has it."
        }
    }

    var reasonIsLongEnough: Bool {
        reason.trimmingCharacters(in: .whitespacesAndNewlines).count
            >= WorkBlockCoordinator.minimumReasonLength
    }
}

/// The notice an app gets instead of the screen during a work block. It names
/// the app and the block, and offers the two ways through: say why this app
/// belongs to the work, or spend the block's one break.
struct WorkBlockBlockedView: View {
    @Bindable var state: WorkBlockBlockedState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var reasonFocused: Bool

    static let width: CGFloat = 440
    private static let text = SundownPalette.warmWhite

    var body: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.large) {
            header
            if state.reasonPrompt != nil {
                reasonField
                    .transition(.opacity)
            } else if let explanation = state.explanation {
                Text(explanation)
                    .sundownFont(.strong, size: 13)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            actions
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: state.kind
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: state.reasonIsLongEnough
        )
        .foregroundStyle(Self.text)
        .padding(CurfewSpacing.xLarge)
        .frame(width: Self.width, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
                .fill(HorizonGlassLook.solidFill)
                .overlay {
                    RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
                        .strokeBorder(Self.text.opacity(0.12), lineWidth: 1)
                }
        }
        .overlay(alignment: .topTrailing) {
            WarningNoticeView.closeButton(action: state.onDismiss)
                .padding(WarningNoticeView.closeInset)
        }
        .onAppear { reasonFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("work-block-blocked")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: CurfewSpacing.medium) {
            Group {
                if let icon = state.appIcon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed").resizable().scaledToFit()
                }
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CurfewSpacing.xSmall) {
                Text(state.title)
                    .sundownFont(.title, size: 19)
                    .fixedSize(horizontal: false, vertical: true)
                Text(state.blockTitle)
                    .sundownFont(.body, size: 13)
                    .foregroundStyle(SundownPalette.supportingText)
            }
            .padding(.trailing, CurfewSpacing.large)
        }
    }

    private var reasonField: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.small) {
            Text(state.reasonPrompt ?? "")
                .sundownFont(.strong, size: 13)
                .fixedSize(horizontal: false, vertical: true)
            TextField(
                "",
                text: $state.reason,
                prompt: Text("Reason")
                    .foregroundStyle(Self.text.opacity(0.4))
            )
            .textFieldStyle(.plain)
            .sundownFont(.body, size: 13)
            .focused($reasonFocused)
            .padding(.horizontal, CurfewSpacing.medium)
            .padding(.vertical, CurfewSpacing.small)
            .background(
                RoundedRectangle(cornerRadius: CurfewRadius.control, style: .continuous)
                    .fill(Self.text.opacity(0.08))
            )
            .onSubmit(add)
            .accessibilityLabel("Reason")
            .accessibilityIdentifier("work-block-reason")
        }
    }

    private var actions: some View {
        HStack(spacing: CurfewSpacing.large) {
            if state.reasonPrompt != nil {
                Button("Allow temporarily", action: add)
                    .buttonStyle(.horizonGlassProminent)
                    .disabled(!state.reasonIsLongEnough)
                    .accessibilityIdentifier("work-block-add")
            }
            Button(
                state.canRequestBreak ? "Take a 15-minute break" : "Break already used",
                action: state.onBreak
            )
            .buttonStyle(.plain)
            .foregroundStyle(SundownPalette.supportingText)
            .disabled(!state.canRequestBreak)
            .accessibilityIdentifier("work-block-break")
        }
    }

    private func add() {
        guard state.reasonIsLongEnough else { return }
        state.onAdd(state.reason)
    }
}

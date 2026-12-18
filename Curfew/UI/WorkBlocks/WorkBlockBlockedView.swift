import AppKit
import CurfewAtmosphere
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
    var reason = ""
    var onAdd: (String) -> Void = { _ in }
    var onBreak: () -> Void = {}
    var onDismiss: () -> Void = {}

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
    @FocusState private var reasonFocused: Bool

    static let width: CGFloat = 440
    private static let text = SundownPalette.warmWhite

    var body: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.large) {
            header
            reasonField
            actions
        }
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
                Text("\(state.appName) waits until you’re done")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text("You’re in “\(state.blockTitle)”.")
                    .font(.system(size: 13))
                    .foregroundStyle(SundownPalette.supportingText)
            }
            .padding(.trailing, CurfewSpacing.large)
        }
    }

    private var reasonField: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.small) {
            Text("Need it for this work? Say why, and it stays open until the block ends.")
                .font(.system(size: 13, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            TextField(
                "",
                text: $state.reason,
                prompt: Text("Exporting the slides for review")
                    .foregroundStyle(Self.text.opacity(0.4))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .focused($reasonFocused)
            .padding(.horizontal, CurfewSpacing.medium)
            .padding(.vertical, CurfewSpacing.small)
            .background(
                RoundedRectangle(cornerRadius: CurfewRadius.control, style: .continuous)
                    .fill(Self.text.opacity(0.08))
            )
            .onSubmit(add)
            .accessibilityLabel("Why you need this app")
            .accessibilityIdentifier("work-block-reason")
        }
    }

    private var actions: some View {
        HStack(spacing: CurfewSpacing.large) {
            Button("Add to this block", action: add)
                .buttonStyle(.horizonGlassProminent)
                .disabled(!state.reasonIsLongEnough)
                .accessibilityIdentifier("work-block-add")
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

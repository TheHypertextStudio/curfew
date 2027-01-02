import SwiftUI

/// One of a setup screen's buttons.
struct SetupAction: Equatable {
    var title: String
    var isEnabled = true
    /// Said by VoiceOver and shown as the tooltip.
    var hint: String?
    var perform: () -> Void

    static func == (lhs: SetupAction, rhs: SetupAction) -> Bool {
        lhs.title == rhs.title && lhs.isEnabled == rhs.isEnabled && lhs.hint == rhs.hint
    }
}

/// The places every setup screen shares under the horizon: the heading on the
/// left, what it asks on the right, and the buttons along the bottom.
///
/// The places never move. When one screen replaces another, each place swaps
/// its content where it stands: the old leaves at once and the new rises in,
/// so nothing jumps. Arrivals wait `delay` seconds.
struct GettingStartedScaffold<Content: View>: View {
    var step: FirstRunStep
    var headline: String
    var back: SetupAction?
    var secondary: SetupAction?
    var primary: SetupAction?
    var delay: Double
    var animates: Bool
    @ViewBuilder var content: Content
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        let unit = metrics.unit
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 48 * unit) {
                ZStack(alignment: .topLeading) {
                    Text(headline)
                        .setupHeadline(size: metrics.headline)
                        .frame(width: 384 * unit, alignment: .topLeading)
                        .id(headline)
                        .transition(.setupArrival(delay: delay, animates: animates))
                }
                .frame(width: 384 * unit, alignment: .topLeading)
                ZStack(alignment: .topLeading) {
                    content
                        .frame(width: 392 * unit, alignment: .topLeading)
                        .padding(.top, 4 * unit)
                        .id(step)
                        .transition(.setupArrival(delay: delay + 0.08, animates: animates))
                }
                .frame(width: 392 * unit, alignment: .topLeading)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            ZStack {
                footer
                    .id(step)
                    .transition(.setupArrival(delay: delay + 0.16, animates: animates))
            }
            .frame(height: 44)
        }
        .padding(.top, 40 * unit)
        .padding(.bottom, 36 * unit)
        .frame(width: 824 * unit)
    }

    private var footer: some View {
        HStack(spacing: GettingStartedLayout.spacing12) {
            if let back {
                Button(action: back.perform) { Image(systemName: "chevron.left") }
                    .buttonStyle(GettingStartedBackButtonStyle())
                    .help(back.title)
                    .accessibilityLabel(back.title)
            }
            Spacer(minLength: 0)
            SetupActionButtons(secondary: secondary, primary: primary)
        }
        .frame(height: 44)
    }
}

/// A screen's one main button, with the quieter one to its left.
struct SetupActionButtons: View {
    var secondary: SetupAction?
    var primary: SetupAction?

    var body: some View {
        if let secondary {
            button(secondary).buttonStyle(GettingStartedSecondaryButtonStyle())
        }
        if let primary {
            button(primary)
                .buttonStyle(GettingStartedPrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
        }
    }

    private func button(_ action: SetupAction) -> some View {
        Button(action.title, action: action.perform)
            .lineLimit(1)
            .fixedSize()
            .disabled(!action.isEnabled)
            .help(action.hint ?? "")
            .accessibilityHint(action.hint ?? "")
    }
}

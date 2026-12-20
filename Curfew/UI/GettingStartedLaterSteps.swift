import AppKit
import CurfewKit
import SwiftUI

// MARK: The permission

/// Accessibility, alone: one line saying why, and the state of the grant in a
/// place that is always there, so it appears without moving anything. Like
/// every screen's content it sits midway between the heading and the buttons.
struct GettingStartedPermissionContent: View {
    let granted: Bool
    let waiting: Bool
    @Environment(\.setupMetrics) private var metrics

    private var status: String? {
        if granted {
            return GettingStartedCopy.allowed
        }
        return waiting ? GettingStartedCopy.waitingForAccess : nil
    }

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing16) {
            Text(GettingStartedCopy.accessibilityLine)
                .setupBody(metrics.body)
            ZStack {
                if let status {
                    GettingStartedStatus(text: status, done: granted)
                        .id(status)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(height: 24)
            .animation(.spring(duration: 0.45, bounce: 0.2), value: status)
        }
    }
}

// MARK: The optional asks

/// Notifications and the Curfew helper, each one row. Nothing here is needed:
/// Continue without touching a row is the skip. A row's button and the state
/// that replaces it share one fixed place.
struct GettingStartedOptionalContent: View {
    let asks: [SetupOptionalAsk]
    let notificationStatus: SetupPermissionStatus
    let helperStatus: SetupHelperStatus
    let onAllowNotifications: () -> Void
    let onInstallHelper: () -> Void
    let onApproveHelper: () -> Void
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing12) {
            ForEach(asks, id: \.self) { ask in
                HStack(spacing: GettingStartedLayout.spacing16) {
                    Text(
                        ask == .notifications
                            ? GettingStartedCopy.notificationsAsk
                            : GettingStartedCopy.helperAsk
                    )
                    .sundownFont(.body, size: metrics.body)
                    Spacer(minLength: GettingStartedLayout.spacing12)
                    Group {
                        if ask == .notifications {
                            notificationsControl
                        } else {
                            helperControl
                        }
                    }
                    .frame(width: 104, height: 32, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: 440)
        .animation(.spring(duration: 0.45, bounce: 0.2), value: notificationStatus)
        .animation(.spring(duration: 0.45, bounce: 0.2), value: helperStatus)
    }

    @ViewBuilder
    private var notificationsControl: some View {
        switch notificationStatus {
        case .notAsked:
            Button("Allow", action: onAllowNotifications)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Allow notifications")
                .accessibilityHint(GettingStartedCopy.notificationsReason)
                .transition(.opacity)
        case .allowed:
            GettingStartedStatus(text: GettingStartedCopy.allowed, done: true)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
        case .off:
            GettingStartedStatus(text: "Off", done: false)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var helperControl: some View {
        switch helperStatus {
        case .notInstalled:
            Button("Install", action: onInstallHelper)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Install the Curfew helper")
                .accessibilityHint(GettingStartedCopy.helperReason)
                .transition(.opacity)
        case .failed:
            Button("Try again", action: onInstallHelper)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Try installing the Curfew helper again")
                .transition(.opacity)
        case .installing:
            GettingStartedStatus(text: "Installing", done: false)
                .transition(.opacity)
        case .needsApproval:
            Button("Approve", action: onApproveHelper)
                .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                .accessibilityLabel("Approve the Curfew helper in System Settings")
                .transition(.opacity)
        case .installed:
            GettingStartedStatus(text: "Installed", done: true)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
    }
}

// MARK: Set

/// Setup is committed: when this Mac next locks and, once, what is weaker
/// without the Curfew helper.
struct GettingStartedReadyContent: View {
    let readyLine: String
    let helperNote: String?
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing12) {
            Text(readyLine)
                .setupBody(metrics.body)
            if let helperNote {
                Text(helperNote)
                    .setupBody(metrics.small)
            }
        }
    }
}

/// Hands the hosting window to the account sign-in so its browser sheet has
/// an anchor.
struct GettingStartedWindowReader: NSViewRepresentable {
    let resolve: @MainActor (NSWindow?) -> Void

    func makeNSView(context _: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context _: Context) {
        let resolve = resolve
        DispatchQueue.main.async { resolve(view.window) }
    }
}

/// Opens the setup window at ``GettingStartedLayout/windowSize`` when no
/// earlier frame is saved. SwiftUI sizes a hidden-title-bar GeometryReader
/// window down to its minimum frame on first launch, ignoring `defaultSize`.
struct GettingStartedDefaultWindowSize: NSViewRepresentable {
    let size: CGSize

    func makeNSView(context _: Context) -> SizingView {
        SizingView(targetSize: size)
    }

    func updateNSView(_: SizingView, context _: Context) {}

    final class SizingView: NSView {
        let targetSize: CGSize
        private var applied = false

        init(targetSize: CGSize) {
            self.targetSize = targetSize
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !applied, let window else { return }
            applied = true
            let key = "NSWindow Frame \(CurfewAppModel.gettingStartedWindowID)"
            let hasSavedFrame = UserDefaults.standard.string(forKey: key) != nil
            DispatchQueue.main.async {
                guard !hasSavedFrame else { return }
                let oldFrame = window.frame
                window.setContentSize(self.targetSize)
                let newFrame = window.frame
                let origin = NSPoint(
                    x: (oldFrame.midX - newFrame.width / 2).rounded(),
                    y: (oldFrame.midY - newFrame.height / 2).rounded()
                )
                window.setFrameOrigin(origin)
            }
        }
    }
}

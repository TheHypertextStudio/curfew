import AppKit
import CurfewKit
import SwiftUI

/// Shows the blocked-app notice over whatever the person was doing. The panel
/// takes keys without activating Curfew, so the reason can be typed at once
/// and the app the person came from stays in front.
@MainActor
final class WorkBlockBlockedPanel {
    let state = WorkBlockBlockedState()
    private let coordinator: WorkBlockCoordinator
    private let now: () -> Date
    private var panel: NSPanel?

    var window: NSWindow? {
        panel
    }

    init(coordinator: WorkBlockCoordinator, now: @escaping () -> Date = Date.init) {
        self.coordinator = coordinator
        self.now = now
        state.onAdd = { [weak self] reason in self?.add(reason: reason) }
        state.onBreak = { [weak self] in self?.takeBreak() }
        state.onDismiss = { [weak self] in self?.close() }
    }

    func show(
        bundleID: String,
        kind: WorkBlockBlockedKind = .app,
        verdict: WorkBlockVerdict? = nil
    ) {
        guard let policy = coordinator.currentPolicy(at: now()) else { return }
        if state.bundleID != bundleID || panel == nil {
            state.reason = ""
        }
        state.bundleID = bundleID
        state.kind = kind
        state.verdict = verdict
        state.blockTitle = policy.blocks.first?.title ?? "your work block"
        state.canRequestBreak = coordinator.canRequestBreak(at: now())
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        state.appName = url.flatMap { FileManager.default.displayName(atPath: $0.path) }?
            .replacingOccurrences(of: ".app", with: "") ?? bundleID
        state.appIcon = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let panel = panel ?? makePanel()
        self.panel = panel
        if let screen = NSScreen.main {
            let size = panel.contentView?.fittingSize ?? CGSize(
                width: WorkBlockBlockedView.width,
                height: 240
            )
            panel.setFrame(CGRect(
                x: screen.visibleFrame.midX - size.width / 2,
                y: screen.visibleFrame.midY - size.height / 2 + screen.visibleFrame.height / 8,
                width: size.width,
                height: size.height
            ), display: true)
        }
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func add(reason: String) {
        let bundleID = state.bundleID
        guard coordinator.allowApplication(bundleID, reason: reason, at: now()) else { return }
        close()
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private func takeBreak() {
        guard coordinator.requestBreak(at: now()) else { return }
        close()
        let bundleID = state.bundleID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private func makePanel() -> NSPanel {
        let panel = WarningNoticePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = FirstMouseHostingView(
            rootView: WorkBlockBlockedView(state: state).fixedSize()
        )
        return panel
    }
}

import AppKit
import CurfewKit
import SwiftUI

/// The stage's backdrop during dusk: the click-through dim, the entry shimmer
/// at T-30 and T-15 and the final minute's border, on every display and on
/// each Space the person visits. The windows are built once per Space and a
/// render changes the shared state in place, so the dim deepens each second
/// without a step.
@MainActor
final class DuskBackdropLayer {
    private let environment: StageEnvironment
    private var windows: SpaceWindows<CGDirectDisplayID, NSWindow>
    let state = WarningOverlayState()

    init(environment: StageEnvironment) {
        self.environment = environment
        self.windows = SpaceWindows(isOnActiveSpace: environment.isOnActiveSpace)
    }

    /// Displays with a backdrop on the Space the person is on.
    var coveredDisplays: Set<CGDirectDisplayID> {
        Set(windows.keys.filter { id in
            windows.windows(for: id).contains(where: environment.isOnActiveSpace)
        })
    }

    func show(_ dusk: DuskBeat, pinnedNow: Date?) {
        guard dusk.showsBackdrop else {
            hide()
            return
        }
        state.curfew = dusk.curfew
        state.pinnedNow = pinnedNow
        if state.stage != dusk.stage, dusk.stage.showsEntryShimmer {
            state.entryStartedAt = Date()
            state.entryGeneration += 1
        }
        state.stage = dusk.stage
        state.secondsRemaining = dusk.secondsRemaining
        place()
    }

    func hide() {
        for window in windows.removeAll() {
            OverlayWindowReconciler.tearDownWindow(window)
        }
        state.stage = .none
        state.secondsRemaining = 0
    }

    private func place() {
        let displays = environment.displays()
        for stale in windows.removeDisplays(except: Set(displays.map(\.id))) {
            OverlayWindowReconciler.tearDownWindow(stale)
        }
        for display in displays {
            for window in windows.windows(for: display.id) where window.frame != display.frame {
                window.setFrame(display.frame, display: true)
            }
            _ = windows.windowOnActiveSpace(for: display.id) { makeWindow(on: display) }
        }
    }

    /// The backdrop for the Space the person is on. It fades in briefly
    /// because it can arrive after a Space switch has landed.
    private func makeWindow(on display: RestDisplay) -> NSWindow {
        let window = OverlayPanel.make(
            frame: display.frame, configuration: CurfewStage.warningWindowConfiguration
        )
        CurfewStage.apply(configuration: CurfewStage.warningWindowConfiguration, to: window)
        window.contentView = NSHostingView(rootView: CurfewStageView(layer: .backdrop(state)))
        window.alphaValue = 0
        environment.orderFront(window)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                window.animator().alphaValue = 1
            }
        }
        return window
    }
}

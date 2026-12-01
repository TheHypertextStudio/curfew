import AppKit
@testable import Curfew
import Testing

@MainActor
struct OverlayWindowLifecycleTests {
    @Test("Stale display windows are pruned and their hosting views detached")
    func staleWindowsArePrunedAndDetached() {
        let frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let active = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let stale = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        OverlayWindowReconciler.configureBaseWindowProperties(on: active)
        OverlayWindowReconciler.configureBaseWindowProperties(on: stale)
        stale.contentView = NSView(frame: frame)
        defer { OverlayWindowReconciler.tearDownWindow(active) }

        var windows: [UInt32: NSWindow] = [1: active, 2: stale]
        OverlayWindowReconciler.pruneStaleWindows(in: &windows, activeDisplayIDs: [1])

        #expect(Array(windows.keys) == [1])
        #expect(windows[1] === active)
        #expect(stale.contentView == nil)
        #expect(!stale.isVisible)
    }

    @Test("Display activity state tracks display sleep and wake transitions")
    func displayActivityStateTracksSleepAndWake() {
        let state = DisplayActivityState(observeWorkspaceNotifications: false)
        #expect(state.areDisplaysAsleep == false)

        state.handleDisplaySleep()
        #expect(state.areDisplaysAsleep == true)

        state.handleDisplayWake()
        #expect(state.areDisplaysAsleep == false)
    }
}

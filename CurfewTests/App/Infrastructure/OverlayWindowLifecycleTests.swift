import AppKit
@testable import Curfew
import SwiftUI
import Testing

@MainActor
struct OverlayWindowLifecycleTests {
    @Test("Lockout reconciliation preserves the hosting view and skips unchanged frame writes")
    func lockoutReconciliationPreservesHostingView() {
        let frame = NSRect(x: 0, y: 0, width: 1024, height: 768)
        let window = NSWindow(
            contentRect: frame,
            styleMask: OverlayCoordinator.lockoutWindowConfiguration.styleMask,
            backing: .buffered,
            defer: false
        )
        OverlayWindowReconciler.configureBaseWindowProperties(on: window)
        let model = makeTestAppModel()
        let hostingView = NSHostingView(rootView: LockoutOverlayContent(model: model))
        window.contentView = hostingView
        defer { OverlayWindowReconciler.tearDownWindow(window) }

        OverlayWindowReconciler.reconcileLockoutWindow(window, frame: frame)

        #expect(window.contentView === hostingView)
        #expect(window.frame == frame)
        #expect(window.isReleasedWhenClosed == false)
    }

    @Test("Warning reconciliation preserves the hosting view and updates opacity in place")
    func warningReconciliationUpdatesInPlace() throws {
        let frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = NSWindow(
            contentRect: frame,
            styleMask: OverlayCoordinator.warningWindowConfiguration.styleMask,
            backing: .buffered,
            defer: false
        )
        OverlayWindowReconciler.configureBaseWindowProperties(on: window)
        let hostingView = NSHostingView(rootView: WarningOverlayView(opacity: 0.25))
        window.contentView = hostingView
        defer { OverlayWindowReconciler.tearDownWindow(window) }

        OverlayWindowReconciler.reconcileWarningWindow(window, frame: frame, opacity: 0.25)
        #expect(window.contentView === hostingView)

        OverlayWindowReconciler.reconcileWarningWindow(window, frame: frame, opacity: 0.5)
        #expect(window.contentView === hostingView)
        let updated = try #require(window.contentView as? NSHostingView<WarningOverlayView>)
        #expect(updated.rootView.opacity == 0.5)
    }

    @Test("Timer reconciliation preserves the hosting view and updates minutes in place")
    func timerReconciliationUpdatesInPlace() throws {
        let frame = NSRect(x: 40, y: 40, width: 140, height: 50)
        let window = NSWindow(
            contentRect: frame,
            styleMask: OverlayCoordinator.timerWindowConfiguration.styleMask,
            backing: .buffered,
            defer: false
        )
        OverlayWindowReconciler.configureBaseWindowProperties(on: window)
        let hostingView = NSHostingView(
            rootView: FloatingCountdownTimerView(minutesRemaining: 5)
        )
        window.contentView = hostingView
        defer { OverlayWindowReconciler.tearDownWindow(window) }

        OverlayWindowReconciler.reconcileTimerWindow(window, frame: frame, minutesRemaining: 5)
        #expect(window.contentView === hostingView)

        OverlayWindowReconciler.reconcileTimerWindow(window, frame: frame, minutesRemaining: 3)
        #expect(window.contentView === hostingView)
        let updated = try #require(
            window.contentView as? NSHostingView<FloatingCountdownTimerView>
        )
        #expect(updated.rootView.minutesRemaining == 3)
    }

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

import AppKit
import CurfewKit
import SwiftUI

/// Value type that captures the window-level properties applied to all
/// overlay windows of a given kind. Centralising these in a struct means
/// the warning, lockout, and timer windows can each be described in one
/// place and reused for both initial creation and frame-update paths.
struct OverlayWindowConfiguration: Equatable {
    /// Window style flags — overlays use `.borderless` so no title bar appears.
    var styleMask: NSWindow.StyleMask

    /// Drawing priority. `.floating` for warnings, `.screenSaver` for lockout
    /// (above the dock and full-screen apps), `.statusBar` for the timer pill.
    var level: NSWindow.Level

    /// When `true` the window is transparent to mouse input. Warning and timer
    /// windows pass through clicks; the lockout window captures them.
    var ignoresMouseEvents: Bool

    /// Ensures the overlay appears on all Spaces and in full-screen mode.
    var collectionBehavior: NSWindow.CollectionBehavior

    /// Always `false` for overlays — they must stay full-screen.
    var isMovable: Bool

    /// Always `false` — overlays must not vanish when another app is focused.
    var hidesOnDeactivate: Bool
}

/// Manages the set of overlay `NSWindow` instances that visualise
/// ``CurfewEvaluation`` across every connected display.
///
/// One window per display (`CGDirectDisplayID`) per overlay kind keeps
/// multi-monitor setups consistent. The coordinator creates windows and their
/// `NSHostingView`s once on first need, reconciles them in-place on subsequent
/// ticks without replacing `contentView`, and closes/detaches them when the
/// phase clears or displays disconnect.
@MainActor
final class OverlayCoordinator {
    /// Window configuration for the translucent dim overlay shown during the
    /// warning phase. Mouse events pass through so normal interaction continues.
    static let warningWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless],
        level: .floating,
        ignoresMouseEvents: true,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for the full-screen lockout overlay. Level
    /// `.screenSaver` keeps it above the Dock and any full-screen app.
    /// Mouse events are captured so the user cannot interact with the desktop.
    static let lockoutWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless],
        level: .screenSaver,
        ignoresMouseEvents: false,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for the small floating countdown timer shown at
    /// T-5 and below. Level `.statusBar` keeps it above normal windows but
    /// below the lockout overlay. Mouse events pass through.
    static let timerWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless],
        level: .statusBar,
        ignoresMouseEvents: true,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for the full-screen morning (sunrise) reflection
    /// overlay. Same commanding `.screenSaver` presence as the lockout so it
    /// owns the screen the moment it appears, but it is *not* paired with the
    /// key interceptor — the user can dismiss it (Start / Skip) at any time.
    static let daybreakWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless],
        level: .screenSaver,
        ignoresMouseEvents: false,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Whether this process must not put overlay windows on screen.
    ///
    /// True in a unit-test host, and false everywhere else — including the
    /// Debug demo-capture launch, which exists precisely to photograph these
    /// windows and opts in explicitly through `CURFEW_DEMO_FIXTURE=1`. The
    /// exemption cannot weaken the unit suite (which sets no such variable)
    /// or a Release build (where the demo machinery is not compiled).
    static var suppressesWindows: Bool {
        guard RuntimeEnvironment.isUnitTestHost else { return false }
        #if DEBUG
            return CurfewLaunchBehavior.demoScenario(
                environment: ProcessInfo.processInfo.environment
            ) == nil
        #else
            return true
        #endif
    }

    private var warningWindows: [UInt32: NSWindow] = [:]
    private var lockoutWindows: [UInt32: NSWindow] = [:]
    private var timerWindows: [UInt32: NSWindow] = [:]
    private var daybreakWindows: [UInt32: NSWindow] = [:]

    /// Reconciles the visible overlay windows with `state`. Called once per
    /// tick; creates, updates, or removes windows as needed. Hides irrelevant
    /// window kinds first to avoid z-order flicker.
    func updateOverlays(
        for state: CurfewEvaluation,
        model: CurfewAppModel,
        lockoutMessage _: String
    ) {
        guard !Self.suppressesWindows else { return }
        switch state.phase {
        case .locked where model.isEnforcingLockout:
            hideWarningWindows()
            hideTimerWindows()
            showLockoutWindows(model: model)
        case .locked:
            hideWarningWindows()
            hideTimerWindows()
            hideLockoutWindows()
        case .warning:
            hideLockoutWindows()
            showWarningWindows(opacity: state.warningStage.overlayOpacity)
            if state.warningStage.showsFloatingTimer {
                showTimerWindows(minutesRemaining: state.minutesRemaining)
            } else {
                hideTimerWindows()
            }
        case .working, .dayOff:
            hideWarningWindows()
            hideLockoutWindows()
            hideTimerWindows()
        }
        syncDaybreakOverlay(presented: model.reflectionState.isDaybreakPresented, model: model)
    }

    /// Reconciles the morning (sunrise) reflection overlay with `presented`.
    /// Independent of the phase-driven overlays above because the morning gate
    /// is not a curfew phase — it is raised by `CurfewAppModel` on the day's
    /// first session and dismissed when the user finishes or skips.
    func syncDaybreakOverlay(presented: Bool, model: CurfewAppModel) {
        guard !Self.suppressesWindows else { return }
        guard presented else {
            hideDaybreakWindows()
            return
        }
        let screens = NSScreen.screens
        OverlayWindowReconciler.pruneStaleWindows(
            in: &daybreakWindows,
            activeDisplayIDs: Set(screens.map(OverlayWindowReconciler.displayIdentifier(for:)))
        )
        for screen in screens {
            let key = OverlayWindowReconciler.displayIdentifier(for: screen)
            if let window = daybreakWindows[key] {
                OverlayWindowReconciler.reconcileExistingDaybreakWindow(window, frame: screen.frame)
                continue
            }

            let window = OverlayWindowReconciler.makeDaybreakWindow(
                frame: screen.frame,
                screen: screen
            )
            apply(configuration: Self.daybreakWindowConfiguration, to: window)
            window.contentView = NSHostingView(
                rootView: DaybreakReflectionView().environment(model)
            )
            window.makeKeyAndOrderFront(nil)
            daybreakWindows[key] = window
        }
    }

    private func hideDaybreakWindows() {
        for window in daybreakWindows.values {
            OverlayWindowReconciler.tearDownWindow(window)
        }
        daybreakWindows.removeAll()
    }

    /// Brings every live lockout window back to the front of the z-order
    /// without rebuilding it. Used when the user returns to the Mac (app
    /// activation / system wake): another app or the wake transition can leave
    /// a lockout overlay behind a newly-focused window even though our window
    /// level is `.screenSaver`. Re-ordering front restores the cover.
    func reassertLockoutFrontmost() {
        for window in lockoutWindows.values {
            window.orderFrontRegardless()
        }
    }

    private func showWarningWindows(opacity: Double) {
        guard opacity > 0 else {
            hideWarningWindows()
            return
        }

        let screens = NSScreen.screens
        OverlayWindowReconciler.pruneStaleWindows(
            in: &warningWindows,
            activeDisplayIDs: Set(screens.map(OverlayWindowReconciler.displayIdentifier(for:)))
        )
        for screen in screens {
            let key = OverlayWindowReconciler.displayIdentifier(for: screen)
            if let window = warningWindows[key] {
                OverlayWindowReconciler.reconcileWarningWindow(
                    window,
                    frame: screen.frame,
                    opacity: opacity
                )
                continue
            }

            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: Self.warningWindowConfiguration.styleMask,
                backing: .buffered,
                defer: false,
                screen: screen
            )
            apply(configuration: Self.warningWindowConfiguration, to: window)
            window.contentView = NSHostingView(rootView: WarningOverlayView(opacity: opacity))
            window.orderFrontRegardless()
            warningWindows[key] = window
        }
    }

    private func showLockoutWindows(model: CurfewAppModel) {
        let screens = NSScreen.screens
        OverlayWindowReconciler.pruneStaleWindows(
            in: &lockoutWindows,
            activeDisplayIDs: Set(screens.map(OverlayWindowReconciler.displayIdentifier(for:)))
        )
        for screen in screens {
            let key = OverlayWindowReconciler.displayIdentifier(for: screen)
            if let window = lockoutWindows[key] {
                OverlayWindowReconciler.reconcileLockoutWindow(window, frame: screen.frame)
                continue
            }

            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: Self.lockoutWindowConfiguration.styleMask,
                backing: .buffered,
                defer: false,
                screen: screen
            )
            apply(configuration: Self.lockoutWindowConfiguration, to: window)
            window.contentView = NSHostingView(rootView: LockoutOverlayContent(model: model))
            window.makeKeyAndOrderFront(nil)
            lockoutWindows[key] = window
        }
    }

    private func hideWarningWindows() {
        for window in warningWindows.values {
            OverlayWindowReconciler.tearDownWindow(window)
        }
        warningWindows.removeAll()
    }

    private func hideLockoutWindows() {
        for window in lockoutWindows.values {
            OverlayWindowReconciler.tearDownWindow(window)
        }
        lockoutWindows.removeAll()
    }

    private func showTimerWindows(minutesRemaining: Int) {
        let screens = NSScreen.screens
        OverlayWindowReconciler.pruneStaleWindows(
            in: &timerWindows,
            activeDisplayIDs: Set(screens.map(OverlayWindowReconciler.displayIdentifier(for:)))
        )
        for screen in screens {
            let key = OverlayWindowReconciler.displayIdentifier(for: screen)
            let frame = timerFrame(for: screen)

            if let window = timerWindows[key] {
                OverlayWindowReconciler.reconcileTimerWindow(
                    window,
                    frame: frame,
                    minutesRemaining: minutesRemaining
                )
                continue
            }

            let window = NSWindow(
                contentRect: frame,
                styleMask: Self.timerWindowConfiguration.styleMask,
                backing: .buffered,
                defer: false,
                screen: screen
            )
            apply(configuration: Self.timerWindowConfiguration, to: window)
            window.contentView = NSHostingView(
                rootView: FloatingCountdownTimerView(minutesRemaining: minutesRemaining)
            )
            window.orderFrontRegardless()
            timerWindows[key] = window
        }
    }

    private func hideTimerWindows() {
        for window in timerWindows.values {
            OverlayWindowReconciler.tearDownWindow(window)
        }
        timerWindows.removeAll()
    }

    private func timerFrame(for screen: NSScreen) -> CGRect {
        let width: CGFloat = 140
        let height: CGFloat = 50
        let margin: CGFloat = 20
        let originX = screen.visibleFrame.maxX - width - margin
        let originY = screen.visibleFrame.maxY - height - margin
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    private func apply(configuration: OverlayWindowConfiguration, to window: NSWindow) {
        OverlayWindowReconciler.configureBaseWindowProperties(on: window)
        window.level = configuration.level
        window.ignoresMouseEvents = configuration.ignoresMouseEvents
        window.collectionBehavior = configuration.collectionBehavior
        window.isMovable = configuration.isMovable
        window.hidesOnDeactivate = configuration.hidesOnDeactivate
    }
}

/// Translucent fill shown during the warning phase. Opacity ramps with
/// the warning stage (see `WarningStage.overlayOpacity`) so the dim
/// deepens as the lock approaches.
struct WarningOverlayView: View {
    /// 0.0–1.0 opacity for the tint. `0` hides the overlay entirely.
    let opacity: Double
    /// Respects the system "Reduce transparency" accessibility setting by
    /// switching to a solid black fill at a slightly bumped alpha. Matches
    /// the handling in `CurfewTheme`.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// SwiftUI body — solid or tinted fill ignoring safe area so the
    /// overlay covers the menu bar and Dock zones too.
    var body: some View {
        let base = reduceTransparency
            ? Color.black.opacity(min(0.9, max(0.2, opacity + 0.30)))
            : CurfewTheme.warning.opacity(opacity)

        base
            .ignoresSafeArea()
    }
}

/// Small pill-shaped countdown shown in the top-right corner of each
/// screen during the last few minutes before lockout. Non-interactive
/// (window passes clicks through) — purely informative.
struct FloatingCountdownTimerView: View {
    /// Whole minutes until lockout. Clamped to `>= 0` so the view
    /// never displays a negative number if the tick loop hands it
    /// a stale or just-over value.
    let minutesRemaining: Int

    /// SwiftUI body — a small dusk capsule with the minutes remaining.
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "clock.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.glow)
            Text("\(max(0, minutesRemaining)) min")
                .accessibilityIdentifier("warning-countdown")
                .accessibilityLabel("\(max(0, minutesRemaining)) min")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(SundownPalette.warmWhite)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(SundownPalette.nightSky, in: Capsule())
        .overlay(
            Capsule()
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("warning-timer")
    }
}

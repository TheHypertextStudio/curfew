import AppKit
import CurfewKit
import os

/// Every AppKit effect ``CurfewStage`` performs, injected so tests drive the
/// real stage against windows that never reach the screen.
@MainActor
struct StageEnvironment {
    /// False in a unit-test host: the stage records the beat it was asked to
    /// render but puts no window on anyone's screen.
    var presentsWindows: Bool
    /// Whether the stage listens for Space switches and schedules its own
    /// checks, which only a live app does.
    var observesSystem: Bool
    var displays: () -> [RestDisplay]
    var isOnActiveSpace: (NSWindow) -> Bool
    var isOnScreen: (NSWindow) -> Bool
    var orderFront: (NSWindow) -> Void
    var makeKey: (NSWindow) -> Void
    /// The window has the keyboard: it is key and Curfew is active.
    var isKey: (NSWindow) -> Bool
    var isDisplayAwake: (CGDirectDisplayID) -> Bool
    var isSessionOwnedBySystem: () -> Bool = { false }
    var fade: RestWindowStore.Fade
    var focus: LockoutFocusController.System
    var focusCenter: NotificationCenter
    var coverage: LockoutCoverageMonitor.System
    var workspaceCenter: NotificationCenter
    var isAppActive: () -> Bool = { false }
    var frontmostApp: () -> String? = { nil }
    /// Other apps' windows that could hide a gate or wait behind it.
    var otherWindows: () -> [CoveringInputLog.OtherWindow] = { [] }
    var logInput: (String) -> Void = { _ in }
    /// Closes a dialog of Curfew's own that would keep keys and clicks from a
    /// covering window.
    var closeOwnDialogs: () -> Void = {}
    /// Returns the open `Today` main window's display-local frame when a
    /// Window ↔ Lockout morph should play.
    var mainWindowMorphTarget: (_ reduceMotion: Bool) -> RestWindowMorphTarget? = { _ in nil }
    /// Runs the shrinking mask transition on the departing covering window
    /// that owns the `Today` main window.
    var morphLeave: RestWindowStore.MorphLeave = { window, _, duration, done in
        RestWindowStore.animateAlpha(window, duration: duration, completion: done)
    }

    /// Runs the expanding mask transition on a newly created covering window.
    var morphArrive: (
        _ window: NSWindow,
        _ target: RestWindowMorphTarget,
        _ duration: TimeInterval
    ) -> Void = { _, _, _ in }

    static var live: StageEnvironment {
        StageEnvironment(
            presentsWindows: !CurfewStage.suppressesWindows,
            observesSystem: !RuntimeEnvironment.isUnitTestHost,
            displays: { RestDisplay.connected },
            isOnActiveSpace: { !$0.isVisible || $0.isOnActiveSpace },
            isOnScreen: { $0.isVisible },
            orderFront: { $0.orderFrontRegardless() },
            makeKey: { $0.makeKeyAndOrderFront(nil) },
            isKey: { $0.isKeyWindow && NSApp.isActive },
            isDisplayAwake: { CGDisplayIsAsleep($0) == 0 },
            isSessionOwnedBySystem: { LockoutConsoleSession.isOwnedBySystem },
            fade: RestWindowStore.animateAlpha,
            focus: .live,
            focusCenter: .default,
            coverage: .live,
            workspaceCenter: NSWorkspace.shared.notificationCenter,
            isAppActive: { NSApp.isActive },
            frontmostApp: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
            otherWindows: {
                CoveringInputLog.otherWindows(
                    atOrAbove: CurfewStage.lockoutWindowConfiguration.level.rawValue
                )
            },
            logInput: { stageLogger.notice("\($0, privacy: .public)") },
            closeOwnDialogs: OwnDialogs.close,
            mainWindowMorphTarget: { reduceMotion in
                RestWindowTransition.liveMainWindowTarget(
                    isShowingToday: true,
                    reduceMotion: reduceMotion,
                    displays: RestDisplay.connected
                )
            },
            morphLeave: RestWindowTransition.animateLeave,
            morphArrive: { window, target, duration in
                RestWindowTransition.animateArrive(window, from: target, duration: duration)
            }
        )
    }
}

/// What the stage has on screen, and what a beat requires it to have. The
/// stage compares the two after every render and on every check, and repairs
/// any difference, so a covering window that cannot take input or hides its
/// content cannot persist.
struct StageReport: Equatable {
    struct Display: Equatable {
        var backdrop = false
        var notice = false
        var covering = false
        /// The covering scene is uncovered, so the person can see and use it.
        var revealed = false
    }

    var mode: StageWindowMode
    var displays: [CGDirectDisplayID: Display]
    /// A covering window holds the keyboard.
    var hasKeyCoveringWindow: Bool

    /// What `beat` requires on `displays`. `holdsFocus` is false for a
    /// covering beat that must not take the keyboard (a demo capture, the
    /// screen saver handoff, while the macOS lock screen or another session
    /// owns the console, or while all displays are asleep). A display the
    /// person cannot see (asleep, or another session owns the console) need
    /// not be revealed.
    static func expected(
        for beat: CurfewBeat, displays: [CGDirectDisplayID], holdsFocus: Bool,
        canReveal: (CGDirectDisplayID) -> Bool
    ) -> StageReport {
        var report = StageReport(mode: beat.windowMode, displays: [:], hasKeyCoveringWindow: false)
        for id in displays {
            var display = Display()
            switch beat.scene {
            case .dusk(let dusk):
                display.backdrop = dusk.showsBackdrop
                display.notice = dusk.notice != nil
            case .curfew, .sunrise, .evening, .ambient:
                display.covering = true
                display.revealed = canReveal(id)
            case .offstage:
                break
            }
            report.displays[id] = display
        }
        report.hasKeyCoveringWindow = beat.isCovering && holdsFocus && !displays.isEmpty
        return report
    }

    /// What it takes to turn `self` into `expected`.
    func repairs(toward expected: StageReport) -> Set<StageRepair> {
        var repairs: Set<StageRepair> = []
        for (id, want) in expected.displays {
            let have = displays[id] ?? Display()
            if have.backdrop != want.backdrop || have.notice != want.notice
                || have.covering != want.covering {
                repairs.insert(.render)
            }
            if want.revealed, !have.revealed {
                repairs.insert(.reveal(id))
            }
        }
        if displays.keys.contains(where: { expected.displays[$0] == nil }) {
            repairs.insert(.render)
        }
        if expected.hasKeyCoveringWindow, !hasKeyCoveringWindow {
            repairs.insert(.focus)
        }
        return repairs
    }
}

enum StageRepair: Hashable {
    /// Windows are missing or left over: render the beat again.
    case render
    /// A display's covering scene is still black.
    case reveal(CGDirectDisplayID)
    /// No covering window holds the keyboard.
    case focus
}

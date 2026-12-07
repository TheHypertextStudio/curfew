import CoreGraphics
import CurfewKit
import Foundation

/// Window-list metadata for an on-screen window ordered above a lock panel.
struct OccludingWindowInfo: Equatable, Sendable {
    let ownerPID: pid_t
    let ownerName: String
    let bundleIdentifier: String?
    let frame: CGRect
    let layer: Int
}

/// What is known about one display's lock panel during a coverage check.
///
/// `frame` and every window in `windowsAbove` use Core Graphics global
/// coordinates, whose origin is the top-left corner of the main display.
struct DisplayCoverageSnapshot: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let frame: CGRect
    let isAwake: Bool
    let isOnActiveSpace: Bool
    let isOcclusionVisible: Bool
    var windowsAbove: [OccludingWindowInfo] = []
}

/// Why a coverage check was requested.
enum CoverageCheckTrigger: Equatable, Sendable {
    case tick
    /// The lock just appeared, or a Space, app, window or display changed.
    case change
    /// A recheck scheduled because the previous check found a gap.
    case recovery
}

/// Inputs for one coverage check. `uptime` is monotonic, so changing the wall
/// clock cannot stall recovery.
struct LockoutCoverageInput: Equatable, Sendable {
    let uptime: TimeInterval
    let trigger: CoverageCheckTrigger
    let mode: FullScreenLockoutMode
    let ownPID: pid_t
    let frontmostPID: pid_t?
    let secondsSinceLastInput: TimeInterval
    var displays: [DisplayCoverageSnapshot]
}

/// Timing and coexistence limits for lock coverage checks.
enum CoverageVerificationBudget {
    /// Lets a Space-switch animation finish before its windows are read.
    static let changeDebounce: TimeInterval = 0.15
    /// How often an uncovered display is rechecked.
    static let recoveryInterval: TimeInterval = 0.5
    /// How often a covered display is audited while someone is at the Mac.
    static let activeAuditInterval: TimeInterval = 2
    /// How often a covered display is audited while nobody is.
    static let idleAuditInterval: TimeInterval = 10
    static let activeInputWindow: TimeInterval = 5
    /// The share of a display a window must cover before it counts as getting
    /// around the lock, rather than as a small panel or a video inset.
    static let occlusionAreaThreshold = 0.35
    /// How long the panels have to settle before recovery starts.
    static let reattachDelay: TimeInterval = 0.4
    /// How long reattaching has to work before the app in the way is asked to
    /// leave full screen.
    static let exitAppDelay: TimeInterval = 1.5
    /// How long that has to work before the displays are put to sleep.
    static let backstopDelay: TimeInterval = 5
    static let perAppExitCooldown: TimeInterval = 10
    static let backstopCooldown: TimeInterval = 15

    /// System and assistive processes whose windows may sit above the lock.
    static let systemOwnerNames: Set<String> = [
        "Window Server",
        "WindowServer",
        "loginwindow",
        "Dock",
        "ControlCenter",
        "Control Center",
        "NotificationCenter",
        "Notification Center",
        "ScreenSaverEngine",
        "SecurityAgent",
        "CoreServicesUIAgent",
        "VoiceOver",
        "UniversalAccessAuthWarn",
        "AutomationModeUI"
    ]

    static let systemBundleIdentifiers: Set<String> = [
        "com.apple.WindowServer",
        "com.apple.loginwindow",
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.ScreenSaver.Engine",
        "com.apple.SecurityAgent",
        "com.apple.CoreServicesUIAgent",
        "com.apple.VoiceOver",
        "com.apple.UniversalAccessAuthWarn",
        "com.apple.dt.AutomationModeUI"
    ]

    static func isAllowlisted(ownerName: String, bundleIdentifier: String?) -> Bool {
        systemOwnerNames.contains(ownerName)
            || bundleIdentifier.map(systemBundleIdentifiers.contains) == true
    }
}

/// One recovery step requested by ``LockoutCoverageEvaluator``.
enum LockoutCoverageAction: Equatable, Sendable {
    case reattachPanels([CGDirectDisplayID])
    case exitApp(pid: pid_t, bundleIdentifier: String?)
    case sleepDisplays
}

/// The result of one coverage check.
struct LockoutCoverageDecision: Equatable, Sendable {
    var uncoveredDisplayIDs: [CGDirectDisplayID] = []
    var actions: [LockoutCoverageAction] = []

    var isCovered: Bool {
        uncoveredDisplayIDs.isEmpty
    }
}

/// Decides when to read the window list and how to recover a display the lock
/// is not covering. Holds no system state, so every path is testable.
///
/// ``needsAudit(_:)`` runs first with cheap AppKit facts. Only when it returns
/// `true` does the caller read the window list and call ``evaluate(_:)``. The
/// two are separate because a check without the window list cannot see an app
/// drawn above a panel, and must not count as proof that the display is covered.
struct LockoutCoverageEvaluator: Sendable {
    private var uncoveredSince: TimeInterval?
    private var lastAuditAt: TimeInterval?
    private var lastExitByPID: [pid_t: TimeInterval] = [:]
    private var lastBackstopAt: TimeInterval?

    /// Whether a display was uncovered at the last audit.
    var isRecovering: Bool {
        uncoveredSince != nil
    }

    func needsAudit(_ input: LockoutCoverageInput) -> Bool {
        let awake = input.displays.filter(\.isAwake)
        guard !awake.isEmpty else { return false }
        guard !isRecovering, input.trigger == .tick, let lastAuditAt,
              input.frontmostPID == input.ownPID,
              awake.allSatisfy({ $0.isOnActiveSpace && $0.isOcclusionVisible })
        else { return true }
        let interval = input.secondsSinceLastInput < CoverageVerificationBudget.activeInputWindow
            ? CoverageVerificationBudget.activeAuditInterval
            : CoverageVerificationBudget.idleAuditInterval
        return input.uptime - lastAuditAt >= interval
    }

    mutating func evaluate(_ input: LockoutCoverageInput) -> LockoutCoverageDecision {
        lastAuditAt = input.uptime
        let gaps = input.displays.filter(\.isAwake).compactMap { gap(on: $0, ownPID: input.ownPID) }
        guard !gaps.isEmpty else {
            uncoveredSince = nil
            return LockoutCoverageDecision()
        }
        let start = uncoveredSince ?? input.uptime
        uncoveredSince = start
        return LockoutCoverageDecision(
            uncoveredDisplayIDs: gaps.map(\.displayID),
            actions: actions(for: gaps, elapsed: input.uptime - start, input: input)
        )
    }

    private struct Gap {
        let displayID: CGDirectDisplayID
        let blocker: OccludingWindowInfo?
        /// The panel is on another Space or fully hidden behind a real window,
        /// so the person can use the Mac. A window that leaves part of the lock
        /// visible, such as a screen-dimming tool, does not qualify.
        let isBypassed: Bool
    }

    private func gap(on display: DisplayCoverageSnapshot, ownPID: pid_t) -> Gap? {
        let blocker = blocker(on: display, ownPID: ownPID)
        guard !display.isOnActiveSpace || blocker != nil else { return nil }
        return Gap(
            displayID: display.displayID,
            blocker: blocker,
            isBypassed: !display.isOnActiveSpace || !display.isOcclusionVisible
        )
    }

    private func blocker(
        on display: DisplayCoverageSnapshot,
        ownPID: pid_t
    ) -> OccludingWindowInfo? {
        let displayArea = max(1, display.frame.width * display.frame.height)
        return display.windowsAbove.first { window in
            // Negative layers are the desktop picture and icons.
            guard window.layer >= 0, window.ownerPID != ownPID,
                  !CoverageVerificationBudget.isAllowlisted(
                      ownerName: window.ownerName, bundleIdentifier: window.bundleIdentifier
                  )
            else { return false }
            let overlap = display.frame.intersection(window.frame)
            guard !overlap.isNull else { return false }
            return overlap.width * overlap.height / displayArea
                >= CoverageVerificationBudget.occlusionAreaThreshold
        }
    }

    private mutating func actions(
        for gaps: [Gap],
        elapsed: TimeInterval,
        input: LockoutCoverageInput
    ) -> [LockoutCoverageAction] {
        var actions: [LockoutCoverageAction] = []
        if elapsed >= CoverageVerificationBudget.reattachDelay {
            actions.append(.reattachPanels(gaps.map(\.displayID)))
        }
        guard input.mode != .coverOnly else { return actions }

        let exitDelay = input.mode == .exitFullScreen
            ? 0 : CoverageVerificationBudget.exitAppDelay
        if elapsed >= exitDelay {
            for blocker in gaps.compactMap(\.blocker)
                where claimExit(of: blocker.ownerPID, at: input.uptime) {
                actions.append(.exitApp(
                    pid: blocker.ownerPID, bundleIdentifier: blocker.bundleIdentifier
                ))
            }
        }
        if elapsed >= CoverageVerificationBudget.backstopDelay,
           gaps.contains(where: \.isBypassed), claimBackstop(at: input.uptime) {
            actions.append(.sleepDisplays)
        }
        return actions
    }

    private mutating func claimExit(of pid: pid_t, at uptime: TimeInterval) -> Bool {
        if let last = lastExitByPID[pid],
           uptime - last < CoverageVerificationBudget.perAppExitCooldown {
            return false
        }
        lastExitByPID[pid] = uptime
        return true
    }

    private mutating func claimBackstop(at uptime: TimeInterval) -> Bool {
        if let lastBackstopAt,
           uptime - lastBackstopAt < CoverageVerificationBudget.backstopCooldown {
            return false
        }
        lastBackstopAt = uptime
        return true
    }
}

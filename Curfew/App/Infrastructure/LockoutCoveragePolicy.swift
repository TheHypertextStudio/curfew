import CoreGraphics
import CurfewKit
import Foundation

/// Minimal window-list metadata for an on-screen window ordered above a
/// lockout overlay.
struct OccludingWindowInfo: Equatable, Sendable {
    let ownerPID: pid_t
    let ownerName: String
    let bundleIdentifier: String?
    let frame: CGRect
    let layer: Int
}

/// Per-display coverage facts gathered on the main thread before running the
/// pure escalation policy.
struct DisplayCoverageSnapshot: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let frame: CGRect
    let isAwake: Bool
    let isOnActiveSpace: Bool
    let isOcclusionVisible: Bool
    let windowsAbove: [OccludingWindowInfo]
}

/// Why a coverage evaluation was requested.
enum CoverageCheckTrigger: Equatable, Sendable {
    case lockoutEntered
    case tick
    case activeSpaceChanged
    case applicationActivated(pid: pid_t)
    case occlusionChanged
    case screenParametersChanged
}

/// Inputs required for one coverage evaluation pass.
struct LockoutCoverageInput: Equatable, Sendable {
    let now: Date
    let trigger: CoverageCheckTrigger
    let isEnforcingLockout: Bool
    let isScreensaverHandoff: Bool
    let mode: FullScreenLockoutMode
    let ownPID: pid_t
    let frontmostPID: pid_t?
    let secondsSinceLastInput: TimeInterval
    let isSecureInputEnabled: Bool
    let displays: [DisplayCoverageSnapshot]
}

/// Performance and coexistence limits for full-screen lockout verification.
enum CoverageVerificationBudget {
    /// Coalesces Space-transition animations before auditing the window list.
    static let spaceChangeDebounce: TimeInterval = 0.15
    /// Upper bound for safety-net audits while the user is actively interacting.
    static let activeUserSafetyNetInterval: TimeInterval = 10.0
    /// Idle cutoff beyond which steady ticks skip `CGWindowListCopyWindowInfo`.
    static let activeUserInputWindow: TimeInterval = 5.0
    /// Minimum fraction of a display's area an occluding window must cover
    /// before Curfew treats it as bypassing the lockout rather than a floating
    /// tool HUD or PiP window.
    static let occlusionAreaThreshold: Double = 0.35
    /// Grace before re-attaching off-space panels (Stage 1).
    static let stage1Delay: TimeInterval = 0.4
    /// Grace before asking a stubborn app to leave full-screen (Stage 2).
    static let stage2Delay: TimeInterval = 1.5
    /// Grace before falling back to `ScreenSaverEngine` or display sleep (Stage 3).
    static let stage3Delay: TimeInterval = 5.0
    /// Minimum interval between graceful-exit requests to the same PID.
    static let perPIDExitCooldown: TimeInterval = 10.0

    /// System and assistive processes whose windows are allowed above overlays.
    static let systemOwnerNames: Set<String> = [
        "WindowServer",
        "Dock",
        "ControlCenter",
        "NotificationCenter",
        "ScreenSaverEngine",
        "SecurityAgent",
        "CoreServicesUIAgent",
        "VoiceOver",
        "UniversalAccessAuthWarn"
    ]

    static let systemBundleIdentifiers: Set<String> = [
        "com.apple.WindowServer",
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.ScreenSaver.Engine",
        "com.apple.SecurityAgent",
        "com.apple.CoreServicesUIAgent",
        "com.apple.VoiceOver",
        "com.apple.UniversalAccessAuthWarn"
    ]

    static func isAllowlisted(ownerName: String, bundleIdentifier: String?) -> Bool {
        if systemOwnerNames.contains(ownerName) {
            return true
        }
        if let bundleIdentifier, systemBundleIdentifiers.contains(bundleIdentifier) {
            return true
        }
        return false
    }
}

/// Bounded recovery stages when an awake display is uncovered during lockout.
enum LockoutEscalationStage: Equatable, Sendable {
    case covered
    case inPlaceCover
    case reattachPanels
    case gracefulExit
    case systemBackstop
}

/// Concrete side effect requested by ``LockoutCoverageEvaluator``.
enum LockoutEscalationAction: Equatable, Sendable {
    case none
    case reattachOffSpacePanels([CGDirectDisplayID])
    case gracefulExitApp(pid: pid_t, bundleIdentifier: String?)
    case invokeSystemBackstop
}

/// Output of a single coverage evaluation pass.
struct LockoutEscalationDecision: Equatable, Sendable {
    let stage: LockoutEscalationStage
    let action: LockoutEscalationAction
    let shouldRunWindowListAudit: Bool
    let shouldSwallowNonCurfewInput: Bool
    let uncoveredDisplayIDs: [CGDirectDisplayID]
    let occludingBundleIdentifier: String?
    let secureInputBlocked: Bool
}

private struct CoverageInspection {
    let uncoveredDisplayIDs: [CGDirectDisplayID]
    let offSpaceDisplayIDs: [CGDirectDisplayID]
    let primaryOccluder: OccludingWindowInfo?
}

/// Pure, deterministic state machine that enforces the coverage verification
/// performance budget and drives bounded Stage 0-3 full-screen recovery.
struct LockoutCoverageEvaluator: Sendable {
    private var uncoveredSince: Date?
    private var lastAuditAt: Date?
    private var lastSpaceAuditAt: Date?
    private var lastExitByPID: [pid_t: Date] = [:]

    mutating func reset() {
        uncoveredSince = nil
        lastAuditAt = nil
        lastSpaceAuditAt = nil
        lastExitByPID.removeAll()
    }

    mutating func evaluate(_ input: LockoutCoverageInput) -> LockoutEscalationDecision {
        guard input.isEnforcingLockout, !input.isScreensaverHandoff else {
            reset()
            return coveredDecision(shouldAudit: false, secureInputBlocked: false)
        }

        let awakeDisplays = input.displays.filter(\.isAwake)
        guard !awakeDisplays.isEmpty else {
            uncoveredSince = nil
            return coveredDecision(
                shouldAudit: false,
                secureInputBlocked: input.isSecureInputEnabled
            )
        }

        let shouldAudit = updateAuditClock(for: input, awakeDisplays: awakeDisplays)
        let inspection = inspectCoverage(displays: awakeDisplays, ownPID: input.ownPID)
        guard !inspection.uncoveredDisplayIDs.isEmpty else {
            uncoveredSince = nil
            return coveredDecision(
                shouldAudit: shouldAudit,
                secureInputBlocked: input.isSecureInputEnabled
            )
        }

        let start = uncoveredSince ?? input.now
        uncoveredSince = start
        let elapsed = input.now.timeIntervalSince(start)
        let (stage, action) = resolveEscalation(
            at: input.now,
            elapsed: elapsed,
            mode: input.mode,
            offSpaceDisplayIDs: inspection.offSpaceDisplayIDs,
            primaryOccluder: inspection.primaryOccluder
        )

        return LockoutEscalationDecision(
            stage: stage,
            action: action,
            shouldRunWindowListAudit: shouldAudit,
            shouldSwallowNonCurfewInput: stage != .inPlaceCover,
            uncoveredDisplayIDs: inspection.uncoveredDisplayIDs,
            occludingBundleIdentifier: inspection.primaryOccluder?.bundleIdentifier,
            secureInputBlocked: input.isSecureInputEnabled
        )
    }

    private func coveredDecision(
        shouldAudit: Bool,
        secureInputBlocked: Bool
    ) -> LockoutEscalationDecision {
        LockoutEscalationDecision(
            stage: .covered,
            action: .none,
            shouldRunWindowListAudit: shouldAudit,
            shouldSwallowNonCurfewInput: false,
            uncoveredDisplayIDs: [],
            occludingBundleIdentifier: nil,
            secureInputBlocked: secureInputBlocked
        )
    }

    private mutating func updateAuditClock(
        for input: LockoutCoverageInput,
        awakeDisplays: [DisplayCoverageSnapshot]
    ) -> Bool {
        let fastCheckPassed = awakeDisplays.allSatisfy {
            $0.isOnActiveSpace && $0.isOcclusionVisible
        } && (input.frontmostPID == input.ownPID)
        let shouldAudit = resolveAuditEligibility(
            input: input,
            fastCheckPassed: fastCheckPassed
        )
        if shouldAudit {
            lastAuditAt = input.now
            if input.trigger == .activeSpaceChanged {
                lastSpaceAuditAt = input.now
            }
        }
        return shouldAudit
    }

    private func resolveAuditEligibility(
        input: LockoutCoverageInput,
        fastCheckPassed: Bool
    ) -> Bool {
        if !fastCheckPassed {
            return true
        }
        switch input.trigger {
        case .lockoutEntered, .occlusionChanged, .screenParametersChanged:
            return true
        case .applicationActivated(let pid):
            return pid != input.ownPID
        case .activeSpaceChanged:
            guard let lastSpaceAuditAt else { return true }
            return input.now.timeIntervalSince(lastSpaceAuditAt)
                >= CoverageVerificationBudget.spaceChangeDebounce
        case .tick:
            guard input.secondsSinceLastInput < CoverageVerificationBudget.activeUserInputWindow
            else {
                return false
            }
            guard let lastAuditAt else { return true }
            return input.now.timeIntervalSince(lastAuditAt)
                >= CoverageVerificationBudget.activeUserSafetyNetInterval
        }
    }

    private func inspectCoverage(
        displays: [DisplayCoverageSnapshot],
        ownPID: pid_t
    ) -> CoverageInspection {
        var uncovered: [CGDirectDisplayID] = []
        var offSpace: [CGDirectDisplayID] = []
        var primaryOccluder: OccludingWindowInfo?

        for display in displays {
            let blockers = blockingWindows(on: display, ownPID: ownPID)
            if primaryOccluder == nil, let first = blockers.first {
                primaryOccluder = first
            }
            if !display.isOnActiveSpace {
                offSpace.append(display.displayID)
            }
            if !display.isOnActiveSpace || !display.isOcclusionVisible || !blockers.isEmpty {
                uncovered.append(display.displayID)
            }
        }
        return CoverageInspection(
            uncoveredDisplayIDs: uncovered,
            offSpaceDisplayIDs: offSpace,
            primaryOccluder: primaryOccluder
        )
    }

    private func blockingWindows(
        on display: DisplayCoverageSnapshot,
        ownPID: pid_t
    ) -> [OccludingWindowInfo] {
        let displayArea = max(1, display.frame.width * display.frame.height)
        return display.windowsAbove.filter { window in
            guard window.ownerPID != ownPID, !CoverageVerificationBudget.isAllowlisted(
                ownerName: window.ownerName,
                bundleIdentifier: window.bundleIdentifier
            ) else {
                return false
            }
            let intersection = display.frame.intersection(window.frame)
            guard !intersection.isNull else { return false }
            let ratio = (intersection.width * intersection.height) / displayArea
            return ratio >= CoverageVerificationBudget.occlusionAreaThreshold
        }
    }

    private mutating func resolveEscalation(
        at now: Date,
        elapsed: TimeInterval,
        mode: FullScreenLockoutMode,
        offSpaceDisplayIDs: [CGDirectDisplayID],
        primaryOccluder: OccludingWindowInfo?
    ) -> (LockoutEscalationStage, LockoutEscalationAction) {
        if mode == .exitFullScreen, elapsed < CoverageVerificationBudget.stage3Delay {
            if let occluder = primaryOccluder {
                return (.gracefulExit, throttledExitAction(for: occluder, at: now))
            }
            return (.reattachPanels, reattachAction(for: offSpaceDisplayIDs))
        }

        if mode == .coverOnly {
            if elapsed < CoverageVerificationBudget.stage1Delay {
                return (.inPlaceCover, .none)
            }
            return (.reattachPanels, reattachAction(for: offSpaceDisplayIDs))
        }

        if elapsed < CoverageVerificationBudget.stage1Delay {
            return (.inPlaceCover, .none)
        }
        if elapsed < CoverageVerificationBudget.stage2Delay {
            return (.reattachPanels, reattachAction(for: offSpaceDisplayIDs))
        }
        if elapsed < CoverageVerificationBudget.stage3Delay {
            if let occluder = primaryOccluder {
                return (.gracefulExit, throttledExitAction(for: occluder, at: now))
            }
            return (.gracefulExit, .none)
        }
        return (.systemBackstop, .invokeSystemBackstop)
    }

    private func reattachAction(
        for offSpaceDisplayIDs: [CGDirectDisplayID]
    ) -> LockoutEscalationAction {
        offSpaceDisplayIDs.isEmpty ? .none : .reattachOffSpacePanels(offSpaceDisplayIDs)
    }

    private mutating func throttledExitAction(
        for occluder: OccludingWindowInfo,
        at now: Date
    ) -> LockoutEscalationAction {
        if let last = lastExitByPID[occluder.ownerPID],
           now.timeIntervalSince(last) < CoverageVerificationBudget.perPIDExitCooldown {
            return .none
        }
        lastExitByPID[occluder.ownerPID] = now
        return .gracefulExitApp(pid: occluder.ownerPID, bundleIdentifier: occluder.bundleIdentifier)
    }
}

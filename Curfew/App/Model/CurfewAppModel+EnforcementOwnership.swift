import CurfewKit
import Foundation
import OSLog

private let blockedLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "enforcement-ownership"
)

extension CurfewAppModel {
    /// Whether this build should actually engage blocking enforcement: it is in
    /// the locked phase *and* it holds the cross-flavor enforcement lock. Every
    /// blocking effect — the key shield, the lockout overlay, auto-shutdown —
    /// keys off this rather than `state.phase == .locked` directly, so that only
    /// one Curfew ever locks the user out at a time.
    var isEnforcingLockout: Bool {
        state.phase == .locked && runtimeState.standingByOwner == nil
    }

    /// The other flavor currently enforcing this curfew, while this build is
    /// locked but standing by. `nil` whenever this build is the enforcer (or
    /// isn't locked). Drives "another Curfew is enforcing" UI copy.
    var enforcementStandingBy: EnforcementOwner? {
        runtimeState.standingByOwner
    }

    /// Reconciles this build's claim on the single-enforcer lock. Called once
    /// per tick, before the blocking effects are applied.
    ///
    /// While locked it tries to take (or keep) ownership; production preempts a
    /// development build, and a development build stands aside for production. If
    /// another flavor owns the lock, ``enforcementStandingBy`` is set and the
    /// blocking effects are suppressed for this tick. When not locked it drops
    /// any ownership it held so the other flavor can take over immediately.
    func reconcileEnforcementOwnership() {
        // Skip under the unit-test host so ticking the model neither writes the
        // real lock file nor probes the machine's running apps. Tests exercise
        // `EnforcementOwnership` directly with injected collaborators.
        guard !RuntimeEnvironment.isUnitTestHost, !RuntimeEnvironment.isDemoFixture else { return }

        guard state.phase == .locked else {
            if runtimeState.ownershipNeedsUnlockedReleaseCheck
                || runtimeState.standingByOwner != nil {
                EnforcementOwnership.release()
                runtimeState.ownershipNeedsUnlockedReleaseCheck = false
            }
            runtimeState.standingByOwner = nil
            return
        }

        runtimeState.ownershipNeedsUnlockedReleaseCheck = true
        switch EnforcementOwnership.acquire() {
        case .acquired:
            if let previous = runtimeState.standingByOwner {
                blockedLogger.info(
                    "took over enforcement; \(previous.displayName, privacy: .public) no longer owns it"
                )
                runtimeState.standingByOwner = nil
            }
        case .deniedHeldBy(let owner):
            if runtimeState.standingByOwner != owner {
                blockedLogger.info(
                    "standing by — \(owner.displayName, privacy: .public) already enforces this curfew"
                )
                runtimeState.standingByOwner = owner
            }
        }
    }
}

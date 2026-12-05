import CurfewKit
import Foundation

extension SunriseModelRuntime {
    /// Called after each reconcile. A helper that is still connecting, or a
    /// charger that was bumped, is not worth telling anyone about.
    func observeWakeBlock(at now: Date) {
        let blocked = status.blocksWake
        let lasted = wakeBlock.observe(blocked ? true : nil, at: now) >= 60
        if isWakeBlocked != (blocked && lasted) {
            isWakeBlocked.toggle()
        }
    }
}

extension SunriseWakeCoordinator.Status {
    var blocksWake: Bool {
        switch self {
        case .helperUnavailable, .requestRejected, .batteryExcluded: true
        case .disabled, .waitingForSchedule, .scheduled, .displayRequested, .dismissed: false
        }
    }
}

@MainActor
extension CurfewAppModel {
    /// What stops the next wake, in the same words as the Sunrise pane, while
    /// the person can still do something about it.
    var sunriseWakeNotice: SunriseWakeStatusCopy? {
        guard sunriseRuntime.isWakeBlocked, restAppearance.sunriseWakeEnabled,
              isCurfewOnForSunrise else { return nil }
        // A laptop spends most days on battery. It matters when the evening is
        // close, because that is when it needs the charger.
        if sunriseStatus == .batteryExcluded {
            guard let lock = state.lockDate,
                  lock.timeIntervalSince(currentTime) <= 2 * 3600 else { return nil }
        }
        return SunriseWakeStatusCopy.resolve(
            wakeEnabled: true, curfewOn: true, status: sunriseStatus,
            plan: sunriseWakePlan, now: currentTime
        )
    }
}

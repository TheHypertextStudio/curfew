import CurfewKit
import Foundation

extension CurfewAppModel {
    /// Companion-only schedule presentation; never a source of restriction authority.
    var restCompanionSnapshot: RestSceneSnapshot {
        // Prefer the active locked interval (covering Call it a day, extensions,
        // and snoozes) so the screen saver handoff renders the exact same sky
        // as the lock window.
        if let active = activeRestWindow() {
            return RestSceneSnapshot(
                version: 1, expiresAt: active.unlockDate.addingTimeInterval(3600),
                appearance: restAppearance, lockDate: active.lockDate,
                unlockDate: active.unlockDate
            )
        }
        var occurrence: ScheduleWindow?
        // Include the previous night through its stable morning expiry. This
        // is presentation from the local schedule, independent of wake opt-in.
        for offset in -1 ... 8 {
            guard let day = sunriseCalendar.date(byAdding: .day, value: offset, to: currentTime),
                  let candidate = settings.schedule.scheduleWindow(
                      for: day,
                      calendar: sunriseCalendar
                  ),
                  candidate.lockDate.timeIntervalSince1970.isFinite,
                  candidate.unlockDate.timeIntervalSince1970.isFinite,
                  candidate.lockDate < candidate.unlockDate,
                  candidate.unlockDate.addingTimeInterval(3600) > currentTime
            else { continue }
            if let occurrence, occurrence.unlockDate <= candidate.unlockDate {
                continue
            }
            occurrence = candidate
        }
        return RestSceneSnapshot(
            version: 1, expiresAt: occurrence?.unlockDate.addingTimeInterval(3600) ?? .distantPast,
            appearance: restAppearance, lockDate: occurrence?.lockDate,
            unlockDate: occurrence?.unlockDate
        )
    }

    private func activeRestWindow() -> (lockDate: Date, unlockDate: Date)? {
        guard state.phase == .locked else { return nil }
        let lock = reflectionState.eveningLockDate
            ?? reflectionState.scheduledInterval?.start
            ?? state.lockDate
        let unlock = reflectionState.scheduledInterval?.end ?? state.unlockDate
        guard let lock, let unlock,
              lock.timeIntervalSince1970.isFinite,
              unlock.timeIntervalSince1970.isFinite,
              lock < unlock, unlock != .distantFuture
        else { return nil }
        return (lock, unlock)
    }

    var restBackgroundDirectory: URL {
        isDemoSession
            ? FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-demo-rest-backgrounds")
            : SharedPaths.applicationSupport.appendingPathComponent("rest-backgrounds")
    }

    /// A lightweight local-store adapter; appearance never enters synced settings.
    var restAppearanceStore: RestAppearancePreferencesStore {
        RestAppearancePreferencesStore(defaults: settingsStore.storageDefaults)
    }
}

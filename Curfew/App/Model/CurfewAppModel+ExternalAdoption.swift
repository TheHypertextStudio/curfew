import CurfewKit
import Foundation

/// Adopts non-schedule preference edits written by external tools (`curfew-ctl`)
/// without requiring an app restart, and answers the Today actions they filed.
@MainActor
extension CurfewAppModel {
    func adoptExternalPreferencesIfNeeded() {
        let token = externalPreferencesCoordinator.currentToken()
        guard token != nil, token != lastExternalPreferencesToken else { return }
        lastExternalPreferencesToken = token
        scheduleTodayActionRequests()

        reflectionState.configuration = settingsStore.loadReflectionConfiguration()
        loadSunrisePreferences()

        let updatedAppearance = restAppearanceStore.load()
        if updatedAppearance != restAppearance {
            restAppearance = updatedAppearance
        }

        let savedConsent = settingsStore.loadAutomaticScheduleConsent()
        let resolvedConsent = AutomaticScheduleConsentPolicy.isEnabled(
            savedConsent: savedConsent,
            hasCompletedInitialSetup: settings.hasCompletedInitialSetup,
            flavor: flavor
        )
        // Turning enforcement off while locked waits until the session ends.
        if !(state.phase == .locked && !resolvedConsent) {
            hasExplicitAutomaticScheduleConsent = savedConsent != nil &&
                !settingsStore.wasAutomaticScheduleConsentMigrated()
            if automaticScheduleEnabled != resolvedConsent {
                automaticScheduleEnabled = resolvedConsent
            }
        }

        if let stored = try? settingsStore.loadChecked() {
            var next = settings
            if state.phase == .locked {
                for limit in WeeklyLimit.allCases where stored[limit] < next[limit] {
                    next[limit] = stored[limit]
                }
            } else {
                for limit in WeeklyLimit.allCases {
                    next[limit] = stored[limit]
                }
                next.pendingLimitChanges = stored.pendingLimitChanges
            }
            if next != settings {
                settings = next
            }
        }

        runtimeState.oneThingRevision += 1
        runtimeState.journalRevision += 1

        if restRuntime.configured {
            Task { [weak self] in
                await self?.reconcileSunriseWake()
            }
        }
    }
}

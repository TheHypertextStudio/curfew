import AppKit
import CurfewKit
import Foundation
import Observation
import ServiceManagement

/// Registers user-session recovery independently of the optional root daemon.
@MainActor
@Observable
final class BackgroundServiceManager {
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var lastError: String?
    private(set) var supervisorHealthError: String?
    private(set) var supervisorLastCheckedAt: Date?
    let isAvailable: Bool

    private let service: any AppServiceControlling
    private let preferences: UserDefaults?
    private let healthStore: SupervisorHealthStore
    private let canUnregister: Bool
    private var lastHealthPollAt: Date?
    private var lastHealthObservationAt: Date?
    private var enabledSince: Date?
    private let retireLegacyGuard: @MainActor () throws -> Void
    private var registrationAttempted = false
    private var legacyRetired = false
    private var upgradeRecoveryInFlight = false
    private var supervisorFault = ContinuousFault<SupervisorFault>()
    private var replacedApp = ReplacedAppPolicy()
    private static let attemptedKey = "curfew.backgroundService.registrationAttempted.v1"
    private static let upgradeKey = "curfew.backgroundService.upgradeRepairVersion.v1"
    /// Set from removal until macOS holds a registration again, so an
    /// interrupted repair is finished on a later launch.
    private static let owedKey = "curfew.backgroundService.registrationOwed.v1"

    nonisolated init(
        service: (any AppServiceControlling)? = nil,
        preferences: UserDefaults? = nil,
        healthStore: SupervisorHealthStore? = nil,
        retireLegacyGuard: (@MainActor () throws -> Void)? = nil
    ) {
        self.isAvailable = service != nil || Self.automaticRegistrationAllowed
        self
            .canUnregister = service != nil ||
            (!RuntimeEnvironment.isUnitTestHost && !RuntimeEnvironment.isDemoFixture)
        self.healthStore = healthStore ?? (Self.automaticRegistrationAllowed && service == nil
            ? .production() : SupervisorHealthStore())
        self.service = service ?? SystemAppServiceController(
            service: SMAppService.agent(plistName: CurfewFlavor.current.supervisorPlistName)
        )
        self.preferences = preferences ?? (Self.automaticRegistrationAllowed ? .standard : nil)
        self.retireLegacyGuard = retireLegacyGuard ?? {
            guard CurfewFlavor.current == .production else { return }
            try PersistentLockdown.production().uninstall()
        }
    }

    nonisolated static var automaticRegistrationAllowed: Bool {
        #if DEBUG
            let debugBuild = true
        #else
            let debugBuild = false
        #endif
        #if DEBUG && CURFEW_STAGING
            let stagingOptIn = Bundle.main.object(
                forInfoDictionaryKey: "CurfewAcceptanceFixture"
            ) as? Bool == true
        #else
            let stagingOptIn = false
        #endif
        return SupervisorRegistrationPolicy.allowsRegistration(
            debugBuild: debugBuild, explicitStagingOptIn: stagingOptIn,
            testHost: RuntimeEnvironment.isUnitTestHost, demo: RuntimeEnvironment.isDemoFixture
        )
    }

    func ensureRegistered() {
        guard isAvailable else { return }
        refreshStatus()
        guard status == .notRegistered || status == .notFound,
              !registrationAttempted,
              preferences?.bool(forKey: Self.attemptedKey) != true ||
              preferences?.bool(forKey: Self.owedKey) == true else { return }
        register()
    }

    func register() {
        guard isAvailable else { return }
        registrationAttempted = true
        preferences?.set(true, forKey: Self.attemptedKey)
        do {
            try service.register()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refreshStatus()
    }

    func refreshStatus() {
        guard isAvailable else { return }
        status = service.status
        if status == .enabled || status == .requiresApproval {
            preferences?.removeObject(forKey: Self.owedKey)
        }
        refreshSupervisorHealthIfNeeded(checkServiceStatus: false)
        guard status == .enabled, !legacyRetired else { return }
        do {
            try retireLegacyGuard()
            legacyRetired = true
            lastError = nil
        } catch {
            lastError = "Curfew could not remove its old recovery agent: \(error.localizedDescription)"
        }
    }

    /// Failure stops uninstall before any schedule or runtime state is removed.
    func unregister() throws {
        guard canUnregister, service.status != .notRegistered,
              service.status != .notFound else { return }
        do {
            try service.unregister()
            status = service.status
            preferences?.removeObject(forKey: Self.attemptedKey)
            preferences?.removeObject(forKey: Self.owedKey)
            registrationAttempted = false
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    /// Unregistering by command, as Homebrew does before an upgrade, must not
    /// remove recovery in the middle of a lockout.
    nonisolated static func removalRefusal(
        _ deadline: LockoutDeadlineRecord?, now: Date
    ) -> String? {
        guard let deadline, now < deadline.scheduledUnlockAt else { return nil }
        return "Background recovery can be removed once curfew lifts."
    }

    /// Registers the supervisor again when an upgrade left it outdated or
    /// unable to start. Agents need no administrator approval.
    func recoverAfterUpgrade(
        appVersion: String, lockoutActive: @MainActor () -> Bool, now: Date = Date(),
        retryDelay: Duration = .seconds(1)
    ) async {
        guard isAvailable, canUnregister, !upgradeRecoveryInFlight,
              status == .enabled else { return }
        let faultFor = supervisorFault.observe(
            SupervisorFault(record: try? healthStore.load(), appVersion: appVersion, now: now),
            at: now
        )
        guard UpgradeRegistrationPolicy.shouldReregister(
            faultFor: faultFor, grace: UpgradeRegistrationPolicy.supervisorGrace,
            appVersion: appVersion,
            attemptedVersion: preferences?.string(forKey: Self.upgradeKey),
            lockoutActive: lockoutActive()
        ) else { return }
        upgradeRecoveryInFlight = true
        defer { upgradeRecoveryInFlight = false }
        preferences?.set(appVersion, forKey: Self.upgradeKey)
        preferences?.set(true, forKey: Self.owedKey)
        do {
            try await service.unregisterAndWait()
        } catch {
            lastError = error.localizedDescription
            return
        }
        enabledSince = nil
        // macOS can refuse a registration made right after a removal.
        for attempt in 1 ... 3 {
            register()
            if lastError == nil {
                return
            }
            if attempt < 3 {
                try? await Task.sleep(for: retryDelay)
            }
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    var isEnabled: Bool {
        status == .enabled
    }

    var isRecoveryHealthy: Bool {
        guard isEnabled, supervisorHealthError == nil,
              let supervisorLastCheckedAt else { return false }
        return SupervisorHealthRecord(lastCheckedAt: supervisorLastCheckedAt)
            .isFresh(at: lastHealthPollAt ?? Date())
    }

    var statusLine: String {
        switch status {
        case .enabled:
            if supervisorHealthError != nil {
                "Background recovery is degraded"
            } else if isRecoveryHealthy {
                "Background recovery is enabled"
            } else {
                "Background recovery is starting"
            }
        case .requiresApproval: "Background recovery needs approval"
        case .notRegistered, .notFound: "Background recovery is not enabled"
        @unknown default: "Background recovery status is unknown"
        }
    }

    var detail: String {
        switch status {
        case .enabled:
            isRecoveryHealthy
                ? "Curfew runs with every window closed and restarts in the background " +
                "after Quit or Force Quit."
                : "The service is registered. Curfew is waiting for a successful supervisor check."
        case .requiresApproval:
            "Allow Curfew in System Settings → General → Login Items & Extensions."
        case .notRegistered, .notFound:
            "Curfew can enforce while it is running, but cannot recover after Quit or Force Quit."
        @unknown default:
            "Open System Settings to check whether Curfew can run in the background."
        }
    }
}

extension BackgroundServiceManager {
    func refreshSupervisorHealthIfNeeded(
        at now: Date = Date(),
        checkServiceStatus: Bool = true
    ) {
        guard isAvailable, shouldPollSupervisorHealth(at: now) else { return }
        lastHealthPollAt = now
        if checkServiceStatus {
            status = service.status
        }
        guard status == .enabled else {
            enabledSince = nil
            lastHealthObservationAt = nil
            supervisorLastCheckedAt = nil
            supervisorHealthError = nil
            return
        }
        if enabledSince == nil {
            enabledSince = now
        }
        pollSupervisorHealthRecord(at: now)
    }

    private func shouldPollSupervisorHealth(at now: Date) -> Bool {
        if let lastHealthObservationAt, now < lastHealthObservationAt {
            let correction = now.timeIntervalSince(lastHealthObservationAt)
            enabledSince = enabledSince?.addingTimeInterval(correction)
            lastHealthPollAt = lastHealthPollAt?.addingTimeInterval(correction)
        }
        lastHealthObservationAt = now
        guard let lastHealthPollAt else { return true }
        let elapsed = now.timeIntervalSince(lastHealthPollAt)
        return elapsed < 0 || elapsed >= 5
    }

    private func pollSupervisorHealthRecord(at now: Date) {
        do {
            guard let record = try healthStore.load() else {
                supervisorLastCheckedAt = nil
                supervisorHealthError = now.timeIntervalSince(enabledSince ?? now) >= 90
                    ?
                    "The supervisor has not checked in. Recovery after Quit is unconfirmed." :
                    nil
                return
            }
            supervisorLastCheckedAt = record.lastCheckedAt
            if !record.isFresh(at: now) {
                supervisorHealthError = "The supervisor has stopped checking in. " +
                    "Curfew may not recover after Quit."
            } else if let failure = record.launchFailure {
                supervisorHealthError = "Curfew could not restart in the background: \(failure)"
            } else {
                supervisorHealthError = nil
            }
        } catch {
            supervisorLastCheckedAt = nil
            supervisorHealthError = "Curfew cannot read its supervisor status: \(error.localizedDescription)"
        }
    }

    /// Whether this copy should quit so the supervisor opens the version that
    /// replaced it. Quitting is only safe while the supervisor is enabled.
    func shouldQuitForReplacement(
        runningVersion: String, installedVersion: String?, mayQuit: Bool, now: Date = Date()
    ) -> Bool {
        guard isAvailable, status == .enabled else { return false }
        return replacedApp.shouldQuit(
            runningVersion: runningVersion, installedVersion: installedVersion,
            supervisor: try? healthStore.load(), mayQuit: mayQuit, now: now
        )
    }
}

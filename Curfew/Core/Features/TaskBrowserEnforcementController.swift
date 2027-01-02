import CurfewKit
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class TaskBrowserEnforcementController {
    private(set) var settings: BrowserIntegrationSettings
    private(set) var viewModel: TaskBrowserEnforcementViewModel
    private(set) var errorMessage: String?

    private let runtime: BrowserNativeRuntime
    private let settingsStore: BrowserIntegrationSettingsStore
    private let now: () -> Date
    @ObservationIgnored private var healthMonitorTask: Task<Void, Never>?
    @ObservationIgnored private let injectedHealthUpdates: AsyncStream<Date>?

    init(
        runtime: BrowserNativeRuntime,
        settingsStore: BrowserIntegrationSettingsStore,
        now: @escaping () -> Date = Date.init,
        healthUpdates: AsyncStream<Date>? = nil
    ) {
        self.runtime = runtime
        self.settingsStore = settingsStore
        self.now = now
        self.injectedHealthUpdates = healthUpdates
        let settings = settingsStore.load()
        self.settings = settings
        let date = now()
        self.viewModel = Self.makeViewModel(
            runtime: runtime,
            settings: settings,
            nativeHealth: runtime.health(at: date),
            at: date
        )
        runtime.coordinator.onAuthenticatedPoll = { [weak self] date in
            self?.recordDocketConnection(at: date)
        }
        runtime.configureEnforcementForStartup(settings.enforcementEnabled)
        runtime.coordinator.replaceMappings(settings.mappings, at: date)
        refresh(at: date)
        if healthUpdates != nil || settings.enforcementEnabled
            || settings.chromeConnectedOnce || runtime.isInstalled() {
            startHealthMonitorIfNeeded()
        }
    }

    deinit {
        healthMonitorTask?.cancel()
    }

    /// Cancels the background health polling task.
    func stop() {
        healthMonitorTask?.cancel()
        healthMonitorTask = nil
    }

    private func startHealthMonitorIfNeeded() {
        guard healthMonitorTask == nil else { return }
        let updates = injectedHealthUpdates ?? Self.fiveSecondHealthUpdates(now: now)
        healthMonitorTask = Task { @MainActor [weak self] in
            for await date in updates {
                guard !Task.isCancelled else { return }
                self?.refresh(at: date)
            }
        }
    }

    func refresh(at date: Date? = nil) {
        let date = date ?? now()
        let nativeHealth = runtime.health(at: date)
        if let health = nativeHealth,
           Self.isFresh(health.extensionSeenAt, at: date),
           !settings.chromeConnectedOnce {
            settings.recordChromeConnection()
            settingsStore.save(settings)
            // Adding the extension is how people ask for website limits, so
            // they start on. Turning them off later is a choice this keeps.
            _ = setEnforcementEnabled(true, at: date)
        }
        let nextViewModel = Self.makeViewModel(
            runtime: runtime,
            settings: settings,
            nativeHealth: nativeHealth,
            at: date
        )
        if viewModel != nextViewModel {
            viewModel = nextViewModel
        }
        if healthMonitorTask == nil,
           settings.enforcementEnabled || settings.chromeConnectedOnce || runtime.isInstalled() {
            startHealthMonitorIfNeeded()
        }
    }

    @discardableResult
    func setEnforcementEnabled(_ enabled: Bool, at date: Date? = nil) -> Bool {
        let date = date ?? now()
        var updatedSettings = settings
        guard enabled || !viewModel.isLockedByWorkBlock,
              updatedSettings.setEnforcementEnabled(enabled) else {
            refresh(at: date)
            return false
        }
        do {
            try runtime.setEnforcementEnabled(enabled, at: date)
            settings = updatedSettings
            settingsStore.save(settings)
            errorMessage = nil
        } catch {
            errorMessage = "Curfew could not update Chrome browser enforcement."
            refresh(at: date)
            return false
        }
        refresh(at: date)
        return true
    }

    func connect(at date: Date? = nil) async throws {
        let date = date ?? now()
        do {
            try await runtime.coordinator.connect(at: date)
            errorMessage = nil
            refresh(at: date)
        } catch {
            errorMessage = "Curfew could not connect to Docket."
            refresh(at: date)
            throw error
        }
    }

    func disconnect(at date: Date? = nil) async throws {
        let date = date ?? now()
        do {
            try await runtime.coordinator.disconnect(at: date)
            errorMessage = nil
            refresh(at: date)
        } catch {
            errorMessage = "Curfew could not disconnect Docket."
            refresh(at: date)
            throw error
        }
    }

    @discardableResult
    func addMapping(
        selector: WorkDestinationSelector,
        destination: String,
        scopeKind: BrowserDestinationScope.Kind,
        at date: Date? = nil
    ) throws -> WorkDestinationMapping {
        let date = date ?? now()
        do {
            let mapping = try settings.addMapping(
                selector: selector,
                destination: destination,
                scopeKind: scopeKind
            )
            settingsStore.save(settings)
            runtime.coordinator.replaceMappings(settings.mappings, at: date)
            errorMessage = nil
            refresh(at: date)
            return mapping
        } catch {
            errorMessage = "Use a valid ID and an exact HTTP or HTTPS origin or path."
            refresh(at: date)
            throw error
        }
    }

    func removeMapping(id: String, at date: Date? = nil) {
        let date = date ?? now()
        settings.removeMapping(id: id)
        settingsStore.save(settings)
        runtime.coordinator.replaceMappings(settings.mappings, at: date)
        errorMessage = nil
        refresh(at: date)
    }

    @discardableResult
    func beginBreak(at date: Date? = nil) -> Bool {
        let date = date ?? now()
        let didBegin = runtime.coordinator.beginBreak(at: date)
        refresh(at: date)
        return didBegin
    }

    private func recordDocketConnection(at date: Date) {
        if !settings.docketConnectedOnce {
            settings.recordDocketConnection()
            settingsStore.save(settings)
        }
        refresh(at: date)
    }

    private static func makeViewModel(
        runtime: BrowserNativeRuntime,
        settings: BrowserIntegrationSettings,
        nativeHealth: BrowserNativeHealth?,
        at date: Date
    ) -> TaskBrowserEnforcementViewModel {
        TaskBrowserEnforcementViewModel(
            settings: settings,
            isAuthorized: runtime.coordinator.isAuthorized,
            lastSuccessfulPoll: runtime.coordinator.lastSuccessfulPoll,
            docketIsHealthy: runtime.coordinator.lastPollIsHealthy,
            nativeHealth: nativeHealth,
            hostIsInstalled: runtime.isInstalled(),
            installationError: runtime.installationError,
            policy: runtime.coordinator.policy(at: date),
            canBeginBreak: runtime.coordinator.canBeginBreak,
            workBlockRunning: runtime.workBlocks.currentPolicy(at: date) != nil,
            now: date
        )
    }

    private static func isFresh(_ date: Date, at now: Date) -> Bool {
        date <= now.addingTimeInterval(5) && now.timeIntervalSince(date) <= 60
    }

    private static func fiveSecondHealthUpdates(
        now: @escaping () -> Date
    ) -> AsyncStream<Date> {
        AsyncStream { continuation in
            let task = Task { @MainActor in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(5))
                    } catch {
                        return
                    }
                    continuation.yield(now())
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

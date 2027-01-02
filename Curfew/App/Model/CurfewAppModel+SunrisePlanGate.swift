import AppKit
import CurfewKit
import Foundation

/// Provider-agnostic daily-plan gate polling, fallback handling, and completion
/// acknowledgment for the Sunrise gate.
@MainActor
extension CurfewAppModel {
    func acknowledgePlanGateFallback() {
        sunriseRuntime.planGateFallbackAcknowledged = true
    }

    func activeSunrisePluginsDirectory() -> URL {
        if let pluginProvider = sunriseRuntime.planGateProvider as? SunrisePlanGatePluginProvider {
            return pluginProvider.directory
        }
        return sunriseRuntime.planGatePluginsDirectory
    }

    func discoverSunrisePlanGatePlugins() -> [SunrisePlanGateManifest] {
        SunrisePlanGateManifest.discover(in: activeSunrisePluginsDirectory())
    }

    func openSunrisePluginsFolder() {
        let directory = activeSunrisePluginsDirectory()
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        NSWorkspace.shared.open(directory)
    }

    func refreshSunrisePlanGate() async {
        guard !isDemoSession else { return }
        if sunriseRuntime.planGateSnapshot == nil,
           case .idle = sunriseRuntime.planGateStatus {
            sunriseRuntime.planGateStatus = .checking
        }
        let status = await sunriseRuntime.planGateProvider.checkGate(at: currentTime)
        sunriseRuntime.planGateStatus = status
        if case .resolved(let snapshot) = status {
            sunriseRuntime.planGateSnapshot = snapshot
            sunriseRuntime.planGateFallbackAcknowledged = false
        }
    }

    func startSunrisePlanGatePolling() {
        sunriseRuntime.planGatePollTask?.cancel()
        sunriseRuntime.planGatePollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await refreshSunrisePlanGate()
                if case .resolved(let snapshot) = sunriseRuntime.planGateStatus,
                   snapshot.isOpen {
                    return
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func stopSunrisePlanGatePolling() {
        sunriseRuntime.planGatePollTask?.cancel()
        sunriseRuntime.planGatePollTask = nil
    }

    func acknowledgeObservedPlanGate() {
        guard !isDemoSession, let snapshot = sunriseRuntime.planGateSnapshot else { return }
        let provider = sunriseRuntime.planGateProvider
        let completion = SunrisePlanGateCompletion(
            gateID: snapshot.gateID,
            completedAt: currentTime,
            note: "Sunrise gate completed."
        )
        let now = currentTime
        Task {
            await provider.acknowledgeCompletion(completion, at: now)
        }
    }
}

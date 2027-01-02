@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct SunrisePlanGatePluginTests {
    private func makeModel(now: Date = SunriseGateTests.localDate(19, 9)) throws -> CurfewAppModel {
        let suite = "SunrisePlanGatePluginTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.schedule = .tenToSix
        settings.hasCompletedInitialSetup = true
        store.save(settings)
        store.saveAutomaticScheduleConsent(true)
        return CurfewAppModel(
            settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                privilegedHelperEnabled: false, calendarEnabled: false
            ),
            activityRecorder: NullActivityRecording(),
            reflectionState: ReflectionRuntimeState(recorder: MemoryReflections()),
            licenseGate: LicenseGate(defaults: defaults),
            lockoutDeadlineStore: .ephemeralForTesting(),
            accountWakeLedgerStore: AccountWakeLedgerStore(
                recordURL: FileManager.default
                    .temporaryDirectory.appendingPathComponent("sunrise-plug-\(UUID()).json")
            ),
            runtimeNow: now,
            enforcementClock: { now }
        )
    }

    @Test("Plugin process environment adds LaunchServices fallback tool paths without duplicates")
    func pluginProcessEnvironmentAugmentsPath() {
        let env = PluginProcessEnvironment.augmentedEnvironment(
            base: ["PATH": "/usr/bin:/bin:/opt/homebrew/bin"],
            homeDirectory: "/Users/test",
            extra: ["CURFEW_SUNRISE_ACTION": "check"]
        )
        #expect(env["CURFEW_SUNRISE_ACTION"] == "check")
        let parts = env["PATH"]?.split(separator: ":").map(String.init) ?? []
        #expect(parts.prefix(3) == ["/usr/bin", "/bin", "/opt/homebrew/bin"])
        #expect(parts.contains("/usr/local/bin"))
        #expect(parts.contains("/Users/test/.local/bin"))
        #expect(parts.contains("/Users/test/.local/share/mise/shims"))
        #expect(parts.filter { $0 == "/opt/homebrew/bin" }.count == 1)

        let folder = URL(fileURLWithPath: "/tmp/plugins/demo", isDirectory: true)
        let absolute = Process()
        PluginProcessEnvironment.configure(
            absolute, command: "/opt/homebrew/bin/node", arguments: ["gate.mjs"],
            folder: folder, environment: env
        )
        #expect(absolute.executableURL?.path == "/opt/homebrew/bin/node")
        #expect(absolute.arguments == ["gate.mjs"])

        let relative = Process()
        PluginProcessEnvironment.configure(
            relative, command: "./gate.sh", arguments: ["--check"],
            folder: folder, environment: env
        )
        #expect(relative.executableURL?.path == "/tmp/plugins/demo/gate.sh")
        #expect(relative.arguments == ["--check"])

        let bare = Process()
        PluginProcessEnvironment.configure(
            bare, command: "node", arguments: ["./gate.mjs"],
            folder: folder, environment: env
        )
        #expect(bare.executableURL?.path == "/usr/bin/env")
        #expect(bare.arguments == ["node", "./gate.mjs"])
    }

    @Test("Plugin runner surfaces stderr detail on non-zero exit and decodes valid output")
    func pluginProcessRunnerSurfacesStderrAndOutput() async throws {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("plan-gate-proc-\(UUID().uuidString)", isDirectory: true)
        let pluginDir = temp.appendingPathComponent("planner", isDirectory: true)
        try FileManager.default.createDirectory(at: pluginDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let scriptURL = pluginDir.appendingPathComponent("gate.sh")
        let payload = """
        {"schemaVersion":"sunrise-gate/1","gateID":"g-ok","providerName":"Planner","state":"open"}
        """
        let script = """
        #!/bin/sh
        if [ "$FAIL" = "1" ]; then
          echo "Not signed in yet." >&2
          exit 1
        fi
        printf '%s\\n' '\(payload)'
        """
        try Data(script.utf8).write(to: scriptURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: scriptURL.path
        )

        let manifest = """
        {
          "schemaVersion": "sunrise-gate-plugin/1",
          "id": "planner",
          "name": "Planner",
          "command": "./gate.sh",
          "supportsAcknowledge": false
        }
        """
        try Data(manifest.utf8).write(to: pluginDir.appendingPathComponent("plugin.json"))

        let provider = SunrisePlanGatePluginProvider(directory: temp)
        let okStatus = await provider.checkGate(at: Date(timeIntervalSince1970: 1_800_000_000))
        guard case .resolved(let snapshot) = okStatus else {
            Issue.record("Expected resolved snapshot, got \(okStatus)")
            return
        }
        #expect(snapshot.gateID == "g-ok")
        #expect(snapshot.isOpen)

        setenv("FAIL", "1", 1)
        defer { unsetenv("FAIL") }
        let failStatus = await provider.checkGate(at: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(failStatus == .unavailable("Planner: Not signed in yet."))
    }

    @Test("Model discovery lists sunrise-gate plugins and ignores work-block plugins")
    func modelDiscoversOnlySunriseGatePlugins() throws {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("plan-gate-disc-\(UUID().uuidString)", isDirectory: true)
        let plannerDir = temp.appendingPathComponent("planner", isDirectory: true)
        let workBlockDir = temp.appendingPathComponent("work-only", isDirectory: true)
        try FileManager.default.createDirectory(at: plannerDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: workBlockDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let plannerManifest = """
        {
          "schemaVersion": "sunrise-gate-plugin/1",
          "id": "planner",
          "name": "Planner",
          "command": "./gate.sh",
          "supportsAcknowledge": true
        }
        """
        try Data(plannerManifest.utf8).write(to: plannerDir.appendingPathComponent("plugin.json"))

        let workBlockManifest = """
        {
          "schemaVersion": "work-block-plugin/1",
          "id": "work-only",
          "name": "Work Only",
          "command": "./run.sh"
        }
        """
        try Data(workBlockManifest.utf8).write(
            to: workBlockDir.appendingPathComponent("plugin.json")
        )

        let model = try makeModel()
        model.sunriseRuntime.planGateProvider = SunrisePlanGatePluginProvider(directory: temp)
        let discovered = model.discoverSunrisePlanGatePlugins()
        #expect(discovered.map(\.id) == ["planner"])
        #expect(discovered.map(\.name) == ["Planner"])
    }
}

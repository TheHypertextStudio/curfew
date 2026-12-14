@testable import curfew_ctl
@testable import CurfewKit
import Foundation
import Testing

struct DoctorCommandTests {
    @Test("Healthy configuration passes every check without creating absent SQLite stores")
    func healthyInstallationPassesAllChecks() throws {
        let fixture = try makeFixture(prefix: "doctor-healthy")
        defer { fixture.cleanup() }
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        fixture.settingsStore.save(settings)
        fixture.settingsStore.saveAutomaticScheduleConsent(true)

        let now = Date(timeIntervalSince1970: 1_780_000_000)
        try fixture.statusStore.save(CurfewObservedStatus(
            evaluation: CurfewEvaluation(
                phase: .working, warningStage: .none, minutesRemaining: 45,
                canRequestExtension: false, lockDate: nil, unlockDate: nil
            ),
            observedAt: now, enforcementRunning: true, ownsLockout: true
        ))
        try fixture.supervisorStore.save(SupervisorHealthRecord(lastCheckedAt: now))

        let report = DoctorCommand.diagnose(
            now: now,
            settingsStore: fixture.settingsStore,
            flavor: .production,
            statusStore: fixture.statusStore,
            daemonStore: fixture.daemonStore,
            supervisorStore: fixture.supervisorStore,
            breakGlassStore: fixture.breakGlassStore,
            activityURL: fixture.activityURL,
            reflectionURL: fixture.reflectionURL
        )

        #expect(report.healthy)
        #expect(report.checks.count == 6)
        #expect(report.checks.allSatisfy { $0.outcome == "ok" })
        #expect(!FileManager.default.fileExists(atPath: fixture.activityURL.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.reflectionURL.path))
        let plain = DoctorCommand.formatPlain(report)
        #expect(plain.contains("[ok] settings:"))
    }

    @Test("Corrupt durable schedule fails settings check without touching disk")
    func corruptScheduleFailsSettingsCheckWithoutModifyingDisk() throws {
        let fixture = try makeFixture(prefix: "doctor-corrupt")
        defer { fixture.cleanup() }
        let raw = Data("{corrupt json".utf8)
        try raw.write(to: fixture.scheduleURL)

        let report = DoctorCommand.diagnose(
            now: Date(),
            settingsStore: fixture.settingsStore,
            flavor: .production,
            statusStore: fixture.statusStore,
            daemonStore: fixture.daemonStore,
            supervisorStore: fixture.supervisorStore,
            breakGlassStore: fixture.breakGlassStore,
            activityURL: fixture.activityURL,
            reflectionURL: fixture.reflectionURL
        )

        #expect(!report.healthy)
        let settingsCheck = try #require(report.checks.first { $0.name == "settings" })
        #expect(settingsCheck.outcome == "fail")
        #expect(try Data(contentsOf: fixture.scheduleURL) == raw)
    }

    @Test("Degraded app observation fails app check and missing observation warns")
    func degradedAndMissingAppObservation() throws {
        let fixture = try makeFixture(prefix: "doctor-app")
        defer { fixture.cleanup() }
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        fixture.settingsStore.save(settings)
        fixture.settingsStore.saveAutomaticScheduleConsent(true)

        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let missingReport = DoctorCommand.diagnose(
            now: now,
            settingsStore: fixture.settingsStore,
            flavor: .production,
            statusStore: fixture.statusStore,
            daemonStore: fixture.daemonStore,
            supervisorStore: fixture.supervisorStore,
            breakGlassStore: fixture.breakGlassStore,
            activityURL: fixture.activityURL,
            reflectionURL: fixture.reflectionURL
        )
        let missingApp = try #require(missingReport.checks.first { $0.name == "app" })
        #expect(missingApp.outcome == "warn")

        try fixture.statusStore.save(CurfewObservedStatus(
            evaluation: .locked(lockDate: now, unlockDate: now.addingTimeInterval(600)),
            observedAt: now, enforcementRunning: true, ownsLockout: true,
            protectionHealthy: false, healthCode: "no_accessibility"
        ))
        let degradedReport = DoctorCommand.diagnose(
            now: now,
            settingsStore: fixture.settingsStore,
            flavor: .production,
            statusStore: fixture.statusStore,
            daemonStore: fixture.daemonStore,
            supervisorStore: fixture.supervisorStore,
            breakGlassStore: fixture.breakGlassStore,
            activityURL: fixture.activityURL,
            reflectionURL: fixture.reflectionURL
        )
        let degradedApp = try #require(degradedReport.checks.first { $0.name == "app" })
        #expect(degradedApp.outcome == "fail")
        #expect(degradedApp.message.contains("no_accessibility"))
        #expect(degradedApp.action != nil)
        #expect(!degradedReport.healthy)
    }

    @Test("Active break-glass release surfaces a warning check")
    func activeBreakGlassProducesWarningCheck() throws {
        let fixture = try makeFixture(prefix: "doctor-break-glass")
        defer { fixture.cleanup() }
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        _ = try fixture.breakGlassStore.issue(
            reason: "Testing active emergency recovery check in doctor.",
            issuedBy: "tester@host",
            now: now
        )

        let report = DoctorCommand.diagnose(
            now: now.addingTimeInterval(60),
            settingsStore: fixture.settingsStore,
            flavor: .production,
            statusStore: fixture.statusStore,
            daemonStore: fixture.daemonStore,
            supervisorStore: fixture.supervisorStore,
            breakGlassStore: fixture.breakGlassStore,
            activityURL: fixture.activityURL,
            reflectionURL: fixture.reflectionURL
        )

        let bgCheck = try #require(report.checks.first { $0.name == "break_glass" })
        #expect(bgCheck.outcome == "warn")
    }

    private struct DoctorFixture {
        let suite: String
        let defaults: UserDefaults
        let directory: URL
        let scheduleURL: URL
        let settingsStore: CurfewSettingsStore
        let statusStore: CurfewObservedStatusStore
        let daemonStore: PrivilegedDaemonStateStore
        let supervisorStore: SupervisorHealthStore
        let breakGlassStore: BreakGlassStore
        let activityURL: URL
        let reflectionURL: URL

        func cleanup() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture(prefix: String) throws -> DoctorFixture {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let scheduleURL = directory.appendingPathComponent("local-schedule.json")
        return DoctorFixture(
            suite: suite,
            defaults: defaults,
            directory: directory,
            scheduleURL: scheduleURL,
            settingsStore: CurfewSettingsStore(defaults: defaults, scheduleRecordURL: scheduleURL),
            statusStore: CurfewObservedStatusStore(
                fileURL: directory.appendingPathComponent("status.json")
            ),
            daemonStore: PrivilegedDaemonStateStore(
                stateURL: directory.appendingPathComponent("lockout-state.json")
            ),
            supervisorStore: SupervisorHealthStore(
                recordURL: directory.appendingPathComponent("supervisor-health.json")
            ),
            breakGlassStore: BreakGlassStore(
                recordURL: directory.appendingPathComponent("break-glass.json"),
                secretURL: directory.appendingPathComponent("break-glass.key")
            ),
            activityURL: directory.appendingPathComponent("activity.sqlite3"),
            reflectionURL: directory.appendingPathComponent("reflections.sqlite3")
        )
    }
}

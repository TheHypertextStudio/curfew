@testable import Curfew
@testable import CurfewKit
import Observation
import os
import SwiftUI
import Testing

@MainActor
struct AppArchitectureIsolationTests {
    @Test("Independent CurfewAppModel instances keep isolated runtime state")
    func modelsIsolateRuntimeState() throws {
        let modelA = makeTestAppModel()
        let modelB = makeTestAppModel()

        let auditDirA = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-audit-a-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: auditDirA) }
        let writerA = try AuditLogWriter(
            stream: .app,
            directory: auditDirA,
            baseName: "curfew",
            filePermissions: 0o600
        )
        let logA = AuditLog(stream: .app, writer: writerA)

        modelA.auditLogOverride = logA
        #expect(modelA.auditLog === logA)
        #expect(modelB.auditLog !== logA)

        modelA.runtimeState.standingByOwner = EnforcementOwner(
            flavor: "production",
            bundleIdentifier: "studio.hypertext.apps.curfew",
            displayName: "Curfew",
            processIdentifier: 4242,
            acquiredAt: Date()
        )
        #expect(modelA.enforcementStandingBy?.processIdentifier == 4242)
        #expect(modelB.enforcementStandingBy == nil)
    }

    @Test("AccountSyncEngine notifies Observation tracking when syncStatus changes")
    func accountSyncEnginePublishesViaObservation() {
        let engine = AccountSyncEngine(transport: NoOpAccountSyncTransport())
        let tracked = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = engine.syncStatus
        } onChange: {
            tracked.withLock { $0 = true }
        }
        engine.start(enrollment: AccountDeviceEnrollment(
            deviceID: UUID(),
            keyEpoch: 1,
            enrolledAt: Date()
        ))
        #expect(tracked.withLock { $0 })
    }

    @Test("AccountEnrollmentController notifies Observation tracking when state changes")
    func accountEnrollmentPublishesViaObservation() async {
        let controller = AccountEnrollmentController(
            secretStore: ObservationMemorySecretStore(),
            oauth: FailingObservationOAuth()
        )
        let tracked = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = controller.state
        } onChange: {
            tracked.withLock { $0 = true }
        }
        await controller.signIn()
        #expect(tracked.withLock { $0 })
    }

    @Test("TaskBrowserEnforcementController uses Observation tracking cleanly")
    func browserControllerPublishesViaObservation() async throws {
        let fixture = try LiveHealthFixture(enforcementEnabled: true)
        let controller = await fixture.makeController()

        let unchangedFired = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = controller.viewModel
        } onChange: {
            unchangedFired.withLock { $0 = true }
        }
        controller.refresh(at: fixture.clock.now)
        #expect(!unchangedFired.withLock { $0 })

        let changedFired = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = controller.viewModel
        } onChange: {
            changedFired.withLock { $0 = true }
        }
        _ = controller.setEnforcementEnabled(false, at: fixture.clock.now)
        #expect(changedFired.withLock { $0 })
    }

    @Test("CurfewAppModel injects ShutdownControlling")
    func modelAcceptsShutdownControllerInjection() {
        let spy = ShutdownControllerSpy(results: [true])
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            activityRecorder: NullActivityRecording(),
            shutdownController: spy
        )
        #expect((model.shutdownController as AnyObject) === spy)
    }

    @Test("Settings and setup share one account enrollment, built on first use")
    func accountEnrollmentIsSharedAndLazy() {
        var builds = 0
        let owner = AccountEnrollmentOwner {
            builds += 1
            return AccountEnrollmentController(
                secretStore: ObservationMemorySecretStore(),
                oauth: FailingObservationOAuth()
            )
        }
        #expect(builds == 0)
        let first = owner.controller
        #expect(owner.controller === first)
        #expect(builds == 1)
    }

    @Test("Today's one thing cache belongs to its model")
    func oneThingCacheIsIsolated() {
        let modelA = makeTestAppModel()
        let modelB = makeTestAppModel()
        modelA.runtimeState.oneThingRevision = 4
        _ = modelA.todaysOneThing
        #expect(modelA.runtimeState.oneThingCache?.key.revision == 4)
        #expect(modelB.runtimeState.oneThingCache == nil)
        #expect(modelB.runtimeState.oneThingRevision == 0)
    }

    @Test("The environment carries display sleep and defaults to awake")
    func environmentCarriesDisplaySleep() {
        var env = EnvironmentValues()
        #expect(!env.areDisplaysAsleep)

        let displays = DisplayActivityState(observeWorkspaceNotifications: false)
        displays.handleDisplaySleep()
        env.areDisplaysAsleep = displays.areDisplaysAsleep
        #expect(env.areDisplaysAsleep)
    }
}

@MainActor
private final class FailingObservationOAuth: AccountOAuthEnrolling {
    func signIn(
        presentationWindow _: NSWindow?,
        authorizationURLHandler _: @escaping @MainActor (URL) -> Void
    ) async throws -> AccountOAuthGrant {
        throw AccountOAuthEnrollmentError.authorizationRejected
    }

    func cancelSignIn() {}
}

@MainActor
private final class ObservationMemorySecretStore: AccountSecretStoring {
    private var values: [String: Data] = [:]
    func data(for account: String) throws -> Data? {
        values[account]
    }

    func save(_ data: Data, for account: String) throws {
        values[account] = data
    }

    func delete(_ account: String) throws {
        values.removeValue(forKey: account)
    }
}

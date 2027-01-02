import AppKit
@testable import Curfew
import CurfewKit
import EventKit
import Foundation
import Observation
import Testing

/// Regression tests verifying reactive observation, background event delivery,
/// and 1 Hz main-thread caching invariants across ``CurfewAppModel``.
@MainActor
struct ReactiveStateAuditTests {
    @Test("schedulePersistenceError emits an Observation notification synchronously")
    func schedulePersistenceErrorIsObserved() {
        let model = makeModel()
        var observed = false
        withObservationTracking {
            _ = model.schedulePersistenceError
        } onChange: {
            observed = true
        }
        model.schedulePersistenceError = "Disk full"
        #expect(observed)
    }

    @Test("Saving or toggling One Thing emits an Observation notification without ticking")
    func oneThingRevisionIsObserved() {
        let model = makeModel()
        model.reflectionState.recorder = InMemoryReflectionRecording()
        #expect(model.saveTodaysOneThing("Ship reactive audit"))

        var observed = false
        withObservationTracking {
            _ = model.todaysOneThing
        } onChange: {
            observed = true
        }
        model.setOneThingDone(true)
        #expect(observed)
    }

    @Test("retainScheduledRestInterval suppresses redundant reflectionState mutations")
    func retainScheduledRestIntervalIsGuarded() {
        let model = makeModel()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let eval = CurfewEvaluation(
            phase: .locked,
            warningStage: .none,
            minutesRemaining: 0,
            canRequestExtension: false,
            lockDate: start,
            unlockDate: start.addingTimeInterval(8 * 3600)
        )
        model.retainScheduledRestInterval(from: eval)

        var observed = false
        withObservationTracking {
            _ = model.reflectionState.scheduledPhase
            _ = model.reflectionState.scheduledInterval
        } onChange: {
            observed = true
        }
        model.retainScheduledRestInterval(from: eval)
        #expect(!observed)
    }

    @Test("handleNewMCPRequests activates and opens the main window when queueing")
    func queuedMCPRequestOpensMainWindow() {
        let router = AppRouterSpy()
        let model = makeModel(router: router)
        model.aiConsentPolicy = .queue
        let request = MCPPendingRequest(
            tool: .setSchedule,
            argumentsJSON: #"{"weekday":"monday","lock_time":"18:00"}"#
        )

        model.handleNewMCPRequests([request])

        #expect(model.pendingMCPRequests.contains { $0.id == request.id })
        #expect(router.activateCallCount >= 1)
        #expect(router.openedWindows.contains(MainWorkspaceSection.windowID))
    }

    @Test("AccountEnrollmentOwner.bind persists ready enrollment without Settings open")
    func enrollmentOwnerBindsReadyEnrollment() async {
        let model = makeModel()
        let controller = AccountEnrollmentController(
            secretStore: EnrollmentRecoveryMemorySecretStore(),
            oauth: UnusedOAuthEnrolling(),
            devices: UnusedDeviceEnrolling(),
            authorizationLinkClipboard: NoOpLinkClipboard(),
            transactionLockTestURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("lock-\(UUID().uuidString)")
        )
        let owner = AccountEnrollmentOwner(makeController: { controller })
        owner.bind(to: model)
        _ = owner.controller

        let ready = AccountDeviceEnrollment(deviceID: UUID(), keyEpoch: 1, enrolledAt: Date())
        controller.state = .ready(ready)
        await Task.yield()

        #expect(model.settings.accountSync.enrollment == ready)
    }

    @Test("journalRevision increments on One Thing, reflection, and sync updates")
    func journalRevisionTracksMutations() {
        let model = makeModel()
        model.reflectionState.recorder = InMemoryReflectionRecording()
        model.settings.accountSync.enrollment = AccountDeviceEnrollment(
            deviceID: UUID(), keyEpoch: 1, enrolledAt: model.currentTime
        )
        let start = model.runtimeState.journalRevision
        _ = model.saveTodaysOneThing("Audit revision counter")
        let afterSave = model.runtimeState.journalRevision
        model.setOneThingDone(true)
        let afterDone = model.runtimeState.journalRevision

        let checkpoint = AccountCheckpointSnapshot(entries: [], recordIDs: [])
        model.reconcileCheckpoints(with: checkpoint)
        let afterCheckpoint = model.runtimeState.journalRevision

        #expect(afterSave > start)
        #expect(afterDone > afterSave)
        #expect(afterCheckpoint > afterDone)
    }

    @Test("mirrorWidgetState caches weekRhythm queries across unchanged 1 Hz ticks")
    func widgetMirrorCachesWeekRhythm() {
        let recorder = AuditActivityRecorder()
        let sink = AuditWidgetMirrorSink()
        let model = makeModel(activityRecorder: recorder, widgetSink: sink)
        model.currentTime = Date(timeIntervalSince1970: 1_800_000_000)
        let beforeCount = recorder.eventsCallCount

        model.mirrorWidgetState()
        let firstCount = recorder.eventsCallCount
        model.mirrorWidgetState()
        let secondCount = recorder.eventsCallCount

        #expect(firstCount == beforeCount + 1)
        #expect(secondCount == firstCount)
    }

    @Test("CalendarMonitor observes EKEventStoreChanged while monitoring")
    func calendarMonitorObservesEventStoreChanges() {
        let center = NotificationCenter()
        let source = CountingCalendarEventSource()
        let monitor = CalendarMonitor(
            source: source,
            authorization: { .fullAccess },
            notificationCenter: center
        )
        monitor.requestAccessAndSync()
        let afterStart = source.eventsCalls

        center.post(name: .EKEventStoreChanged, object: nil)
        #expect(source.eventsCalls > afterStart)
        monitor.stop()
    }

    private func makeModel(
        router: AppRouterSpy = AppRouterSpy(),
        activityRecorder: any ActivityRecording = NullActivityRecording(),
        widgetSink: (any WidgetMirrorSink)? = nil
    ) -> CurfewAppModel {
        let suite = "studio.hypertext.curfew.reactive-audit.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: router,
            flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: widgetSink != nil,
                cloudSyncEnabled: false,
                mcpServerEnabled: false,
                privilegedHelperEnabled: false,
                calendarEnabled: false
            ),
            activityRecorder: activityRecorder,
            licenseGate: LicenseGate(defaults: defaults),
            accountSyncEngine: AccountSyncEngine(transport: NoOpAccountSyncTransport()),
            lockoutDeadlineStore: LockoutDeadlineStore(
                recordURL: root.appendingPathComponent("deadline")
            ),
            accountWakeLedgerStore: AccountWakeLedgerStore(
                recordURL: root.appendingPathComponent("wake")
            ),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true),
            runtimeStateStore: EnforcementRuntimeStateStore(),
            widgetMirrorSink: widgetSink
        )
    }
}

@MainActor
private final class AuditActivityRecorder: ActivityRecording {
    private(set) var eventsCallCount = 0
    private(set) var mutationCount = 0

    func recordPhaseTransition(from _: EnforcementPhase, to _: EnforcementPhase, at _: Date) {}
    func recordExtensionGranted(minutes _: Int, at _: Date) { mutationCount &+= 1 }
    func recordOverrideGranted(minutes _: Int, reason _: String, at _: Date) { mutationCount &+= 1 }
    func recordWarningEscalation(stageDescriptor _: String, minutesRemaining _: Int, at _: Date) {}
    func events(in _: ClosedRange<Date>) -> [ActivityEvent] {
        eventsCallCount += 1
        return []
    }

    func exportCSV(in _: ClosedRange<Date>) throws -> String { "" }
    func trim(olderThan _: TimeInterval, now _: Date) {}
}

@MainActor
private final class AuditWidgetMirrorSink: WidgetMirrorSink {
    func write(settings _: CurfewSettings) throws {}
    func write(enforcement _: WidgetEnforcementSnapshot) throws {}
    func reloadTimelines() {}
    func reloadControls() {}
}

private final class CountingCalendarEventSource: CalendarEventSource {
    private(set) var eventsCalls = 0
    var authorizationStatus: EKAuthorizationStatus { .fullAccess }
    @discardableResult func requestFullAccess() async throws -> Bool { true }
    func events(from _: Date, to _: Date) -> [EKEvent] {
        eventsCalls += 1
        return []
    }
}

@MainActor
private struct UnusedOAuthEnrolling: AccountOAuthEnrolling {
    func signIn(
        presentationWindow _: NSWindow?,
        authorizationURLHandler _: @escaping @MainActor (URL) -> Void
    ) async throws -> AccountOAuthGrant { fatalError("unused") }
    func cancelSignIn() {}
}

@MainActor
private struct UnusedDeviceEnrolling: AccountDeviceEnrolling {
    func enroll(grant _: AccountOAuthGrant, deviceID _: UUID) async throws
        -> NativeAccountEnrollmentState { fatalError("unused") }
    func resumeRecoverySetup(recoveryKey _: String, enrollment _: AccountDeviceEnrollment)
        async throws -> NativeAccountEnrollmentState { fatalError("unused") }
    func resumeDeviceRegistration(recoveryKey _: String, enrollment _: AccountDeviceEnrollment)
        async throws -> NativeAccountEnrollmentState { fatalError("unused") }
    func restore(recoveryKey _: String, enrollment _: AccountDeviceEnrollment)
        async throws -> AccountDeviceEnrollment { fatalError("unused") }
}

@MainActor
private final class NoOpLinkClipboard: AccountAuthorizationLinkCopying {
    func copy(_: URL) {}
    func clearIfUnchanged() {}
}

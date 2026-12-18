@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

/// Today commands against a fake app that answers the inbox the way the
/// running app does.
struct TodayCommandTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private final class FakeApp {
        var outcome: TodayActionOutcome = .applied
        var detail: String?
        var received: [TodayAction] = []
        var confirmations: [String] = []
        var answer = true
    }

    private func failure(_ body: () throws -> Any) -> CLIError? {
        do {
            _ = try body()
            return nil
        } catch {
            return error as? CLIError
        }
    }

    private func status(
        phase: EnforcementPhase = .warning, canExtend: Bool = true, running: Bool = true
    ) -> CurfewObservedStatus {
        CurfewObservedStatus(
            evaluation: CurfewEvaluation(
                phase: phase, warningStage: phase == .warning ? .fifteenMinutes : .none,
                minutesRemaining: 15, canRequestExtension: canExtend,
                lockDate: now.addingTimeInterval(900), unlockDate: now.addingTimeInterval(36000)
            ),
            observedAt: now, enforcementRunning: running, ownsLockout: true
        )
    }

    private func withEnvironment(
        status: CurfewObservedStatus?,
        oneThing: StatusOneThing? = nil,
        _ body: (TodayEnvironment, FakeApp, TodayActionInbox) throws -> Void
    ) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("today-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = FakeApp()
        let inbox = TodayActionInbox(directory: directory)
        let coordinator = ExternalPreferencesCoordinator(
            fileURL: directory.appendingPathComponent("external-preferences.stamp")
        )
        let fixedNow = now
        var settings = CurfewSettings.default
        settings.extensionDurationMinutes = 20
        let client = TodayActionClient(
            inbox: inbox, coordinator: coordinator, timeout: 5, now: { fixedNow },
            wait: {
                for request in (try? inbox.pending(at: fixedNow)) ?? [] {
                    app.received.append(request.action)
                    try? inbox.resolve(
                        id: request.id, outcome: app.outcome, detail: app.detail, at: fixedNow
                    )
                }
            }
        )
        let environment = TodayEnvironment(
            status: { status },
            client: client,
            settings: { settings },
            oneThing: { oneThing },
            confirm: { prompt in
                app.confirmations.append(prompt)
                return app.answer
            }
        )
        try body(environment, app, inbox)
        if !app.received.isEmpty {
            #expect(coordinator.currentToken() != nil)
        }
    }

    @Test("More time asks the running app and reports the granted duration")
    func moreTimeApplied() throws {
        try withEnvironment(status: status()) { environment, app, _ in
            let result = try TodayMoreTimeCommand.parse([]).execute(in: environment)
            #expect(app.received == [.moreTime])
            #expect(result["outcome"] as? String == "applied")
            #expect(result["extension_seconds"] as? Int == 1200)
            #expect(result["dry_run"] as? Bool == false)
        }
    }

    @Test("More time needs the app running and an offer on screen")
    func moreTimeUnavailable() throws {
        try withEnvironment(status: nil) { environment, app, _ in
            let error = failure { try TodayMoreTimeCommand.parse([]).execute(in: environment) }
            #expect(error?.exitStatus == 69)
            #expect(app.received.isEmpty)
        }
        try withEnvironment(status: status(canExtend: false)) { environment, app, _ in
            let error = failure { try TodayMoreTimeCommand.parse([]).execute(in: environment) }
            #expect(error?.code == "state.operation_failed")
            #expect(app.received.isEmpty)
        }
    }

    @Test("More time previews without asking the app, and reports the app's refusal")
    func moreTimePreviewAndRefusal() throws {
        try withEnvironment(status: status()) { environment, app, _ in
            let preview = try TodayMoreTimeCommand.parse(["--dry-run"]).execute(in: environment)
            #expect(preview["dry_run"] as? Bool == true)
            #expect(app.received.isEmpty)

            app.outcome = .refused
            app.detail = "No extensions are left this week."
            let error = failure { try TodayMoreTimeCommand.parse([]).execute(in: environment) }
            #expect(error?.message == "No extensions are left this week.")
        }
    }

    @Test("Lock asks for confirmation and does nothing when declined")
    func lockConfirmation() throws {
        try withEnvironment(status: status(phase: .working)) { environment, app, _ in
            app.answer = false
            let declined = try TodayLockCommand.parse([]).execute(in: environment)
            #expect(declined["outcome"] as? String == "declined")
            #expect(app.confirmations.count == 1)
            #expect(app.received.isEmpty)

            app.answer = true
            let locked = try TodayLockCommand.parse([]).execute(in: environment)
            #expect(locked["outcome"] as? String == "applied")
            #expect(app.received == [.lock])
            #expect(locked["unlock_date"] as? String == "2027-01-15T18:00:00Z")
        }
    }

    @Test("Lock with --yes skips the prompt, and --dry-run changes nothing")
    func lockFlags() throws {
        try withEnvironment(status: status(phase: .working)) { environment, app, _ in
            let preview = try TodayLockCommand.parse(["--dry-run"]).execute(in: environment)
            #expect(preview["dry_run"] as? Bool == true)
            #expect(app.received.isEmpty)
            _ = try TodayLockCommand.parse(["--yes"]).execute(in: environment)
            #expect(app.confirmations.isEmpty)
            #expect(app.received == [.lock])
        }
    }

    @Test("Lock is refused outside the running working day")
    func lockOutsideDay() throws {
        try withEnvironment(status: status(phase: .locked)) { environment, app, _ in
            let error = failure { try TodayLockCommand.parse(["--yes"]).execute(in: environment) }
            #expect(error?.exitStatus == 1)
            #expect(app.received.isEmpty)
        }
    }

    @Test("The one thing reads today's answer and sends edits and ticks to the app")
    func oneThing() throws {
        let current = StatusOneThing(text: "Ship billing", done: false)
        try withEnvironment(status: status(), oneThing: current) { environment, app, _ in
            let shown = try TodayOneThingCommand.parse([]).execute(in: environment)
            #expect(shown["one_thing"] as? [String: AnyHashable] == [
                "text": "Ship billing", "done": false
            ])
            #expect(app.received.isEmpty)

            _ = try TodayOneThingCommand.parse(["  Write the launch post "])
                .execute(in: environment)
            _ = try TodayOneThingCommand.parse(["--done"]).execute(in: environment)
            _ = try TodayOneThingCommand.parse(["--not-done"]).execute(in: environment)
            #expect(app.received == [
                .setOneThing("Write the launch post"),
                .markOneThing(done: true),
                .markOneThing(done: false)
            ])
        }
        #expect(throws: (any Error).self) {
            _ = try TodayOneThingCommand.parse(["Ship", "--done"])
        }
        #expect(throws: (any Error).self) { _ = try TodayOneThingCommand.parse(["   "]) }
        #expect(throws: (any Error).self) {
            _ = try TodayOneThingCommand.parse(["--done", "--not-done"])
        }
    }

    @Test("An action the app has started is awaited rather than reported as unchanged")
    func startedAction() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("today-started-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = TodayActionInbox(directory: directory)
        var clock = now
        var ticks = 0
        var started: UUID?
        let client = TodayActionClient(
            inbox: inbox,
            coordinator: ExternalPreferencesCoordinator(
                fileURL: directory.appendingPathComponent("stamp")
            ),
            timeout: 2,
            now: { clock },
            wait: {
                ticks += 1
                for request in (try? inbox.pending(at: clock)) ?? [] {
                    _ = try? inbox.claim(id: request.id, at: clock)
                    started = request.id
                }
                if ticks == 4, let started {
                    try? inbox.resolve(id: started, outcome: .applied, detail: nil, at: clock)
                }
                clock = clock.addingTimeInterval(1)
            }
        )
        #expect(try client.perform(.lock).outcome == .applied)
    }

    @Test("An unanswered action is withdrawn so it can never run late")
    func timeout() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("today-timeout-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = TodayActionInbox(directory: directory)
        var clock = now
        let client = TodayActionClient(
            inbox: inbox,
            coordinator: ExternalPreferencesCoordinator(
                fileURL: directory.appendingPathComponent("stamp")
            ),
            timeout: 2,
            now: { clock },
            wait: { clock = clock.addingTimeInterval(1) }
        )
        let error = failure { try client.perform(.lock) }
        #expect(error?.exitStatus == 69)
        #expect(try inbox.pending(at: now).isEmpty)
    }
}

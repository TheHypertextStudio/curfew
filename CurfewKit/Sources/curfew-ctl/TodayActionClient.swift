import CurfewKit
import Darwin
import Foundation

/// Asks the running app to perform a Today action and waits for its answer.
struct TodayActionClient {
    let inbox: TodayActionInbox
    let coordinator: ExternalPreferencesCoordinator
    var timeout: TimeInterval = 10
    var now: () -> Date = Date.init
    var wait: () -> Void = { usleep(200_000) }

    static var production: Self {
        Self(inbox: TodayActionInbox(), coordinator: ExternalPreferencesCoordinator())
    }

    /// Returns the app's answer. When the app never starts the action, the
    /// request is withdrawn so it cannot run later. An action the app has
    /// started is waited for, since it is already changing the day.
    func perform(_ action: TodayAction) throws -> TodayActionRequest {
        let request = try inbox.submit(action, at: now())
        try coordinator.markChanged()
        if let answered = try answer(to: request.id, by: now().addingTimeInterval(timeout)) {
            return answered
        }
        guard let kept = try inbox.withdraw(id: request.id) else {
            throw CLIError(
                "state.unavailable",
                "Curfew did not answer, so nothing changed.",
                action: "Open Curfew, then run the command again.",
                exitStatus: 69
            )
        }
        if kept.outcome != nil { return kept }
        if let answered = try answer(to: request.id, by: now().addingTimeInterval(timeout)) {
            return answered
        }
        throw CLIError(
            "state.unavailable",
            "Curfew started this but has not said how it went.",
            action: "Run curfew-ctl status to see where the day stands.",
            exitStatus: 69
        )
    }

    private func answer(to id: UUID, by deadline: Date) throws -> TodayActionRequest? {
        while true {
            if let answered = try inbox.request(id: id), answered.outcome != nil {
                return answered
            }
            guard now() < deadline else { return nil }
            wait()
        }
    }
}

/// What a Today command reads and calls, so tests can stand in for the app.
struct TodayEnvironment {
    var status: () -> CurfewObservedStatus?
    var client: TodayActionClient
    var settings: () throws -> CurfewSettings
    var oneThing: () -> StatusOneThing?
    /// Shows the prompt and returns the person's answer.
    var confirm: (String) throws -> Bool

    static func production(options: CLIOptions) -> Self {
        TodayEnvironment(
            status: { CurfewObservedStatusStore().loadFresh(at: Date()) },
            client: .production,
            settings: { try loadSettings() },
            oneThing: { StatusCommand.loadTodaysOneThing(now: Date(), calendar: .current) },
            confirm: { prompt in
                guard !options.json, !options.noInput,
                      isatty(STDIN_FILENO) == 1, isatty(STDERR_FILENO) == 1 else {
                    throw CLIError(
                        "usage.invalid_arguments",
                        "Locking from a script needs --yes.",
                        action: "Run curfew-ctl today lock --yes, or run it in a terminal.",
                        exitStatus: 64
                    )
                }
                CLIText.diagnostic(prompt)
                return ["y", "yes"].contains(readLine()?.lowercased() ?? "")
            }
        )
    }

    /// The app's live status. Today actions need the app because only the
    /// app holds the day's live state.
    func runningStatus() throws -> CurfewObservedStatus {
        guard let status = status() else {
            throw CLIError(
                "state.unavailable",
                "Curfew is not running, so Today cannot change.",
                action: "Open Curfew, then run the command again.",
                exitStatus: 69
            )
        }
        return status
    }

    /// Performs `action` and turns a refusal into the app's own explanation.
    func perform(_ action: TodayAction, refusal: String) throws {
        let answer = try client.perform(action)
        guard answer.outcome == .applied else {
            throw CLIError("state.operation_failed", answer.detail ?? refusal, exitStatus: 1)
        }
    }
}

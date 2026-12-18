import CurfewKit
import Foundation

/// Today actions a person asks for with `curfew-ctl today`.
///
/// The CLI files each request in the ``TodayActionInbox`` next to the
/// external-preferences stamp and touches the stamp. The app answers by
/// running the same method its own Today button runs, so the gates, the weekly
/// extension limit, the durable lock and the Journal behave the same whichever
/// surface the person used. These requests come from a person at a terminal,
/// not an assistant, so they skip the assistant consent policy.
@MainActor
extension CurfewAppModel {
    var todayActionInbox: TodayActionInbox {
        TodayActionInbox(
            directory: externalPreferencesCoordinator.fileURL
                .deletingLastPathComponent()
        )
    }

    /// Answers the inbox after the current tick finishes. Acting inside the
    /// tick would run a second tick within the first, since every Today action
    /// re-evaluates enforcement when it lands.
    func scheduleTodayActionRequests() {
        guard !isDemoSession else { return }
        Task { @MainActor [weak self] in
            self?.applyTodayActionRequests()
        }
    }

    /// Runs every fresh request in the inbox and records the answer.
    func applyTodayActionRequests() {
        let inbox = todayActionInbox
        guard let requests = try? inbox.pending(at: currentTime) else { return }
        for request in requests {
            // The requester withdraws a request it stopped waiting for, so
            // only a request this pass managed to claim may run.
            guard (try? inbox.claim(id: request.id, at: currentTime)) == true else { continue }
            let refusal = refusalForTodayAction(request.action)
            try? inbox.resolve(
                id: request.id,
                outcome: refusal == nil ? .applied : .refused,
                detail: refusal,
                at: currentTime
            )
        }
    }

    /// Performs `action` and returns why it did not happen, or `nil` when it did.
    private func refusalForTodayAction(_ action: TodayAction) -> String? {
        switch action {
        case .setOneThing(let text):
            return saveTodaysOneThing(text) ? nil : "The one thing cannot be blank."
        case .markOneThing(let done):
            guard todaysOneThing != nil else { return "Today has no one thing to mark yet." }
            setOneThingDone(done)
            return nil
        case .moreTime:
            guard state.canRequestExtension else { return "More time is not offered right now." }
            return confirmExtensionRequest(actor: .cli) ? nil : "No extensions are left this week."
        case .lock:
            return callItADay() ? nil :
                "Curfew can end the day only while the working day is running."
        }
    }
}

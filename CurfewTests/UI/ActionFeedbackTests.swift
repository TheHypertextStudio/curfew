@testable import Curfew
import Foundation
import Testing

@MainActor
struct ActionFeedbackTests {
    /// Resets only when the test says the wait is over.
    private final class ManualWait {
        var resume: CheckedContinuation<Void, Never>?
        func wait() async {
            await withCheckedContinuation { resume = $0 }
        }

        func finish() {
            resume?.resume()
            resume = nil
        }
    }

    @Test func aSuccessShowsDoneThenResets() async {
        let wait = ManualWait()
        var announcements: [String] = []
        let feedback = ActionFeedback(
            doneTitle: "Copied", wait: { await wait.wait() }, announce: { announcements.append($0) }
        )
        #expect(feedback.phase == .idle)
        let run = Task { await feedback.run {} }
        while wait.resume == nil { await Task.yield() }
        #expect(feedback.phase == .done)
        #expect(announcements == ["Copied"])
        wait.finish()
        await run.value
        #expect(feedback.phase == .idle)
    }

    @Test func aFailureOffersTryAgainThenResets() async {
        struct Failure: Error {}
        let wait = ManualWait()
        let feedback = ActionFeedback(
            doneTitle: "Sent",
            wait: { await wait.wait() },
            announce: { _ in }
        )
        let run = Task { await feedback.run { throw Failure() } }
        while wait.resume == nil { await Task.yield() }
        #expect(feedback.phase == .failed)
        #expect(ActionFeedback.failedTitle == "Try again")
        wait.finish()
        await run.value
        #expect(feedback.phase == .idle)
    }

    @Test func aSecondPressWhileDoneRestartsTheTimer() async {
        let wait = ManualWait()
        var runs = 0
        let feedback = ActionFeedback(
            doneTitle: "Copied",
            wait: { await wait.wait() },
            announce: { _ in }
        )
        let first = Task { await feedback.run { runs += 1 } }
        while wait.resume == nil { await Task.yield() }
        let earlier = wait.resume
        wait.resume = nil
        let second = Task { await feedback.run { runs += 1 } }
        while wait.resume == nil { await Task.yield() }
        earlier?.resume()
        await first.value
        #expect(feedback.phase == .done)
        wait.finish()
        await second.value
        #expect(feedback.phase == .idle)
        #expect(runs == 2)
    }

    @Test func theResetWaitsThreeSeconds() {
        #expect(ActionFeedback.resetDelay == .seconds(3))
    }
}

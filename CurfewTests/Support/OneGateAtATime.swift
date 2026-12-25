import Testing

/// Runs the tests that carry it one at a time, across suites. SwiftUI keeps
/// one focused field for the whole process, so two gates under test at once
/// take the cursor from each other, which no person's Mac does.
///
/// A trait a suite passes down to its tests has to be a test trait as well;
/// Swift Testing stops the whole run otherwise.
struct OneGateAtATime: SuiteTrait, TestTrait, TestScoping {
    let isRecursive = true

    func provideScope(
        for _: Test, testCase _: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        await GateTurn.shared.take()
        do {
            try await function()
        } catch {
            await GateTurn.shared.give()
            throw error
        }
        await GateTurn.shared.give()
    }
}

extension SuiteTrait where Self == OneGateAtATime {
    static var oneGateAtATime: Self {
        OneGateAtATime()
    }
}

private actor GateTurn {
    static let shared = GateTurn()

    private var isTaken = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func take() async {
        guard isTaken else {
            isTaken = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func give() {
        if waiting.isEmpty {
            isTaken = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}

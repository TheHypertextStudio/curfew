@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Behaviour tests for ``AIConsentPolicy``.
@MainActor
struct AIConsentPolicyTests {
    @Test("Default policy is queue")
    func defaultPolicyIsQueue() {
        // The model initialises aiConsentPolicy = .queue. Tests inject a
        // model directly so we can verify the default without launching the UI.
        let model = makeModel()
        #expect(model.aiConsentPolicy == .queue)
    }

    @Test("All cases have non-empty display names")
    func allCasesHaveDisplayNames() {
        for policy in AIConsentPolicy.allCases {
            #expect(!policy.displayName.isEmpty)
            #expect(!policy.rationale.isEmpty)
        }
    }

    @Test("Policy copy describes only the write tools Curfew actually exposes")
    func policyCopyMatchesLocalToolAuthority() {
        #expect(AIConsentPolicy.queue.displayName == "Ask before making changes")
        #expect(AIConsentPolicy.autoApprove.displayName == "Allow changes automatically")
        #expect(
            AIConsentPolicy.deny.displayName == "Read only"
        )
        #expect(AIConsentPolicy.deny.rationale.contains("cannot make changes"))
        #expect(AIConsentPolicy.autoApprove.rationale.contains("schedule and request extra time"))
        #expect(!AIConsentPolicy.autoApprove.rationale.contains("override"))
    }

    @Test("AIConsentPolicy round-trips through JSON")
    func jsonRoundTrip() throws {
        for policy in AIConsentPolicy.allCases {
            let data = try JSONEncoder().encode(policy)
            let decoded = try JSONDecoder().decode(AIConsentPolicy.self, from: data)
            #expect(decoded == policy)
        }
    }

    @Test("Policy is backed by settings, so it persists across relaunch")
    func policyPersistsThroughSettings() throws {
        let model = makeModel()

        model.aiConsentPolicy = .autoApprove
        #expect(model.settings.aiConsentPolicyRawValue == "autoApprove")

        // Simulates a relaunch: the single source of truth is `settings`, not
        // a standalone in-memory property, so it survives an encode/decode.
        let data = try JSONEncoder().encode(model.settings)
        let decoded = try JSONDecoder().decode(CurfewSettings.self, from: data)
        #expect(decoded.aiConsentPolicyRawValue == "autoApprove")
    }

    @Test("handleNewMCPRequests queues requests under .queue policy")
    func queuePolicyQueuesRequests() {
        let model = makeModel()
        model.aiConsentPolicy = .queue
        let request = MCPPendingRequest(
            tool: .setSchedule,
            argumentsJSON: #"{"weekday":"monday","lock_time":"18:00"}"#
        )

        model.handleNewMCPRequests([request])

        // Use contains rather than count to tolerate stale entries the
        // monitor may have loaded from the developer's live queue file.
        #expect(model.pendingMCPRequests.contains { $0.id == request.id })
    }

    @Test("handleNewMCPRequests does not add duplicates")
    func noDuplicateRequests() {
        let model = makeModel()
        model.aiConsentPolicy = .queue
        let request = MCPPendingRequest(
            tool: .setSchedule,
            argumentsJSON: #"{"weekday":"monday","lock_time":"18:00"}"#
        )

        let countBefore = model.pendingMCPRequests.count
        model.handleNewMCPRequests([request])
        let countAfterFirst = model.pendingMCPRequests.count
        model.handleNewMCPRequests([request])
        let countAfterSecond = model.pendingMCPRequests.count

        // Second call must not add a second copy.
        #expect(countAfterFirst == countBefore + 1)
        #expect(countAfterSecond == countAfterFirst)
    }

    @Test("denyMCPRequest removes the request from pending list")
    func denyRemovesFromPending() {
        let model = makeModel()
        model.aiConsentPolicy = .queue
        let request = MCPPendingRequest(
            tool: .setSchedule,
            argumentsJSON: #"{"weekday":"monday","lock_time":"18:00"}"#
        )

        model.handleNewMCPRequests([request])
        #expect(model.pendingMCPRequests.contains { $0.id == request.id })

        model.denyMCPRequest(request, reason: "Not during working hours")
        #expect(!model.pendingMCPRequests.contains { $0.id == request.id })
    }

    @Test("handleNewMCPRequests denies unapprovable extension requests without queueing")
    func unapprovableExtensionIsNotQueued() {
        let model = makeModel()
        model.aiConsentPolicy = .queue
        model.state = CurfewEvaluation(
            phase: .locked,
            warningStage: .none,
            minutesRemaining: 0,
            canRequestExtension: false,
            lockDate: nil,
            unlockDate: nil,
            trigger: .time
        )
        let request = MCPPendingRequest(
            tool: .requestExtension,
            argumentsJSON: #"{"reason":"finish up"}"#
        )

        model.handleNewMCPRequests([request])
        #expect(!model.pendingMCPRequests.contains { $0.id == request.id })
    }

    @Test("handleNewMCPRequests denies expired requests without queueing")
    func expiredRequestIsNotQueued() {
        let model = makeModel()
        model.aiConsentPolicy = .queue
        let request = MCPPendingRequest(
            tool: .setSchedule,
            argumentsJSON: #"{"weekday":"monday","lock_time":"18:00"}"#,
            requestedAt: Date().addingTimeInterval(-7200)
        )

        model.handleNewMCPRequests([request])
        #expect(!model.pendingMCPRequests.contains { $0.id == request.id })
    }

    @Test("pruneUnavailableMCPRequests removes extension requests once the window closes")
    func pruneUnavailableRemovesClosedExtension() {
        let model = makeModel()
        model.aiConsentPolicy = .queue
        model.state = CurfewEvaluation(
            phase: .warning,
            warningStage: .fifteenMinutes,
            minutesRemaining: 15,
            canRequestExtension: true,
            lockDate: nil,
            unlockDate: nil,
            trigger: .time
        )
        let request = MCPPendingRequest(
            tool: .requestExtension,
            argumentsJSON: #"{"reason":"finish up"}"#
        )

        model.handleNewMCPRequests([request])
        #expect(model.pendingMCPRequests.contains { $0.id == request.id })

        model.state.canRequestExtension = false
        model.pruneUnavailableMCPRequests()
        #expect(!model.pendingMCPRequests.contains { $0.id == request.id })
    }

    @Test("handleNewMCPRequests discards all under .deny policy")
    func denyPolicyDiscards() {
        let model = makeModel()
        model.aiConsentPolicy = .deny
        let request = MCPPendingRequest(
            tool: .setSchedule,
            argumentsJSON: #"{"weekday":"monday","lock_time":"18:00"}"#
        )

        model.handleNewMCPRequests([request])

        // Under deny policy, requests are NOT queued in-memory — they are
        // written back to the file as denied. The specific request must not
        // appear in the pending list.
        #expect(!model.pendingMCPRequests.contains { $0.id == request.id })
    }

    @Test("Consent choices describe the user's decision without write-request jargon")
    func consentLabelsArePlainLanguage() {
        #expect(AIConsentPolicy.queue.displayName == "Ask before making changes")
        #expect(AIConsentPolicy.autoApprove.displayName == "Allow changes automatically")
        #expect(AIConsentPolicy.deny.displayName == "Read only")
        #expect(!AIConsentPolicy.autoApprove.rationale.contains("override"))
    }

    // MARK: - Helpers

    /// An isolated `UserDefaults` suite per call, so mutating `aiConsentPolicy`
    /// (which persists through `settings` since it's the single source of
    /// truth) never leaks into the shared/default domain and pollutes other
    /// tests or runs.
    private func makeModel() -> CurfewAppModel {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting()
        )
    }
}

@testable import CurfewKit
import Foundation
import Testing

struct WorkBlockTriggerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let snorkel = WorkBlockProfile(
        name: "Snorkel", allowList: .init(applicationBundleIDs: ["com.snorkel.app"])
    )

    private func request(_ profile: String = "snorkel", minutes: Double) -> WorkBlockStartRequest {
        WorkBlockStartRequest(
            profile: profile,
            until: now.addingTimeInterval(minutes * 60),
            source: .cli
        )
    }

    @Test func aRequestStartsABlockUntilItsEnd() throws {
        var engine = WorkBlockEngine()
        let result = try engine.start(request(minutes: 60), profiles: [snorkel], at: now)
        #expect(result == WorkBlockStartResult(
            status: .started,
            profile: "Snorkel",
            until: now.addingTimeInterval(3600)
        ))
        let policy = try #require(engine.policy(at: now))
        #expect(policy.blocks.first?.source == .hook)
        #expect(policy.allowList.applicationBundleIDs == ["com.snorkel.app"])
    }

    @Test func aLaterEndExtendsAndAnEarlierEndChangesNothing() throws {
        var engine = WorkBlockEngine()
        _ = try engine.start(request(minutes: 60), profiles: [snorkel], at: now)
        let later = try engine.start(
            request(minutes: 90),
            profiles: [snorkel],
            at: now.addingTimeInterval(60)
        )
        #expect(later.status == .extended)
        let earlier = try engine.start(
            request(minutes: 10),
            profiles: [snorkel],
            at: now.addingTimeInterval(120)
        )
        #expect(earlier == WorkBlockStartResult(
            status: .unchanged,
            profile: "Snorkel",
            until: now.addingTimeInterval(5400)
        ))
        #expect(engine.policy(at: now.addingTimeInterval(5000)) != nil)
    }

    @Test func requestsThatCannotStartABlockAreRefused() {
        var engine = WorkBlockEngine()
        #expect(throws: WorkBlockStartError.unknownProfile("Nope")) {
            try engine.start(request("Nope", minutes: 30), profiles: [snorkel], at: now)
        }
        #expect(throws: WorkBlockStartError.endIsNotInTheFuture) {
            try engine.start(request(minutes: -1), profiles: [snorkel], at: now)
        }
        #expect(throws: WorkBlockStartError.tooLong(maximumHours: 12)) {
            try engine.start(request(minutes: 12 * 60 + 1), profiles: [snorkel], at: now)
        }
        #expect(engine.policy(at: now) == nil)
    }

    @Test func theInboxCarriesARequestToTheAppAndItsResultBack() throws {
        let inbox = WorkBlockInbox(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("inbox-\(UUID().uuidString)", isDirectory: true)
        )
        let submitted = request(minutes: 30)
        try inbox.submit(submitted)
        #expect(inbox.pending() == [submitted])
        let result = WorkBlockStartResult(
            status: .started,
            profile: "Snorkel",
            until: submitted.until
        )
        inbox.complete(submitted.id, with: .success(result))
        #expect(inbox.pending().isEmpty)
        #expect(inbox.outcome(for: submitted.id) == .success(result))
    }

    @Test func theRequestDecodesTheSharedWireFormat() throws {
        let json = #"{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"2027-01-15T08:00:00Z"}"#
        let decoded = try WorkBlockStartRequest.decodeWire(Data(json.utf8), source: .http)
        #expect(decoded.profile == "Snorkel")
        #expect(decoded.until == ISO8601DateFormatter().date(from: "2027-01-15T08:00:00Z"))
        for bad in [
            #"{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"2027-01-15T08:00:00Z","x":"end"}"#,
            #"{"schemaVersion":"work-block-start/2","profile":"Snorkel","until":"2027-01-15T08:00:00Z"}"#,
            #"{"schemaVersion":"work-block-start/1","profile":"","until":"2027-01-15T08:00:00Z"}"#,
            #"{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"tomorrow"}"#
        ] {
            #expect(throws: WorkBlockStartError.self) {
                try WorkBlockStartRequest.decodeWire(Data(bad.utf8), source: .http)
            }
        }
    }
}

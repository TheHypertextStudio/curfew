@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct WorkBlockCoordinatorTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeStore() -> WorkBlockStore {
        WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("work-blocks-\(UUID().uuidString)", isDirectory: true)
        )
    }

    private func snapshot(
        title: String = "Label 40 Snorkel tasks",
        description: String? = nil,
        healthy: Bool = true,
        at date: Date
    ) throws -> BrowserPolicySnapshot {
        try BrowserPolicySnapshot(
            schemaVersion: "browser-policy/1",
            sessionID: #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")),
            task: BrowserVisibleTask(id: "task-1", title: title, description: description),
            tracking: .running,
            scopes: [.validatedOrigin("https://docket.example")],
            grants: [],
            breakEndsAt: nil,
            connectionIsHealthy: healthy,
            generatedAt: date
        )
    }

    @Test func aRunningDocketTaskStartsADocketBlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        try coordinator.observeDocket(snapshot(at: now), at: now)
        let block = try #require(coordinator.currentPolicy(at: now)?.blocks.first)
        #expect(block.source == .docket)
        #expect(block.title == "Label 40 Snorkel tasks")
        #expect(block.plannedEnd == nil)
    }

    @Test func aDocketTaskAndACalendarEventGiveTheJudgeTheirDetails() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let docket = try snapshot(title: "Ship", description: "Finish the judge", at: now)
        coordinator.observeDocket(docket, at: now)
        coordinator.observeCalendar([WorkBlockCalendarEvent(
            id: "e1", title: "Snorkel sync", start: now,
            end: now.addingTimeInterval(1800), isAllDay: false,
            notes: "Notes at https://docs.google.com/document/d/1", url: nil
        )], at: now)
        let contexts = try #require(coordinator.currentPolicy(at: now)).blocks.map(\.context)
        #expect(contexts.contains { $0.details == "Finish the judge" })
        let event = try #require(contexts.first { $0.title == "Snorkel sync" })
        #expect(event.requiredSites.map(\.origin) == ["https://docs.google.com"])
    }

    @Test func aFinishedDocketTaskEndsTheBlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        try coordinator.observeDocket(snapshot(at: now), at: now)
        coordinator.observeDocket(nil, at: now.addingTimeInterval(5))
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(6)) == nil)
    }

    @Test func anUnhealthyDocketConnectionKeepsTheBlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        try coordinator.observeDocket(snapshot(at: now), at: now)
        let later = now.addingTimeInterval(5)
        try coordinator.observeDocket(snapshot(healthy: false, at: later), at: later)
        #expect(coordinator.currentPolicy(at: later)?.state == .unhealthy)
    }

    @Test func withoutProfilesTheBrowserPolicyIsUnchanged() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let docket = try snapshot(at: now)
        coordinator.observeDocket(docket, at: now)
        #expect(coordinator.browserPolicy(from: docket, at: now) == docket)
    }

    @Test func withoutABlockOrDocketChromeHasNoPolicy() {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        #expect(coordinator.browserPolicy(from: nil, at: now) == nil)
    }

    @Test func aBlockStartedByHandLimitsChromeWithoutDocket() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let site = try BrowserDestinationScope.validatedOrigin("https://app.snorkel.ai")
        let profile = WorkBlockProfile(
            name: "Snorkel",
            allowList: .init(applicationBundleIDs: [], webScopes: [site])
        )
        coordinator.saveProfile(profile)
        coordinator.startManualBlock(profile: profile, minutes: 50, at: now)

        let browser = try #require(coordinator.browserPolicy(from: nil, at: now))
        #expect(browser.scopes == [site])
        #expect(browser.grants.isEmpty)
        #expect(browser.breakEndsAt == nil)
        #expect(browser.workBlock == BrowserWorkBlockContext(
            title: "Snorkel",
            endsAt: now.addingTimeInterval(50 * 60),
            startedAt: now,
            canTakeBreak: true
        ))
        let blocked = try NormalizedHTTPDestination("https://youtube.com/watch")
        #expect(!browser.allows(blocked, at: now))

        // The same run of blocks keeps one session, so a blocked page stays valid.
        let later = try #require(
            coordinator.browserPolicy(from: nil, at: now.addingTimeInterval(60))
        )
        #expect(later.sessionID == browser.sessionID)

        // Once the block ends, Chrome opens up again.
        #expect(coordinator.browserPolicy(from: nil, at: now.addingTimeInterval(51 * 60)) == nil)
    }

    @Test func aBreakOpensChromeUntilItEnds() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let profile = WorkBlockProfile(name: "Writing")
        coordinator.saveProfile(profile)
        coordinator.startManualBlock(profile: profile, minutes: 90, at: now)
        #expect(coordinator.requestBreak(at: now.addingTimeInterval(60)))

        let onBreak = try #require(
            coordinator.browserPolicy(from: nil, at: now.addingTimeInterval(120))
        )
        let breakEnd = now.addingTimeInterval(60 + WorkBlockCoordinator.breakLength)
        #expect(onBreak.breakEndsAt == breakEnd)
        let after = try #require(coordinator.browserPolicy(
            from: nil,
            at: breakEnd.addingTimeInterval(1)
        ))
        #expect(after.breakEndsAt == nil)
    }

    @Test func aDocketTaskKeepsItsReviewDuringABlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let docket = try snapshot(at: now)
        coordinator.observeDocket(docket, at: now)
        let browser = try #require(coordinator.browserPolicy(from: docket, at: now))
        #expect(browser.workBlock == nil)
        #expect(browser.task.id == "task-1")
    }

    @Test func aMatchingProfileAddsItsSitesAndApps() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let site = try BrowserDestinationScope.validatedOrigin("https://app.snorkel.ai")
        coordinator.saveProfile(WorkBlockProfile(
            name: "Snorkel",
            allowList: .init(applicationBundleIDs: ["com.apple.Terminal"], webScopes: [site])
        ))
        let docket = try snapshot(at: now)
        coordinator.observeDocket(docket, at: now)
        #expect(coordinator.currentPolicy(at: now)?.allowList.applicationBundleIDs == [
            "com.apple.Terminal"
        ])
        let browser = try #require(coordinator.browserPolicy(from: docket, at: now))
        #expect(browser.scopes == docket.scopes.union([site]))
    }

    @Test func profilesAndTheRunningBlockSurviveARestart() throws {
        let store = makeStore()
        let first = WorkBlockCoordinator(store: store)
        let profile = WorkBlockProfile(name: "Deep work", isDefault: true)
        first.saveProfile(profile)
        try first.observeDocket(snapshot(at: now), at: now)

        let second = WorkBlockCoordinator(store: store)
        #expect(second.profiles == [profile])
        #expect(second.currentPolicy(at: now.addingTimeInterval(1))?.blocks.first?
            .source == .docket)

        second.deleteProfile(id: profile.id)
        #expect(WorkBlockCoordinator(store: store).profiles.isEmpty)
    }

    @Test func aManualBlockRunsForItsChosenLengthWithItsProfile() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let profile = WorkBlockProfile(
            name: "Writing",
            allowList: .init(applicationBundleIDs: ["com.apple.TextEdit"])
        )
        coordinator.saveProfile(profile)
        coordinator.startManualBlock(profile: profile, minutes: 25, at: now)
        let policy = try #require(coordinator.currentPolicy(at: now.addingTimeInterval(60)))
        #expect(policy.blocks.first?.source == .manual)
        #expect(policy.plannedEnd == now.addingTimeInterval(25 * 60))
        #expect(policy.allowList.applicationBundleIDs == ["com.apple.TextEdit"])
    }

    @Test func queuedScriptRequestsStartBlocksAndGetAnAnswer() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        coordinator.saveProfile(WorkBlockProfile(name: "Writing"))
        let inbox = WorkBlockInbox(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("coordinator-inbox-\(UUID().uuidString)", isDirectory: true)
        )
        let good = WorkBlockStartRequest(
            profile: "writing",
            until: now.addingTimeInterval(1800),
            source: .cli
        )
        let unknown = WorkBlockStartRequest(
            profile: "Nope",
            until: now.addingTimeInterval(1800),
            source: .mcp
        )
        try inbox.submit(good)
        try inbox.submit(unknown)
        coordinator.drain(inbox, at: now)
        #expect(inbox.pending().isEmpty)
        #expect(inbox.outcome(for: good.id)
            == .success(.init(
                status: .started,
                profile: "Writing",
                until: now.addingTimeInterval(1800)
            )))
        #expect(inbox.outcome(for: unknown.id) == .failure(.unknownProfile("Nope")))
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(60))?.blocks.first?
            .source == .hook)
    }

    @Test func breakGlassEndsTheRunningBlockOnce() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Writing"),
            minutes: 50,
            at: now
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("break-glass-\(UUID().uuidString)", isDirectory: true)
        let store = BreakGlassStore(
            recordURL: directory.appendingPathComponent("break-glass.json"),
            secretURL: directory.appendingPathComponent(".secret")
        )
        let release = try store.issue(
            reason: "The client call moved and I need Slack now",
            issuedBy: "me@mac",
            now: now.addingTimeInterval(60)
        )
        coordinator.honorBreakGlass(release)
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(61)) == nil)
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Writing"),
            minutes: 25,
            at: now.addingTimeInterval(120)
        )
        coordinator.honorBreakGlass(release)
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(121)) != nil)
    }

    @Test func allowingUntilTheBlockEndsNeedsAReason() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Writing"),
            minutes: 25,
            at: now
        )
        #expect(!coordinator.allowApplication("com.figma.Desktop", reason: "need", at: now))
        #expect(coordinator.allowApplication(
            "com.figma.Desktop", reason: "Export the slides for the review", at: now
        ))
        #expect(try #require(coordinator.currentPolicy(at: now.addingTimeInterval(1)))
            .allowList.applicationBundleIDs.contains("com.figma.Desktop"))
    }

    @Test func oneBreakPerBlock() {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Writing"),
            minutes: 60,
            at: now
        )
        #expect(coordinator.canRequestBreak(at: now))
        #expect(coordinator.requestBreak(at: now))
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(60))?.state == .onBreak)
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(16 * 60))?.state == .active)
        #expect(!coordinator.canRequestBreak(at: now.addingTimeInterval(16 * 60)))
    }

    @Test func thePasswordManagerChoiceIsKept() {
        let store = makeStore()
        WorkBlockCoordinator(store: store).setPasswordManager("com.1password.1password")
        #expect(WorkBlockCoordinator(store: store)
            .passwordManagerBundleID == "com.1password.1password")
    }
}

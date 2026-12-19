@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// How a work block limits Chrome: which sites a block lets through, how a
/// break opens Chrome, and letting one site through for the rest of the block
/// with a reason.
@MainActor
struct WorkBlockWebsiteTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeStore() -> WorkBlockStore {
        WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("work-blocks-\(UUID().uuidString)", isDirectory: true)
        )
    }

    private func runningBlock() -> WorkBlockCoordinator {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Snorkel"),
            minutes: 50,
            at: now
        )
        return coordinator
    }

    @Test func aReasonOpensTheSiteUntilTheBlockEnds() throws {
        let coordinator = runningBlock()
        let video = try NormalizedHTTPDestination("https://www.youtube.com/watch?v=tool")

        let scope = try #require(coordinator.allowWebsite(
            video,
            reason: "Watching the annotation tool walkthrough",
            at: now.addingTimeInterval(60)
        ))
        let origin = try BrowserDestinationScope.validatedOrigin("https://www.youtube.com")
        #expect(scope == origin)
        let browser = try #require(
            coordinator.browserPolicy(from: nil, at: now.addingTimeInterval(120))
        )
        #expect(browser.allows(video, at: now.addingTimeInterval(120)))

        // The site leaves with the block: the next block starts closed again.
        coordinator.startManualBlock(
            profile: WorkBlockProfile(name: "Snorkel"),
            minutes: 50,
            at: now.addingTimeInterval(60 * 60)
        )
        let next = try #require(
            coordinator.browserPolicy(from: nil, at: now.addingTimeInterval(61 * 60))
        )
        #expect(!next.allows(video, at: now.addingTimeInterval(61 * 60)))
    }

    @Test func aShortReasonOrNoBlockOpensNothing() throws {
        let coordinator = runningBlock()
        let video = try NormalizedHTTPDestination("https://www.youtube.com/watch")
        #expect(coordinator.allowWebsite(video, reason: "need it", at: now) == nil)
        #expect(coordinator.allowWebsite(
            video,
            reason: "Watching the annotation tool walkthrough",
            at: now.addingTimeInterval(51 * 60)
        ) == nil)
    }

    @Test func theBlockedPageKnowsWhenTheBreakIsUsed() throws {
        let coordinator = runningBlock()
        #expect(try #require(coordinator.browserPolicy(from: nil, at: now)).workBlock?
            .canTakeBreak == true)
        #expect(coordinator.requestBreak(at: now))
        let afterBreak = now.addingTimeInterval(WorkBlockCoordinator.breakLength + 1)
        let browser = try #require(coordinator.browserPolicy(from: nil, at: afterBreak))
        #expect(browser.workBlock?.canTakeBreak == false)
        #expect(browser.workBlock?.startedAt == now)
    }

    @Test func onlyTheWorkBlockSessionIsAnsweredHere() throws {
        let coordinator = runningBlock()
        let browser = try #require(coordinator.browserPolicy(from: nil, at: now))
        #expect(coordinator.ownsBrowserSession(browser.sessionID))
        #expect(!coordinator.ownsBrowserSession(UUID()))
        #expect(!coordinator.ownsBrowserSession(nil))
    }

    @Test func blocksSavedBeforeAllowedSitesStillLoad() throws {
        let saved = Data("""
        {"id":"00000000-0000-0000-0000-000000000001","source":"manual","key":"manual-1",
        "title":"Snorkel","start":790000000,"allowList":{"applicationBundleIDs":[],
        "webScopes":[],"chromeProfileIDs":[]},"addedApplicationBundleIDs":[],
        "hasTakenBreak":false,"hasEnded":false}
        """.utf8)
        let block = try JSONDecoder().decode(WorkBlock.self, from: saved)
        #expect(block.title == "Snorkel")
        #expect(block.addedWebScopes.isEmpty)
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
}

@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// What Chrome's blocked page can do during a work block: let one site through
/// for the rest of the block with a reason, and show whether the break is left.
@MainActor
struct WorkBlockWebsiteTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func runningBlock() -> WorkBlockCoordinator {
        let coordinator = WorkBlockCoordinator(store: WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("work-blocks-\(UUID().uuidString)", isDirectory: true)
        ))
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
}

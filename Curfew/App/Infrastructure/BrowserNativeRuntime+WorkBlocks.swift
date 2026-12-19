import CurfewKit
import Foundation

extension BrowserNativeRuntime {
    /// Asks the judge about a site outside the block's list. An allowed site
    /// opens for the rest of the block at the reach the judge chose, so the
    /// next visit needs no new answer. Anything the judge cannot decide stays
    /// closed.
    func judgeForWorkBlock(
        _ request: BrowserNativeRequest,
        at date: Date
    ) async -> BrowserNativeReviewResult {
        guard let destination = request.destination,
              workBlocks.ownsBrowserSession(request.sessionID),
              let policy = workBlocks.currentPolicy(at: date)
        else { return .init(decision: "deny", reason: "This work block has ended.") }
        guard let judgeTab else {
            return .init(decision: "deny", reason: WorkBlockJudge.listOnlyReason)
        }
        let change = EnvironmentChange(
            kind: .tab,
            bundleID: WorkBlockBrowsers.workBrowserBundleID,
            appName: "Google Chrome",
            url: destination.origin + destination.path,
            tabTitle: request.tabTitle,
            profileKey: request.profileKey
        )
        let verdict = await judgeTab(change, policy)
        guard verdict.decision == .allow else {
            return .init(decision: "deny", reason: verdict.reason)
        }
        let scope: BrowserDestinationScope? = verdict.cacheScope == .exact
            ? try? .validatedPathPrefix(origin: destination.origin, path: destination.path)
            : try? .validatedOrigin(destination.origin)
        guard let scope, workBlocks.allowJudgedWebsite(scope, at: Date()) else {
            return .init(decision: "deny", reason: "This work block has ended.")
        }
        return .init(decision: "grant", reason: verdict.reason, scope: scope)
    }

    /// A work block has no reviewer: the blocked page's reason opens the site
    /// for the rest of the block, as a reason opens an app, and the break
    /// button spends the block's one break. The page's Settings link opens
    /// Work blocks settings. `nil` leaves the request to Docket.
    func answerForWorkBlock(
        _ request: BrowserNativeRequest,
        at date: Date
    ) -> BrowserNativeReviewResult? {
        if request.type == .openSettings {
            onOpenSettings?()
            return .init(decision: "grant", reason: "Curfew Settings is open.")
        }
        if request.type == .takeBreak {
            guard workBlocks.ownsBrowserSession(request.sessionID) else {
                return .init(decision: "deny", reason: "This work block has ended.")
            }
            return workBlocks.requestBreak(at: date)
                ? .init(decision: "grant", reason: "Your break has started.")
                : .init(decision: "deny", reason: "This block's break is already used.")
        }
        guard let destination = request.destination,
              workBlocks.ownsBrowserSession(request.sessionID)
        else { return nil }
        guard let scope = workBlocks.allowWebsite(
            destination,
            reason: request.justification ?? "",
            at: date
        ) else {
            return .init(decision: "deny", reason: "This work block has ended.")
        }
        return .init(decision: "grant", reason: "Allowed until this block ends.", scope: scope)
    }
}

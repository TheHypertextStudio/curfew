import CurfewKit
import Foundation

extension BrowserNativeRuntime {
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

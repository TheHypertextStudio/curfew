@testable import Curfew
import Foundation
import Testing

/// The Account panel captures need a synchronized connection; otherwise the
/// panel shows the pending-sync copy instead of the remote-lock readiness.
@MainActor
struct DemoAccountFixtureTests {
    @Test("Helper fixtures reach a synchronized account connection", arguments: [
        DemoReviewState.accountHelperUnavailable, .accountHelperHidden
    ])
    func helperFixturesAreSynchronized(review: DemoReviewState) {
        let model = CurfewAppModel.demoModel()
        model.applyDemoReviewState(review)
        let status = model.accountSyncEngine.syncStatus

        #expect(status == .synchronized(model.currentTime))
        #expect(AccountConnectionPresentation.resolve(
            status, remoteEnforcementReady: false
        ).title == "Remote locks are not ready")
        #expect(AccountConnectionPresentation.resolve(
            status, remoteEnforcementReady: false, remoteEnforcementSupported: false
        ).title == "Remote locks are unavailable")
    }
}

@testable import Curfew
import Testing

/// The setup window reads its first screen as soon as it appears, which is
/// before the demo scenario is applied. The model must be right from the start.
@MainActor
struct SetupReviewDemoTests {
    @Test("A reviewed setup opens on its summary before any scenario is applied")
    func reviewOpensOnSummary() {
        let model = CurfewAppModel.demoModel(review: .setupReview, showsFirstRun: true)
        #expect(model.loadSetupFlow().currentStep == .ready)
    }

    @Test("A reviewed setup without Accessibility opens on the permission screen")
    func deniedReviewOpensOnPermission() {
        let model = CurfewAppModel.demoModel(review: .setupReviewDenied, showsFirstRun: true)
        #expect(!model.isAccessibilityTrusted)
        #expect(model.loadSetupFlow().currentStep == .permissions)
    }

    @Test("A first-run demo still opens on sign-in, where setup starts")
    func firstRunOpensOnSignIn() {
        let model = CurfewAppModel.demoModel(review: .normal, showsFirstRun: true)
        #expect(model.loadSetupFlow().currentStep == .account)
    }
}

@testable import Curfew
import Testing

struct ProtectionPageTests {
    typealias Inputs = ProtectionPage.Inputs

    @Test("Finished setup leaves the list and becomes the verdict's review button")
    func allHealthy() {
        let page = ProtectionPage(Inputs(setupFinished: true, helper: .ready, shortcuts: .active))
        #expect(page.order == [.helper, .shortcuts])
        #expect(page.offersReview)
        #expect(page.verdict.title == "Curfew will hold tonight")
        #expect(page.verdict.isSettled)
        #expect(page.prominent == nil)
    }

    @Test("Unfinished setup comes first and its button is the primary one")
    func unfinishedSetupLeads() {
        let page = ProtectionPage(Inputs(
            setupFinished: false, helper: .attention, shortcuts: .active
        ))
        #expect(page.order == [.setup, .helper, .shortcuts])
        #expect(page.prominent == .setup)
        #expect(!page.offersReview)
        #expect(page.verdict.title == "Curfew isn't keeping your schedule yet")
        #expect(!page.verdict.isSettled)
    }

    @Test("Problems sort ahead of things that work")
    func problemsFirst() {
        let page = ProtectionPage(Inputs(setupFinished: true, helper: .ready, shortcuts: .needsFix))
        #expect(page.order == [.shortcuts, .helper])
        #expect(page.prominent == .shortcuts)
    }

    @Test("The verdict counts what needs the person")
    func verdictCounts() {
        let one = ProtectionPage(Inputs(
            setupFinished: true, helper: .attention, shortcuts: .active
        ))
        #expect(one.verdict.title == "Curfew needs one thing from you")
        let two = ProtectionPage(Inputs(
            setupFinished: true, helper: .attention, shortcuts: .needsFix
        ))
        #expect(two.verdict.title == "Curfew needs two things from you")
        #expect(two.prominent == .helper)
    }

    @Test("A helper problem with no button leaves the next fix prominent")
    func prominentNeedsAnAction() {
        let page = ProtectionPage(Inputs(
            setupFinished: true, helper: .attention, helperHasAction: false, shortcuts: .needsFix
        ))
        #expect(page.prominent == .shortcuts)
    }

    @Test("Shortcut blocking that the helper row explains is not listed twice")
    func hiddenShortcuts() {
        let page = ProtectionPage(Inputs(
            setupFinished: true,
            helper: .attention,
            shortcuts: .hidden
        ))
        #expect(page.order == [.helper])
    }

    @Test("A helper that is still starting is not a problem but is not settled")
    func startingHelper() {
        let page = ProtectionPage(Inputs(setupFinished: true, helper: .working, shortcuts: .active))
        #expect(page.verdict.title == "Curfew will hold tonight")
        #expect(page.verdict.detail == "The Curfew helper is still starting.")
        #expect(page.prominent == nil)
    }

    @Test("Secure Keyboard Entry pausing shortcuts is listed first but has no button")
    func pausedShortcuts() {
        let page = ProtectionPage(Inputs(setupFinished: true, helper: .ready, shortcuts: .paused))
        #expect(page.order == [.shortcuts, .helper])
        #expect(page.verdict.title == "Curfew needs one thing from you")
        #expect(page.prominent == nil)
    }
}

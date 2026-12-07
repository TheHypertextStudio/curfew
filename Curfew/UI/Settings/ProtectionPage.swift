import Foundation

/// What the Protection page lists, in what order, and what it says on top.
/// Problems come first so the page reads as a to-do list when something is
/// wrong and as a reassurance when nothing is.
struct ProtectionPage: Equatable {
    enum Item: Hashable {
        case setup
        case helper
        case shortcuts
    }

    /// Keyboard shortcut blocking as the page shows it. Helper-caused outages
    /// are `hidden` because the helper row already states them. `paused` is
    /// another app's Secure Keyboard Entry: the person must act, but Curfew
    /// has no button that helps.
    enum Shortcuts: Equatable {
        case active
        case needsFix
        case paused
        case hidden
    }

    struct Inputs: Equatable {
        var setupFinished: Bool
        var helper: CurfewHelperStatus.Tone
        var helperHasAction = true
        var shortcuts: Shortcuts
    }

    struct Verdict: Equatable {
        let title: String
        let detail: String
        /// Whether nothing on the page needs the person.
        let isSettled: Bool
    }

    let order: [Item]
    let verdict: Verdict
    /// The one row whose button is the page's primary action, if any.
    let prominent: Item?
    /// Whether the verdict carries the way back into setup. Finished setup
    /// leaves the list, and its button rides at the top of the page, so it
    /// stays in view at the minimum window size.
    let offersReview: Bool

    init(_ inputs: Inputs) {
        let shown: [Item] = (inputs.setupFinished ? [] : [.setup]) + [.helper]
            + (inputs.shortcuts == .hidden ? [] : [.shortcuts])
        let problems = shown.filter { Self.needsPerson($0, inputs) }
        self.order = problems + shown.filter { !problems.contains($0) }
        self.offersReview = inputs.setupFinished
        self.prominent = problems.first { Self.hasAction($0, inputs) }
        self.verdict = Self.verdict(problems: problems, inputs: inputs)
    }

    private static func needsPerson(_ item: Item, _ inputs: Inputs) -> Bool {
        switch item {
        case .setup: !inputs.setupFinished
        case .helper: inputs.helper == .attention
        case .shortcuts: inputs.shortcuts == .needsFix || inputs.shortcuts == .paused
        }
    }

    private static func hasAction(_ item: Item, _ inputs: Inputs) -> Bool {
        switch item {
        case .setup: true
        case .helper: inputs.helperHasAction
        case .shortcuts: inputs.shortcuts == .needsFix
        }
    }

    private static func verdict(problems: [Item], inputs: Inputs) -> Verdict {
        if problems.contains(.setup) {
            return Verdict(
                title: "Curfew isn't keeping your schedule yet",
                detail: "Finish setup and it starts tonight.",
                isSettled: false
            )
        }
        switch problems.count {
        case 0:
            return Verdict(
                title: "Curfew will hold tonight",
                detail: inputs.helper == .working
                    ? "The Curfew helper is still starting."
                    : "Nothing here needs you. Enjoy your evening.",
                isSettled: true
            )
        case 1:
            return Verdict(
                title: "Curfew needs one thing from you",
                detail: "Fix it below so curfew holds tonight.",
                isSettled: false
            )
        default:
            return Verdict(
                title: "Curfew needs two things from you",
                detail: "Fix them below so curfew holds tonight.",
                isSettled: false
            )
        }
    }
}

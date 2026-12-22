import AppKit

extension CurfewLaunchBehavior {
    /// How the process shows itself on this Mac.
    struct Presentation: Equatable {
        var activationPolicy: NSApplication.ActivationPolicy
        var showsMenuBarItem: Bool
        var opensWindowsOnLaunch: Bool
    }

    /// A unit-test host is not an app anyone launched: it stays out of the
    /// Dock and the menu bar and opens no windows, so several test runs do
    /// not look like several copies of Curfew. Tests still create the
    /// windows they render.
    ///
    /// A demo that stays behind for a capture shows its windows but can never
    /// become the active app: SwiftUI activates an app that opens a window,
    /// so leaving out Curfew's own activation is not enough.
    static func presentation(
        hostsUnitTests: Bool, staysBehind: Bool = false
    ) -> Presentation {
        if hostsUnitTests {
            Presentation(
                activationPolicy: .accessory, showsMenuBarItem: false, opensWindowsOnLaunch: false
            )
        } else if staysBehind {
            Presentation(
                activationPolicy: .prohibited, showsMenuBarItem: false, opensWindowsOnLaunch: true
            )
        } else {
            Presentation(
                activationPolicy: .regular, showsMenuBarItem: true, opensWindowsOnLaunch: true
            )
        }
    }
}

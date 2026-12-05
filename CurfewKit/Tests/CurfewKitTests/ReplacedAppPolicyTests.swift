@testable import CurfewKit
import Foundation
import Testing

struct ReplacedAppPolicyTests {
    private let start = Date(timeIntervalSince1970: 10000)

    /// Observes every second, as the app's tick does, and returns the first
    /// second at which the app would quit.
    private func quits(
        installed: String? = "0.0.24", supervisor: String? = "0.0.24",
        failure: String? = nil, checksIn: Bool = true, mayQuitFrom: Int = 0
    ) -> Int? {
        var policy = ReplacedAppPolicy()
        return (0 ... 180).first { second in
            let now = start.addingTimeInterval(Double(second))
            return policy.shouldQuit(
                runningVersion: "0.0.23", installedVersion: installed,
                supervisor: SupervisorHealthRecord(
                    lastCheckedAt: checksIn ? now : start.addingTimeInterval(-600),
                    launchFailure: failure, bundleVersion: supervisor
                ),
                mayQuit: second >= mayQuitFrom, now: now
            )
        }
    }

    @Test("A replaced app quits once the supervisor runs from the new version")
    func quitsAfterGrace() {
        #expect(quits() == 60)
    }

    @Test("It waits for a lockout, warning or open window to end")
    func waitsUntilItMayQuit() {
        #expect(quits(mayQuitFrom: 120) == 120)
    }

    @Test("It never quits without a supervisor that will open the new version")
    func needsSupervisor() {
        #expect(quits(supervisor: "0.0.23") == nil)
        #expect(quits(supervisor: nil) == nil)
        #expect(quits(checksIn: false) == nil)
        #expect(quits(failure: "The application could not be opened.") == nil)
    }

    @Test("An unchanged, missing or half-copied bundle changes nothing")
    func needsReplacement() {
        #expect(quits(installed: "0.0.23", supervisor: "0.0.23") == nil)
        #expect(quits(installed: nil) == nil)
    }

    @Test("Time asleep does not count as having watched the new version")
    func sleepRestartsTheGrace() {
        var policy = ReplacedAppPolicy()
        func observe(_ second: Double) -> Bool {
            let now = start.addingTimeInterval(second)
            return policy.shouldQuit(
                runningVersion: "0.0.23", installedVersion: "0.0.24",
                supervisor: SupervisorHealthRecord(lastCheckedAt: now, bundleVersion: "0.0.24"),
                mayQuit: true, now: now
            )
        }
        #expect(!observe(0))
        #expect(!observe(3600))
        #expect(!observe(3610))
    }
}

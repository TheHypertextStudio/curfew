import CurfewKit
import Foundation
import OSLog

@MainActor
extension CurfewAppModel {
    /// Moves waiting schedule and limit changes by however far the system
    /// clock was moved, so setting the clock ahead cannot end a wait early.
    /// Runs every tick before waiting changes are applied.
    func compensateForMovedWallClock() {
        guard let offset = wallClockWatch?.offset(at: currentTime) else { return }
        let next = settings.shiftingPendingChanges(by: offset)
        guard next != settings, commitScheduleSettings(next) else { return }
        Logger(subsystem: "studio.hypertext.curfew", category: "schedule").notice(
            "Moved waiting changes by \(Int(offset), privacy: .public)s after a clock change"
        )
    }

    static func makeWallClockWatch(
        _ source: WallClockSource?, isDemo: Bool, defaults: UserDefaults
    ) -> WallClockWatch? {
        if let source {
            return WallClockWatch(source: source, defaults: defaults)
        }
        // Demo sessions and tests drive the wall clock by hand.
        guard !isDemo, !RuntimeEnvironment.isUnitTestHost else { return nil }
        return WallClockWatch(source: .system, defaults: defaults)
    }
}

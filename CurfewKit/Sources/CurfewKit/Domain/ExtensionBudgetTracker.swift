import Foundation

/// Tracks how many extension (or override) uses remain in the current weekly
/// budget and resets the count when the configured reset weekday rolls over.
///
/// `CurfewAppModel` holds two instances: one for extension requests and one
/// for override requests. Both are configured from ``CurfewSettings`` and are
/// replaced (with in-use count preserved) when the user changes the weekly
/// limit in Settings.
///
/// The class is `@unchecked Sendable` because `remaining` is mutated only on
/// the `@MainActor` model; the concurrency invariant is enforced at the call
/// site.
public final class ExtensionBudgetTracker: @unchecked Sendable {
    /// Maximum uses allowed per week. Clamped to ≥ 0 on init.
    public let weeklyLimit: Int

    /// Minutes added to the lock time per use. Clamped to ≥ 1 on init.
    public let extensionMinutes: Int

    /// The weekday on which the budget resets to `weeklyLimit`. Shared with
    /// the override tracker so both budgets reset on the same day.
    public let resetWeekday: Weekday

    private let calendar: Calendar
    /// Uses remaining this week. Decrements on ``requestExtension(at:)`` and
    /// resets to ``weeklyLimit`` when the reset boundary passes.
    public var remaining: Int {
        max(0, weeklyLimit - usedCount)
    }

    /// Consumption remains exact even when the configured limit falls below prior usage.
    public private(set) var usedCount: Int
    /// Most recent reset boundary the tracker has observed. Exposed so the
    /// app model can seed a fresh tracker with the previous one's boundary
    /// when settings change mid-week, preventing a surprise reset on the
    /// next tick.
    public private(set) var lastResetBoundary: Date?

    /// Creates a tracker. Pass `calendar` to pin time-zone and DST
    /// behaviour; production uses the current calendar, tests pin UTC.
    /// `seedLastResetBoundary` is the previous tracker's boundary when the
    /// caller is reconstructing one (e.g. limit changed). Defaults to nil
    /// so first-launch construction starts fresh.
    public init(
        weeklyLimit: Int,
        extensionMinutes: Int,
        resetWeekday: Weekday,
        calendar: Calendar = .current,
        seedLastResetBoundary: Date? = nil,
        seedUsedCount: Int = 0
    ) {
        self.weeklyLimit = max(0, weeklyLimit)
        self.extensionMinutes = max(1, extensionMinutes)
        self.resetWeekday = resetWeekday
        self.calendar = calendar
        self.usedCount = max(0, seedUsedCount)
        self.lastResetBoundary = seedLastResetBoundary
    }

    /// Attempts to consume one use from the budget. Calls ``resetIfNeeded(at:)``
    /// first so a weekly rollover is never missed. Returns `true` and
    /// decrements `remaining` when budget is available; returns `false` when
    /// already exhausted.
    @discardableResult
    public func requestExtension(at date: Date) -> Bool {
        resetIfNeeded(at: date)

        guard remaining > 0 else {
            return false
        }

        usedCount += 1
        return true
    }

    /// Resets `remaining` to `weeklyLimit` when a new reset boundary has
    /// passed since the last recorded boundary. Called once per tick so the
    /// budget always resets at the start of the configured weekday even if no
    /// requests are made. A nil boundary is a
    /// no-op so pathological calendar arithmetic can't surprise-reset the
    /// budget mid-week.
    public func resetIfNeeded(at date: Date) {
        guard let currentBoundary = calendar.startOfMostRecent(resetWeekday, onOrBefore: date)
        else {
            return
        }
        if let lastResetBoundary {
            if currentBoundary > lastResetBoundary {
                usedCount = 0
                self.lastResetBoundary = currentBoundary
            }
        } else {
            lastResetBoundary = currentBoundary
        }
    }
}

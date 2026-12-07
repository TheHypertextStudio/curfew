import AppKit
import CurfewKit
import Foundation
import UserNotifications

/// Distinct audible cues emitted as a fallback when macOS notification banners
/// are denied or disabled.
enum WarningSoundCue: Hashable, Equatable {
    /// Fired once when entering the T-5 warning stage.
    case fiveMinutes

    /// Fired once when entering the T-1 warning stage (with >10 s remaining).
    case oneMinute

    /// Fired once when entering the final 10 seconds before lockout.
    case finalTenSeconds
}

/// Pure, per-day deduplicating state machine deciding whether an audible
/// fallback warning cue should play on the current evaluation tick.
struct WarningSoundPolicy {
    private var playedCues: Set<WarningSoundCue> = []
    private var currentDayToken = ""

    /// Creates a policy with no recorded cues for the current day.
    init() {}

    /// Returns the cue that should sound for `stage` and `secondsRemaining`, or
    /// `nil` if the chime is disabled, notifications are authorized, the stage
    /// does not chime, or the cue already played on `dayToken`.
    mutating func cue(
        for stage: WarningStage,
        secondsRemaining: Int,
        enabled: Bool,
        notificationsAuthorized: Bool,
        dayToken: String
    ) -> WarningSoundCue? {
        if dayToken != currentDayToken {
            currentDayToken = dayToken
            playedCues.removeAll()
        }

        guard enabled, !notificationsAuthorized,
              let candidate = candidateCue(for: stage, secondsRemaining: secondsRemaining),
              !playedCues.contains(candidate) else {
            return nil
        }
        playedCues.insert(candidate)
        return candidate
    }

    private func candidateCue(
        for stage: WarningStage,
        secondsRemaining: Int
    ) -> WarningSoundCue? {
        switch stage {
        case .fiveMinutes:
            .fiveMinutes
        case .oneMinute:
            if (1 ... 10).contains(secondsRemaining) {
                .finalTenSeconds
            } else if secondsRemaining > 10 {
                .oneMinute
            } else {
                nil
            }
        case .none, .thirtyMinutes, .fifteenMinutes, .twoMinutes, .lockout:
            nil
        }
    }
}

/// Plays subtle fallback chimes during late warning stages when the user has
/// disabled macOS notifications for Curfew.
@MainActor
protocol WarningSoundPlaying: AnyObject {
    /// Evaluates the current warning state and plays a cue if permitted.
    func update(
        enabled: Bool,
        stage: WarningStage,
        secondsRemaining: Int,
        now: Date
    )
}

/// No-op implementation used by previews, CLI-driven test harnesses, and
/// non-interactive hosts.
@MainActor
final class NoOpWarningSoundPlayer: WarningSoundPlaying {
    /// Creates a silent warning sound player.
    init() {}

    /// Ignores all warning ticks without playing audio.
    func update(
        enabled _: Bool,
        stage _: WarningStage,
        secondsRemaining _: Int,
        now _: Date
    ) {}
}

/// Production fallback chime player backed by `UNUserNotificationCenter`
/// authorization checks and `NSSound`.
@MainActor
final class SystemWarningSoundPlayer: WarningSoundPlaying {
    private struct Observation {
        let enabled: Bool
        let stage: WarningStage
        let secondsRemaining: Int
        let now: Date
    }

    private static let authorizationRefreshInterval: Duration = .seconds(30)
    private static let fallbackSoundName = NSSound.Name("Tink")
    private static let fallbackSoundVolume: Float = 0.35

    private let authorizationProvider: @Sendable () async -> Bool
    private let playSound: (WarningSoundCue) -> Void
    private let calendar: Calendar

    private var policy = WarningSoundPolicy()
    private var notificationsAuthorized = true
    private var lastAuthorizationCheck: ContinuousClock.Instant?
    private var authorizationTask: Task<Void, Never>?
    private var latestObservation: Observation?

    /// Creates a fallback sound player. Pass injected closures in tests to
    /// observe sound triggers without touching `UNUserNotificationCenter` or
    /// playing audio on the host.
    init(
        authorizationProvider: (@Sendable () async -> Bool)? = nil,
        playSound: ((WarningSoundCue) -> Void)? = nil,
        calendar: Calendar = .current
    ) {
        self.authorizationProvider = authorizationProvider ?? Self.defaultAuthorizationProvider
        self.playSound = playSound ?? Self.defaultPlaySound
        self.calendar = calendar
    }

    /// Evaluates `stage` and `secondsRemaining` at `now`, triggering an
    /// asynchronous notification-authorization refresh when stale.
    func update(
        enabled: Bool,
        stage: WarningStage,
        secondsRemaining: Int,
        now: Date
    ) {
        latestObservation = Observation(
            enabled: enabled,
            stage: stage,
            secondsRemaining: secondsRemaining,
            now: now
        )
        if enabled {
            triggerAuthorizationRefreshIfNeeded()
        }
        evaluate(
            enabled: enabled,
            stage: stage,
            secondsRemaining: secondsRemaining,
            now: now
        )
    }

    /// Forces an immediate asynchronous authorization refresh and re-evaluates
    /// the most recent tick observation once known.
    func refreshAuthorization() async {
        authorizationTask?.cancel()
        authorizationTask = nil
        notificationsAuthorized = await authorizationProvider()
        lastAuthorizationCheck = ContinuousClock.now
        evaluatePendingObservation()
    }

    private func triggerAuthorizationRefreshIfNeeded() {
        guard authorizationTask == nil else { return }
        let clockNow = ContinuousClock.now
        if let lastAuthorizationCheck,
           lastAuthorizationCheck.duration(to: clockNow) < Self.authorizationRefreshInterval {
            return
        }
        authorizationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let authorized = await authorizationProvider()
            guard !Task.isCancelled else { return }
            notificationsAuthorized = authorized
            lastAuthorizationCheck = ContinuousClock.now
            authorizationTask = nil
            evaluatePendingObservation()
        }
    }

    private func evaluatePendingObservation() {
        guard let latestObservation else { return }
        evaluate(
            enabled: latestObservation.enabled,
            stage: latestObservation.stage,
            secondsRemaining: latestObservation.secondsRemaining,
            now: latestObservation.now
        )
    }

    private func evaluate(
        enabled: Bool,
        stage: WarningStage,
        secondsRemaining: Int,
        now: Date
    ) {
        let dayToken = Self.dayToken(for: now, calendar: calendar)
        guard let cue = policy.cue(
            for: stage,
            secondsRemaining: secondsRemaining,
            enabled: enabled,
            notificationsAuthorized: notificationsAuthorized,
            dayToken: dayToken
        ) else {
            return
        }
        playSound(cue)
    }

    private static func dayToken(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }

    private static func defaultAuthorizationProvider() async -> Bool {
        guard !RuntimeEnvironment.isUnitTestHost else { return true }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus != .denied
    }

    private static func defaultPlaySound(_: WarningSoundCue) {
        guard !RuntimeEnvironment.isUnitTestHost,
              let sound = NSSound(named: fallbackSoundName) else { return }
        sound.volume = fallbackSoundVolume
        sound.play()
    }
}

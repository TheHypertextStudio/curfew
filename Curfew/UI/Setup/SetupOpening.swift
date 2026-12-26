import CurfewAtmosphere
import Foundation

/// Where setup's opening is: the room at the end of a work day, playing, still
/// moving behind the choices, at rest, being left through the Mac's screen, or
/// gone.
///
/// The times inside the room are pure functions of the seconds since it
/// started, so the scene is drawn and tested from one number.
enum SetupOpening: Equatable {
    case playing(since: Date)
    case settling(since: Date)
    case resting
    case leaving
    case gone

    /// Seconds the light in the room moves for.
    static let duration = 10.0
    /// The Mac's screen starts to lock.
    static let locks = 5.95
    /// The time appears on the locked screen.
    static let timeArrives = 6.15
    /// The heading and the buttons arrive.
    static let choicesArrive = 7.3
    /// Seconds the camera takes to go through the Mac's screen.
    static let leaveDuration = 1.55
    /// How long into that the next screen arrives.
    static let nextScreenArrives = 1.15

    var showsChoices: Bool {
        switch self {
        case .settling, .resting: true
        case .playing, .leaving, .gone: false
        }
    }

    var isPlaying: Bool {
        if case .playing = self { true } else { false }
    }

    /// Whether the light in the room is still changing.
    var isMoving: Bool {
        startedAt != nil
    }

    private var startedAt: Date? {
        switch self {
        case .playing(let start), .settling(let start): start
        case .resting, .leaving, .gone: nil
        }
    }

    func elapsed(at date: Date) -> Double {
        guard let startedAt else { return Self.duration }
        return min(max(date.timeIntervalSince(startedAt), 0), Self.duration)
    }

    /// The hour on the Mac's wallpaper: an afternoon's work up to curfew, then
    /// straight to night as it locks.
    static func skyMinute(at time: Double) -> Double {
        let work = SetupSky.dayLength - 5
        return 420 + (work - 420) * smoothstep(0, 5, time)
            + (SetupSky.dayLength + 90 - work) * smoothstep(locks, locks + 0.4, time)
    }

    /// How far the time on the locked screen has faded in.
    static func lockOpacity(at time: Double) -> Double {
        smoothstep(0, 1, (time - timeArrives) / 0.5)
    }

    /// Hermite easing between two edges, as the sky's own shader does it.
    static func smoothstep(_ start: Double, _ end: Double, _ value: Double) -> Double {
        let unit = min(max((value - start) / (end - start), 0), 1)
        return unit * unit * (3 - 2 * unit)
    }
}

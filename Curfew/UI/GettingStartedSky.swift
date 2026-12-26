import CoreGraphics
import CurfewAtmosphere
import Foundation

/// Setup's sky. It is a story, not the time outside: a fixed day from 7:00 to
/// 18:00 that runs forward from screen to screen. The sky meets flat ground at
/// ``horizon``; setup's words and controls stand on that ground, where warm
/// white reads at every hour.
enum SetupSky {
    /// The story day's length in minutes, from unlock to curfew.
    static let dayLength = 660.0
    /// Minutes from one unlock to the next.
    static let day = 1440.0

    /// The line where the sky meets the ground, as a share of the window's
    /// height from its top.
    static let horizon = 370.0 / 660.0

    /// The height the sky is drawn at, against the window's, so that its own
    /// horizon falls on that line. The ground covers the rest.
    static let heightScale = horizon / (1 - HorizonGeometry.horizon)

    /// Where the sky meets the ground on the small Mac's screen while it shows
    /// the lock: at the bottom edge, because the real lock is all sky.
    static let lockedHorizon = 1.0

    /// The sun and moon peak here instead of 0.93 so they clear the title bar.
    private static let celestialPeak = 0.816
    private static let rawArcPeak = 0.93

    /// The part of the window the week covers, from its top left corner.
    static let weekBand = CGRect(x: 0.05, y: 0.08, width: 0.90, height: 0.46)

    /// Warm white, the ink over the sky and the ground.
    static let ink = HorizonRGB(0.99, 0.97, 0.94)
    /// The strength of the quietest text on the ground.
    static let quietOpacity = 0.74
    /// The primary button's fill: ember, dark enough for its own label.
    static let primaryFill = HorizonRGB(0.749, 0.294, 0.110)

    /// The height to draw the sky at so that its horizon falls at `line`, a
    /// share of `height` from the top. At 1 the sky fills all of it.
    static func skyHeight(_ height: CGFloat, horizonAt line: Double) -> CGFloat {
        height * line / (1 - HorizonGeometry.horizon)
    }

    /// The hour a screen rests on, in minutes since the story day's unlock.
    static func restingMinute(for step: FirstRunStep) -> Double {
        switch step {
        case .account: dayLength + 220
        case .permissions: dayLength + 640
        case .schedule, .reflection: dayLength + 679
        case .integrations: 140
        case .background: dayLength - 130
        case .warnings, .ready: dayLength - 38
        }
    }

    /// The moon would sit behind the week's bars, so that screen has none.
    static func moon(for step: FirstRunStep) -> Double {
        step == .schedule ? 0 : 1
    }

    /// A story minute as a time of day, from 0 up to one day.
    static func wrapped(_ minute: Double) -> Double {
        let remainder = minute.truncatingRemainder(dividingBy: day)
        return remainder < 0 ? remainder + day : remainder
    }

    /// The next time the sky reaches `resting` from `current`: later the same
    /// day, or the next day. A step back of less than four hours goes back
    /// instead of round the whole day.
    static func next(after current: Double, toward resting: Double) -> Double {
        var delta = wrapped(resting - current)
        if delta > day - 240 {
            delta -= day
        }
        return current + delta
    }

    /// How long the sky takes to travel `distance` minutes, in seconds.
    static func sweepDuration(distance: Double) -> Double {
        min(2.2, max(0.9, 0.9 + abs(distance) / day * 2))
    }

    /// The sky at a story minute, with the moon in `moonDate`'s real phase and
    /// `moon` of its strength.
    static func frame(at storyMinute: Double, moon: Double = 1, moonDate: Date) -> HorizonFrame {
        let unlock = Date(timeIntervalSinceReferenceDate: 0)
        var frame = HorizonMoment(
            now: unlock.addingTimeInterval(wrapped(storyMinute) * 60),
            dayStart: unlock,
            curfew: unlock.addingTimeInterval(dayLength * 60),
            nextUnlock: unlock.addingTimeInterval(day * 60)
        ).frame
        frame.sun = lowered(frame.sun)
        frame.moon = lowered(frame.moon)
        frame.moonWeight *= moon
        frame.moonPhase = HorizonMoment.moonPhaseAngle(at: moonDate)
        return frame
    }

    /// Lowers the sun and moon arc relative to the horizon so both clear the
    /// window's title bar while sunrise and sunset stay on the line.
    private static func lowered(_ point: HorizonPoint) -> HorizonPoint {
        let horizon = HorizonGeometry.horizon
        guard point.y > horizon else { return point }
        let ratio = (celestialPeak - horizon) / (rawArcPeak - horizon)
        return HorizonPoint(x: point.x, y: horizon + (point.y - horizon) * ratio)
    }

    /// Dims the stars behind the week so its words read. `strength` runs from
    /// 0, a full sky, to 1, when the quiet part covers ``weekBand``. The sky's
    /// own steps of light stay as they are.
    static func weekHush(strength: Double, aspect: Double) -> HorizonHush {
        guard strength > 0 else { return .none }
        let reach = HorizonLegibility.reach
        return HorizonHush(
            centre: HorizonPoint(x: weekBand.midX, y: 1 - weekBand.midY / heightScale),
            radiusX: weekBand.width / 2 * aspect * reach.across * strength,
            radiusY: weekBand.height / 2 / heightScale * reach.above * strength,
            // Stars only dim where the tone changes. This is too little to see.
            glow: 0, scale: 0.999, knee: 1
        )
    }

    /// WCAG contrast ratio between two sRGB colours.
    static func contrast(_ first: HorizonRGB, _ second: HorizonRGB) -> Double {
        TodaySkyLegibility.contrast(first, second)
    }

    /// The lowest contrast warm white text has anywhere in ``weekBand`` on
    /// `frame`, with the stars there dimmed, across the drifting bands. Setup
    /// scales with its window, so one window stands for all of them.
    static func lowestSkyContrast(frame: HorizonFrame) -> Double {
        let window = GettingStartedLayout.windowSize
        let skyHeight = Double(window.height) * heightScale
        let canvas = HorizonField.Canvas(
            aspect: Double(window.width) / skyHeight, pixelHeight: skyHeight
        )
        let hush = weekHush(strength: 1, aspect: canvas.aspect)
        var lowest = Double.greatestFiniteMagnitude
        for phase in [0.0, 0.25, 0.5, 0.75] {
            let bands = HorizonField.Bands(phase: phase, edgeWidth: 0)
            for column in 0 ..< 48 {
                for row in 0 ..< 32 {
                    let across = weekBand.minX + weekBand.width * Double(column) / 47
                    let down = weekBand.minY + weekBand.height * Double(row) / 31
                    let sky = HorizonField.color(
                        at: HorizonPoint(x: across, y: 1 - down / heightScale),
                        canvas: canvas, frame: frame, bands: bands, hush: hush
                    )
                    lowest = min(lowest, contrast(ink, sky))
                }
            }
        }
        return lowest
    }
}

/// Where setup's sky is, and where it is going.
///
/// A plain value: `minute(at:)` is a pure function of the date, so the sky is
/// drawn straight from it and the sweeps are unit tested without a run loop.
struct SetupSkyStory: Equatable {
    private var origin: Double
    private var target: Double
    private var moonOrigin: Double
    private var moonTarget: Double
    private var start: Date
    /// Seconds the current sweep takes; zero when the sky is at rest.
    private(set) var duration: TimeInterval

    init(restingOn step: FirstRunStep) {
        self.init(at: SetupSky.restingMinute(for: step), moon: SetupSky.moon(for: step))
    }

    /// A sky at rest at `minute`.
    init(at minute: Double, moon: Double = 1) {
        self.origin = minute
        self.target = minute
        self.moonOrigin = moon
        self.moonTarget = moon
        self.start = .distantPast
        self.duration = 0
    }

    /// When the current sweep ends.
    var settlesAt: Date {
        start.addingTimeInterval(duration)
    }

    func minute(at date: Date) -> Double {
        origin + (target - origin) * progress(at: date)
    }

    /// How strongly the moon shows, from 0 to 1.
    func moon(at date: Date) -> Double {
        moonOrigin + (moonTarget - moonOrigin) * progress(at: date)
    }

    private func progress(at date: Date) -> Double {
        guard duration > 0, date < settlesAt else { return 1 }
        let unit = max(date.timeIntervalSince(start) / duration, 0)
        return unit < 0.5 ? 4 * unit * unit * unit : 1 - pow(-2 * unit + 2, 3) / 2
    }

    /// Sends the sky on to `step`'s hour from wherever it is now. Returns the
    /// distance in story minutes; without motion the sky is simply there.
    @discardableResult
    mutating func move(to step: FirstRunStep, at date: Date, animated: Bool) -> Double {
        move(
            toMinute: SetupSky.restingMinute(for: step), moon: SetupSky.moon(for: step),
            at: date, animated: animated
        )
    }

    @discardableResult
    mutating func move(
        toMinute minute: Double, moon: Double = 1, at date: Date, animated: Bool
    ) -> Double {
        let current = self.minute(at: date)
        let currentMoon = self.moon(at: date)
        let next = SetupSky.next(after: current, toward: minute)
        let distance = next - current
        let sweeps = animated && (abs(distance) > 0.5 || currentMoon != moon)
        origin = sweeps ? current : next
        moonOrigin = sweeps ? currentMoon : moon
        target = next
        moonTarget = moon
        start = date
        duration = sweeps ? SetupSky.sweepDuration(distance: distance) : 0
        return distance
    }
}

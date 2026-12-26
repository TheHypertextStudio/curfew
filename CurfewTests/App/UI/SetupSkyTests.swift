import CoreGraphics
@testable import Curfew
import CurfewAtmosphere
import Foundation
import Testing

/// Setup's sky is a story that runs forward: each screen rests on its own
/// hour, and moving on is later the same day or the next one.
struct SetupSkyStoryTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("The questions rest at night, and what comes after the permission rests by day")
    func restingHours() {
        for step in [FirstRunStep.account, .schedule, .reflection, .permissions] {
            #expect(SetupSky.restingMinute(for: step) > SetupSky.dayLength + 70, "\(step)")
        }
        for step in [FirstRunStep.warnings, .background, .integrations, .ready] {
            #expect(SetupSky.restingMinute(for: step) < SetupSky.dayLength, "\(step)")
        }
    }

    @Test("Moving on is later the same day, or the next day")
    func forwardOnly() {
        let dawn = SetupSky.day - 9
        let dusk = SetupSky.dayLength
        let toDusk = SetupSky.next(after: dawn, toward: dusk)
        #expect(toDusk > dawn)
        #expect(toDusk - dawn < SetupSky.day)
        let toDawn = SetupSky.next(after: toDusk, toward: dawn)
        #expect(toDawn > toDusk)
        #expect(toDawn - toDusk < SetupSky.day)
    }

    @Test("A step back of a few minutes goes back, not round the whole day")
    func smallStepsBack() {
        let permissions = SetupSky.restingMinute(for: .permissions)
        let schedule = SetupSky.restingMinute(for: .schedule)
        #expect(SetupSky.next(after: schedule, toward: permissions) == permissions)
    }

    @Test("A sweep starts where the sky is and ends on the screen's hour")
    func sweep() {
        var story = SetupSkyStory(restingOn: .permissions)
        let night = story.minute(at: start)
        #expect(night == SetupSky.restingMinute(for: .permissions))

        let distance = story.move(to: .warnings, at: start, animated: true)

        #expect(distance > 0)
        #expect(story.minute(at: start) == night)
        let halfway = story.minute(at: start.addingTimeInterval(story.duration / 2))
        #expect(halfway > night)
        #expect(halfway < night + distance)
        #expect(story.minute(at: story.settlesAt) == night + distance)
        #expect(story.duration >= 0.9)
        #expect(story.duration <= 2.2)
    }

    @Test("Without motion the sky is already there")
    func still() {
        var story = SetupSkyStory(restingOn: .account)
        story.move(to: .ready, at: start, animated: false)
        #expect(story.duration == 0)
        #expect(SetupSky.wrapped(story.minute(at: start)) == SetupSky.restingMinute(for: .ready))
    }

    @Test("The moon fades out behind the week and comes back after it")
    func moonLeavesTheWeek() {
        var story = SetupSkyStory(restingOn: .account)
        #expect(story.moon(at: start) == 1)
        story.move(to: .schedule, at: start, animated: true)
        #expect(story.moon(at: start) == 1)
        #expect(story.moon(at: story.settlesAt) == 0)
        #expect(SetupSky.frame(at: 900, moon: 0, moonDate: start).moonWeight == 0)
        let later = story.settlesAt
        story.move(to: .reflection, at: later, animated: true)
        #expect(story.moon(at: story.settlesAt) == 1)
    }
}

/// Warm white text reads on the ground and behind the week on every screen.
struct SetupSkyContrastTests {
    private let moonDate = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("The ground gives small text 4.5 to 1 at every hour of the story")
    func groundIsReadable() {
        for minute in stride(from: 0.0, to: SetupSky.day, by: 5) {
            let frame = SetupSky.frame(at: minute, moonDate: moonDate)
            let ground = HorizonPalette.standard.ground(elevation: frame.elevation)
            // The quietest text on it is warm white at 74 percent.
            let quiet = ground.mixed(with: SetupSky.ink, SetupSky.quietOpacity)
            #expect(SetupSky.contrast(SetupSky.ink, ground) >= 7, "\(minute)")
            #expect(SetupSky.contrast(quiet, ground) >= 4.5, "\(minute)")
        }
    }

    @Test("The names of the nights read on the sky behind the week")
    func weekIsReadable() {
        let frame = SetupSky.frame(
            at: SetupSky.restingMinute(for: .schedule), moon: 0, moonDate: moonDate
        )
        #expect(SetupSky.lowestSkyContrast(frame: frame) >= 7)
        let noon = SetupSky.frame(at: SetupSky.dayLength / 2, moonDate: moonDate)
        #expect(SetupSky.lowestSkyContrast(frame: noon) < 4.5, "the check can fail")
    }

    @Test("The primary button's own fill carries its label")
    func primaryButton() {
        #expect(SetupSky.contrast(SetupSky.ink, SetupSky.primaryFill) >= 4.5)
    }

    @Test("The sun and moon clear the title bar at the top of their arc")
    func arcClearsTheTitleBar() {
        for minute in stride(from: 0.0, to: SetupSky.day, by: 10) {
            let frame = SetupSky.frame(at: minute, moonDate: moonDate)
            let height = GettingStartedLayout.windowSize.height * SetupSky.heightScale
            #expect((1 - frame.sun.y - HorizonGeometry.sunRadius) * height >= 40)
            #expect((1 - frame.moon.y - HorizonGeometry.moonRadius) * height >= 40)
        }
    }

    @Test("The sky's own horizon falls on the line setup's screens stand on")
    func horizonMeetsTheGround() {
        let line = (1 - HorizonGeometry.horizon) * SetupSky.heightScale
        #expect(abs(line - SetupSky.horizon) < 0.0001)
    }
}

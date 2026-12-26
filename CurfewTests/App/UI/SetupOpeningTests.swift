import CoreGraphics
@testable import Curfew
import CurfewAtmosphere
import Foundation
import Testing

struct SetupOpeningTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("The room plays for ten seconds, and the choices arrive after the Mac has locked")
    func plays() {
        let opening = SetupOpening.playing(since: start)
        #expect(opening.elapsed(at: start) == 0)
        #expect(opening.elapsed(at: start.addingTimeInterval(4)) == 4)
        #expect(opening.elapsed(at: start.addingTimeInterval(60)) == SetupOpening.duration)
        #expect(SetupOpening.locks < SetupOpening.timeArrives)
        #expect(SetupOpening.timeArrives < SetupOpening.choicesArrive)
        #expect(SetupOpening.choicesArrive < SetupOpening.duration)
    }

    @Test("Skipped, still or left, the room shows its last moment")
    func rests() {
        #expect(SetupOpening.resting.elapsed(at: start) == SetupOpening.duration)
        #expect(SetupOpening.leaving.elapsed(at: start) == SetupOpening.duration)
    }

    @Test("The choices show once they arrive and are gone when the room is left")
    func choices() {
        let settling = SetupOpening.settling(since: start)
        #expect(settling.showsChoices)
        #expect(settling.isMoving)
        #expect(settling.elapsed(at: start.addingTimeInterval(8)) == 8)
        #expect(!SetupOpening.resting.isMoving)
        #expect(!SetupOpening.playing(since: start).showsChoices)
        #expect(SetupOpening.resting.showsChoices)
        #expect(!SetupOpening.leaving.showsChoices)
        #expect(!SetupOpening.gone.showsChoices)
    }

    @Test("The Mac works through the day, then its screen goes to night when it locks")
    func screenLocks() {
        #expect(SetupOpening.skyMinute(at: 0) < SetupSky.dayLength)
        #expect(SetupOpening.skyMinute(at: SetupOpening.locks) < SetupSky.dayLength)
        #expect(SetupOpening.skyMinute(at: SetupOpening.timeArrives + 0.5)
            > SetupSky.dayLength + 70)
        var last = 0.0
        for tick in 0 ... 100 {
            let minute = SetupOpening.skyMinute(at: Double(tick) / 10)
            #expect(minute >= last)
            last = minute
        }
        #expect(SetupOpening.lockOpacity(at: SetupOpening.locks) == 0)
        #expect(SetupOpening.lockOpacity(at: SetupOpening.duration) == 1)
    }
}

struct SetupRoomSceneTests {
    @Test("Every shape is finite, and every colour is a colour")
    func shapesAreFinite() {
        for tick in 0 ... 50 {
            let time = Double(tick) / 5
            for layer in SetupRoomScene.room(at: time) + SetupRoomScene.document(at: time) {
                #expect((0 ... 1).contains(layer.opacity))
                for value in [layer.color.red, layer.color.green, layer.color.blue] {
                    #expect((-0.001 ... 1.001).contains(value))
                }
                for point in layer.outlines.joined() {
                    #expect(point.x.isFinite && point.y.isFinite)
                }
            }
        }
    }

    @Test("The room gets darker from day to the moment the Mac locks")
    func roomGetsDark() throws {
        let wall = { (time: Double) in
            try #require(SetupRoomScene.room(at: time).first?.color)
        }
        let white = HorizonRGB(1, 1, 1)
        let day = try SetupSky.contrast(wall(0), white)
        let evening = try SetupSky.contrast(wall(3), white)
        let night = try SetupSky.contrast(wall(6), white)
        #expect(day < evening)
        #expect(evening < night)
    }

    @Test("The words are typed before the lock, and the page is gone once it is locked")
    func typing() {
        let early = SetupRoomScene.document(at: 0.2).count
        let late = SetupRoomScene.document(at: 5).count
        #expect(early < late)
        #expect(SetupRoomScene.document(at: SetupOpening.timeArrives + 0.1).isEmpty)
    }

    @Test("The choices read on the darkest room behind them")
    func choicesAreReadable() {
        let still = SetupRoomScene.room(at: SetupOpening.duration)
        for column in 0 ... 20 {
            for row in 0 ... 20 {
                let point = CGPoint(
                    x: 56 + 360 * Double(column) / 20,
                    y: 176 + 240 * Double(row) / 20
                )
                let color = SetupRoomScene.color(at: point, in: still)
                #expect(SetupSky.contrast(SetupSky.ink, color) >= 4.5, "\(point)")
            }
        }
    }
}

import AppKit
@testable import Curfew
import Testing

@MainActor
struct CoveringInputLogTests {
    @MainActor
    private final class Fixture {
        var time: TimeInterval = 100
        var state = CoveringInputLog.State(
            isActive: true, keyDisplay: 1, responder: .textField, frontmostApp: "curfew"
        )
        var windows: [CoveringInputLog.OtherWindow] = []
        var windowReads = 0
        var lines: [String] = []

        func makeLog() -> CoveringInputLog {
            CoveringInputLog(
                now: { self.time }, state: { self.state },
                otherWindows: {
                    self.windowReads += 1
                    return self.windows
                },
                write: { self.lines.append($0) }
            )
        }
    }

    @Test("Nothing new writes nothing")
    func changeOnly() {
        let fixture = Fixture()
        let log = fixture.makeLog()
        for _ in 0 ..< 60 {
            log.update()
            fixture.time += 1
        }
        #expect(fixture.lines.count == 1)
        fixture.state.responder = .none
        log.update()
        #expect(fixture.lines.count == 2)
        #expect(fixture.lines.last?.contains("focus none") == true)
    }

    @Test("Input between two lines is added up in the next one")
    func rateLimit() {
        let fixture = Fixture()
        let log = fixture.makeLog()
        log.update()
        for _ in 0 ..< 5 {
            log.keyPressed()
            log.clicked(onControl: true)
            log.clicked(onControl: false)
            fixture.time += 0.5
            log.update()
        }
        #expect(fixture.lines.count == 1)
        fixture.time += 0.5
        log.update()
        #expect(fixture.lines.count == 2)
        #expect(fixture.lines.last?.contains("keys 5") == true)
        #expect(
            fixture.lines.last?.contains("clicks 5 on controls, 5 on background") == true
        )
    }

    @Test("A lost keyboard is reported while it lasts and once it returns")
    func keyboardLoss() {
        let fixture = Fixture()
        let log = fixture.makeLog()
        log.update()
        fixture.time += 4
        fixture.state.keyDisplay = nil
        log.resignedKey()
        #expect(fixture.lines.last?.contains("keyboard lost 1x") == true)
        #expect(fixture.lines.last?.contains("without keyboard for 0.0s") == true)
        fixture.time += 7
        fixture.state.keyDisplay = 1
        log.becameKey()
        #expect(fixture.lines.count == 3)
        #expect(fixture.lines.last?.contains("longest 7.0s") == true)
        #expect(fixture.lines.last?.contains("without keyboard") == false)
    }

    @Test("The window list is read on a slow timer and when focus changes")
    func windowListReads() {
        let fixture = Fixture()
        let log = fixture.makeLog()
        log.update()
        for _ in 0 ..< 9 {
            fixture.time += 1
            log.update()
        }
        #expect(fixture.windowReads == 1)
        fixture.time += 1
        log.update()
        #expect(fixture.windowReads == 2)
        fixture.time += 1
        log.resignedKey()
        #expect(fixture.windowReads == 3)
    }

    @Test("Only covering windows and system dialogs are listed, without titles")
    func parsing() {
        func window(_ pid: pid_t, _ owner: String, _ layer: Int) -> [String: Any] {
            [
                kCGWindowOwnerPID as String: pid, kCGWindowOwnerName as String: owner,
                kCGWindowLayer as String: layer, kCGWindowName as String: "Private title",
                kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300, "Height": 200]
            ]
        }
        let found = CoveringInputLog.parse(
            [
                window(1, "Curfew", 1001), window(2, "Player", 1001), window(3, "Browser", 0),
                window(4, "UserNotificationCenter", 8)
            ],
            atOrAbove: 1001, ownPID: 1
        )
        let bounds = CGRect(x: 10, y: 20, width: 300, height: 200)
        #expect(found == [
            .init(owner: "Player", layer: 1001, bounds: bounds),
            .init(owner: "UserNotificationCenter", layer: 8, bounds: bounds)
        ])
        let fixture = Fixture()
        fixture.windows = found
        fixture.makeLog().update()
        #expect(fixture.lines.first?.contains("Player layer 1001 at 10,20 size 300x200") == true)
        #expect(fixture.lines.first?.contains("Private title") == false)
    }
}

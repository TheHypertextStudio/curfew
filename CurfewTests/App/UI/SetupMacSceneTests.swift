@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// The small Mac shows what each choice on the screen does.
struct SetupMacSceneTests {
    private func scene(
        _ step: FirstRunStep, granted: Bool = false,
        configure: (inout SetupMacInputs) -> Void = { _ in
        }
    ) -> SetupMacScene {
        var inputs = SetupMacInputs(isAccessibilityGranted: granted)
        configure(&inputs)
        return SetupMacScene.scene(for: step, inputs: inputs)
    }

    @Test("The Mac is below the horizon for the opening and the week, and up for the rest")
    func rises() {
        for step in FirstRunStep.allCases {
            #expect(scene(step).isUp == ![.account, .schedule].contains(step), "\(step)")
        }
    }

    @Test("The questions on the Mac are the ones chosen")
    func questions() {
        let prompts = ReflectionPreset.evening[1].prompts ?? []
        let asking = scene(.reflection) { $0.eveningPrompts = prompts }
        #expect(asking.screen == .asking(.evening, prompts))
        let morning = scene(.reflection) {
            $0.gate = .morning
            $0.morningPrompts = ReflectionDefaults.morningPrompts
        }
        #expect(morning.screen == .asking(.morning, ReflectionDefaults.morningPrompts))
        #expect(morning.skyMinute != asking.skyMinute)
        #expect(scene(.reflection).screen == .locked, "no questions at curfew")
        #expect(scene(.reflection) { $0.gate = .morning }.screen == .working)
    }

    @Test("The permission shows Settings until it is allowed, then the lock")
    func permission() {
        #expect(scene(.permissions).screen == .settings)
        #expect(scene(.permissions, granted: true).screen == .locked)
    }

    @Test("The warnings play in order and end with the lock")
    func warnings() {
        let screens = (0 ... 5).map { beat in
            scene(.warnings) {
                $0.warnings = .default
                $0.beat = beat
            }
        }
        #expect(screens.map(\.screen) == [
            .warning(.thirtyMinutes, minutes: 30), .warning(.fifteenMinutes, minutes: 15),
            .warning(.fiveMinutes, minutes: 5), .warning(.twoMinutes, minutes: 2),
            .warning(.oneMinute, minutes: 1), .locked
        ])
        // The wallpaper gets nearer to curfew each time.
        for (earlier, later) in zip(screens, screens.dropFirst()) {
            #expect(later.skyMinute > earlier.skyMinute)
        }
        #expect(scene(.warnings) { $0.beat = 6 }.screen == screens[0].screen)
    }

    @Test("The moon never stands behind words")
    func moon() {
        #expect(!scene(.ready).showsMoon)
        #expect(!scene(.reflection).showsMoon)
        #expect(scene(.warnings).showsMoon)
        #expect(scene(.background).showsMoon)
    }

    @Test("The menu bar time and a work block show only when they are on")
    func options() {
        #expect(scene(.background) { $0.showsMenuBarIcon = true }.showsMenuBarItem)
        #expect(!scene(.background) { $0.showsMenuBarIcon = false }.showsMenuBarItem)
        #expect(scene(.integrations).screen == .working)
        #expect(scene(.integrations) { $0.startsWorkBlocks = true }.screen == .focused)
    }
}

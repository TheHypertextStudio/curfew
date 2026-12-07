@testable import Curfew
import Testing

/// Warning windows belong to one Space each, so a Space switch slides them in
/// with that Space's content instead of hiding them for the whole slide.
@MainActor
struct SpaceWindowsTests {
    private final class FakeWindow {
        var space: Int
        init(space: Int) {
            self.space = space
        }
    }

    @Test("A display gets a window on the Space the person is on")
    func makesAWindowForTheActiveSpace() {
        let active = 1
        var set = SpaceWindows<Int, FakeWindow> { $0.space == active }
        let placed = set.windowOnActiveSpace(for: 7) { FakeWindow(space: active) }
        #expect(placed.isNew)
        #expect(set.windows(for: 7).count == 1)
    }

    @Test("Returning to a Space reuses its window instead of stacking another")
    func reusesTheSpacesWindow() {
        let active = 1
        var set = SpaceWindows<Int, FakeWindow> { $0.space == active }
        let first = set.windowOnActiveSpace(for: 7) { FakeWindow(space: active) }
        let again = set.windowOnActiveSpace(for: 7) { FakeWindow(space: active) }
        #expect(!again.isNew)
        #expect(again.window === first.window)
        #expect(set.windows(for: 7).count == 1)
    }

    @Test("A new Space gets its own window and the old Space keeps its own")
    func eachSpaceKeepsItsWindow() {
        var active = 1
        var set = SpaceWindows<Int, FakeWindow> { $0.space == active }
        _ = set.windowOnActiveSpace(for: 7) { FakeWindow(space: active) }
        active = 2
        let second = set.windowOnActiveSpace(for: 7) { FakeWindow(space: active) }
        #expect(second.isNew)
        #expect(set.windows(for: 7).map(\.space) == [1, 2])
    }

    @Test("Disconnected displays give up every Space's window")
    func removesDisconnectedDisplays() {
        let active = 1
        var set = SpaceWindows<Int, FakeWindow> { $0.space == active }
        _ = set.windowOnActiveSpace(for: 7) { FakeWindow(space: active) }
        _ = set.windowOnActiveSpace(for: 8) { FakeWindow(space: active) }
        let removed = set.removeDisplays(except: [8])
        #expect(removed.count == 1)
        #expect(set.windows(for: 7).isEmpty)
        #expect(set.all.count == 1)
        #expect(set.removeAll().count == 1)
        #expect(set.isEmpty)
    }
}

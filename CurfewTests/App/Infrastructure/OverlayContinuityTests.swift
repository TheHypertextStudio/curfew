import AppKit
@testable import Curfew
import SwiftUI
import Testing

@MainActor
struct OverlayContinuityTests {
    @Test("Clock updates retain the actual window and SwiftUI host")
    func retainsHostAcrossTicks() throws {
        let windows = RestWindowStore()
        let display = RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        windows.reconcile(displays: [display], makeWindow: makeWindow)
        let original = try #require(windows.windows[1])
        let host = try #require(original.contentView)
        windows.reconcile(displays: [display], makeWindow: makeWindow)
        #expect(windows.windows[1] === original)
        #expect(windows.windows[1]?.contentView === host)
    }

    @Test("A disconnected display removes its retained overlay")
    func removesDisconnectedDisplay() {
        let windows = RestWindowStore()
        windows.reconcile(displays: [RestDisplay(id: 1, frame: .zero)], makeWindow: makeWindow)
        windows.reconcile(displays: [], makeWindow: makeWindow)
        #expect(windows.windows.isEmpty)
    }

    @Test("Rearranging a display changes its frame without replacing the host")
    func preservesHostOnRearrangement() throws {
        let windows = RestWindowStore()
        let first = RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        windows.reconcile(displays: [first], makeWindow: makeWindow)
        let host = try #require(windows.windows[1]?.contentView)
        let moved = RestDisplay(id: 1, frame: NSRect(x: -800, y: 0, width: 800, height: 600))
        windows.reconcile(displays: [moved], makeWindow: makeWindow)
        #expect(windows.windows[1]?.frame == moved.frame)
        #expect(windows.windows[1]?.contentView === host)
    }

    /// Stands in for WindowServer's Space assignment, which tests cannot change.
    private final class Spaces {
        var active = 1
        private var spaceByWindow: [ObjectIdentifier: Int] = [:]

        func place(_ window: NSWindow) -> NSWindow {
            spaceByWindow[ObjectIdentifier(window)] = active
            return window
        }

        func isOnActiveSpace(_ window: NSWindow) -> Bool {
            spaceByWindow[ObjectIdentifier(window)] == active
        }
    }

    @Test("Arriving on a Space the lock has not covered yet gives the display a window there")
    func addsAWindowOnANewSpace() throws {
        let spaces = Spaces()
        let windows = RestWindowStore(isOnActiveSpace: spaces.isOnActiveSpace)
        let display = RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let make = { spaces.place(makeWindow($0)) }
        windows.reconcile(displays: [display], makeWindow: make)
        let first = try #require(windows.windows[1])

        spaces.active = 2
        windows.reconcile(displays: [display], makeWindow: make)
        let second = try #require(windows.windows[1])
        #expect(second !== first)
        #expect(spaces.isOnActiveSpace(second))
        #expect(windows.allWindows.count == 2)
    }

    @Test("Returning to a Space shows its own lock window and keeps its SwiftUI host")
    func reusesTheSpacesWindow() throws {
        let spaces = Spaces()
        let windows = RestWindowStore(isOnActiveSpace: spaces.isOnActiveSpace)
        let display = RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let make = { spaces.place(makeWindow($0)) }
        windows.reconcile(displays: [display], makeWindow: make)
        let first = try #require(windows.windows[1])
        let host = try #require(first.contentView)
        spaces.active = 2
        windows.reconcile(displays: [display], makeWindow: make)

        spaces.active = 1
        windows.reconcile(displays: [display], makeWindow: make)
        #expect(windows.windows[1] === first)
        #expect(windows.windows[1]?.contentView === host)
        #expect(windows.allWindows.count == 2)
    }

    @Test("Releasing the lock fades out every Space's window")
    func leavesEverySpace() {
        let spaces = Spaces()
        var fading: [NSWindow] = []
        let windows = RestWindowStore(
            fade: { window, _, _ in fading.append(window) },
            isOnActiveSpace: spaces.isOnActiveSpace
        )
        let display = RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let make = { spaces.place(makeWindow($0)) }
        windows.reconcile(displays: [display], makeWindow: make)
        spaces.active = 2
        windows.reconcile(displays: [display], makeWindow: make)

        windows.leave(duration: 1)
        #expect(fading.count == 2)
        #expect(windows.allWindows.isEmpty)
        #expect(windows.departingCount == 2)
    }

    @Test("A disconnected display gives up its window on every Space")
    func removesEverySpaceOfADisconnectedDisplay() {
        let spaces = Spaces()
        let windows = RestWindowStore(isOnActiveSpace: spaces.isOnActiveSpace)
        let display = RestDisplay(id: 1, frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let make = { spaces.place(makeWindow($0)) }
        windows.reconcile(displays: [display], makeWindow: make)
        spaces.active = 2
        windows.reconcile(displays: [display], makeWindow: make)

        windows.reconcile(displays: [], makeWindow: make)
        #expect(windows.allWindows.isEmpty)
        #expect(windows.windows.isEmpty)
    }

    private func makeWindow(_ display: RestDisplay) -> NSWindow {
        let window = NSWindow(
            contentRect: display.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = NSHostingView(rootView: Text("A retained editor host"))
        return window
    }
}

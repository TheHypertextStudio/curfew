import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
private final class FakeDesktop {
    var uptime: TimeInterval = 100
    var isOnActiveSpace = true
    var windowsAbove: [OccludingWindowInfo] = []
    var isDisplayOwnedBySystem = false
    var audits = 0
    var reattached = 0
    var exited: [pid_t] = []
    var sleeps = 0
    var scheduled: [(delay: TimeInterval, action: @MainActor () -> Void)] = []
    let center = NotificationCenter()
    let panel = NSWindow()

    var system: LockoutCoverageMonitor.System {
        LockoutCoverageMonitor.System(
            uptime: { self.uptime },
            frontmostPID: { ProcessInfo.processInfo.processIdentifier },
            secondsSinceLastInput: { 0 },
            displays: { _ in
                [DisplayCoverageSnapshot(
                    displayID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100),
                    isAwake: true, isOnActiveSpace: self.isOnActiveSpace, isOcclusionVisible: true
                )]
            },
            addWindowList: { displays, _ in
                self.audits += 1
                return displays.map {
                    var display = $0
                    display.windowsAbove = self.windowsAbove
                    return display
                }
            },
            reattach: { _ in self.reattached += 1 },
            exitApp: { self.exited.append($0) },
            sleepDisplays: { self.sleeps += 1 },
            schedule: { self.scheduled.append(($0, $1)) }
        )
    }

    func makeMonitor(
        onDecision: @escaping @MainActor (LockoutCoverageDecision) -> Void = { _ in }
    ) -> LockoutCoverageMonitor {
        LockoutCoverageMonitor(
            system: system, workspaceCenter: center,
            facts: {
                LockoutCoverageMonitor.Facts(
                    mode: .coverAndRecover,
                    isDisplayOwnedBySystem: self.isDisplayOwnedBySystem,
                    panels: [1: self.panel]
                )
            },
            onDecision: onDecision
        )
    }

    /// Advances the clock through every check scheduled in the next `seconds`.
    func run(for seconds: TimeInterval) {
        let end = uptime + seconds
        while let next = scheduled.first, uptime + next.delay <= end {
            scheduled.removeFirst()
            uptime += next.delay
            next.action()
        }
        uptime = end
    }
}

@MainActor
struct LockoutCoverageMonitorTests {
    private let fullScreenApp = OccludingWindowInfo(
        ownerPID: 4242, ownerName: "Player", bundleIdentifier: "example.player",
        frame: CGRect(x: 0, y: 0, width: 100, height: 100), layer: 0
    )

    @Test("A full-screen app left over the lock is recovered without waiting for a tick")
    func recoversWithoutTicks() {
        let desktop = FakeDesktop()
        desktop.isOnActiveSpace = false
        desktop.windowsAbove = [fullScreenApp]
        let monitor = desktop.makeMonitor()
        monitor.engage()
        desktop.run(for: 6)

        #expect(desktop.reattached > 0)
        #expect(desktop.exited == [4242])
        #expect(desktop.sleeps == 1)
    }

    @Test("Switching to an app's Space during the lock is caught by the notification")
    func spaceChangeTriggersCheck() {
        let desktop = FakeDesktop()
        let monitor = desktop.makeMonitor()
        monitor.engage()
        desktop.run(for: 1)
        #expect(desktop.audits == 1)

        desktop.isOnActiveSpace = false
        desktop.center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        desktop.center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        #expect(desktop.scheduled.count == 1)
        desktop.run(for: 1)
        #expect(desktop.reattached > 0)
    }

    @Test("Checks stop once the lock covers the display again")
    func stopsAfterRecovery() {
        let desktop = FakeDesktop()
        desktop.isOnActiveSpace = false
        var decisions: [Bool] = []
        let monitor = desktop.makeMonitor { decisions.append($0.isCovered) }
        monitor.engage()
        desktop.run(for: 0.2)
        desktop.isOnActiveSpace = true
        desktop.run(for: 5)

        #expect(decisions == [false, true])
        #expect(desktop.scheduled.isEmpty)
        #expect(desktop.exited.isEmpty)
    }

    @Test("The password screen and the screen saver are left alone")
    func yieldsToSystem() {
        let desktop = FakeDesktop()
        desktop.isDisplayOwnedBySystem = true
        desktop.isOnActiveSpace = false
        desktop.windowsAbove = [fullScreenApp]
        let monitor = desktop.makeMonitor()
        monitor.engage()
        desktop.run(for: 30)
        monitor.engage()
        #expect(desktop.audits == 0)
        #expect(desktop.reattached == 0)
        #expect(desktop.sleeps == 0)
    }

    @Test("Releasing the lock cancels recovery that was already scheduled")
    func releaseCancelsRecovery() {
        let desktop = FakeDesktop()
        desktop.isOnActiveSpace = false
        desktop.windowsAbove = [fullScreenApp]
        let monitor = desktop.makeMonitor()
        monitor.engage()
        desktop.run(for: 0.2)
        monitor.release()
        desktop.run(for: 30)
        desktop.center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)

        #expect(desktop.reattached == 0)
        #expect(desktop.exited.isEmpty)
        #expect(desktop.sleeps == 0)
        #expect(desktop.scheduled.isEmpty)
    }
}

struct LockoutWindowListTests {
    private let display = DisplayCoverageSnapshot(
        displayID: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100),
        isAwake: true, isOnActiveSpace: true, isOcclusionVisible: true
    )

    private func window(_ number: Int, pid: Int, alpha: Double = 1) -> [String: Any] {
        [
            kCGWindowNumber as String: number,
            kCGWindowOwnerPID as String: pid,
            kCGWindowOwnerName as String: "App \(pid)",
            kCGWindowLayer as String: 0,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: CGRect(x: 0, y: 0, width: 100, height: 100)
                .dictionaryRepresentation
        ]
    }

    private func annotate(_ windows: [[String: Any]]) -> DisplayCoverageSnapshot? {
        LockoutWindowList.annotate(
            [display], panelNumbers: [1: 7], windows: windows, bundleIdentifier: { "app.\($0)" }
        ).first
    }

    @Test("Only windows in front of the panel count, and near-invisible ones do not")
    func windowsInFront() {
        let result = annotate([
            window(3, pid: 30), window(4, pid: 40, alpha: 0.01), window(7, pid: 1), window(
                9,
                pid: 90
            )
        ])
        #expect(result?.isOnActiveSpace == true)
        #expect(result?.windowsAbove.map(\.ownerPID) == [30])
        #expect(result?.windowsAbove.first?.bundleIdentifier == "app.30")
        #expect(result?.windowsAbove.first?.frame == display.frame)
    }

    @Test("A panel missing from the on-screen list is on another Space")
    func missingPanel() {
        let result = annotate([window(3, pid: 30), window(9, pid: 90)])
        #expect(result?.isOnActiveSpace == false)
        #expect(result?.windowsAbove.map(\.ownerPID) == [30, 90])
    }

    @Test("A failed window-list read changes nothing")
    func emptyList() {
        #expect(annotate([]) == display)
    }
}

struct LockoutConsoleSessionTests {
    @Test("The password screen and another user's session own the display")
    func systemOwnership() {
        #expect(!LockoutConsoleSession.isOwnedBySystem([kCGSessionOnConsoleKey as String: true]))
        #expect(LockoutConsoleSession.isOwnedBySystem([
            kCGSessionOnConsoleKey as String: true, "CGSSessionScreenIsLocked": true
        ]))
        #expect(LockoutConsoleSession.isOwnedBySystem([kCGSessionOnConsoleKey as String: false]))
    }
}

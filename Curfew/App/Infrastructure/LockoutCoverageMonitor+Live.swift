import AppKit
import ApplicationServices
import OSLog

private let coverageLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "lockout-coverage"
)

extension LockoutCoverageMonitor.System {
    static var live: Self {
        Self(
            uptime: { ProcessInfo.processInfo.systemUptime },
            frontmostPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            secondsSinceLastInput: {
                CGEventSource.secondsSinceLastEventType(
                    .combinedSessionState, eventType: CGEventType(rawValue: ~0) ?? .null
                )
            },
            displays: { panels in
                panels.map { displayID, panel in
                    DisplayCoverageSnapshot(
                        displayID: displayID,
                        // Window-list frames use this same top-left coordinate space.
                        frame: CGDisplayBounds(displayID),
                        isAwake: CGDisplayIsAsleep(displayID) == 0,
                        isOnActiveSpace: panel.isOnActiveSpace,
                        isOcclusionVisible: panel.occlusionState.contains(.visible)
                    )
                }
            },
            addWindowList: { displays, panels in
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
                    as? [[String: Any]] ?? []
                return LockoutWindowList.annotate(
                    displays,
                    panelNumbers: panels.mapValues { CGWindowID(max(0, $0.windowNumber)) },
                    windows: list,
                    bundleIdentifier: {
                        NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
                    }
                )
            },
            reattach: { panel in
                // Clearing the behavior first makes macOS assign the panel's
                // Spaces again instead of keeping the stale assignment.
                let behavior = panel.collectionBehavior
                panel.orderOut(nil)
                panel.collectionBehavior = []
                panel.collectionBehavior = behavior
                panel.orderFrontRegardless()
            },
            exitApp: { LockoutAppExit.leaveFullScreenOrHide(pid: $0) },
            sleepDisplays: {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
                process.arguments = ["displaysleepnow"]
                do {
                    try process.run()
                } catch {
                    coverageLogger.error(
                        "display sleep failed: \(error.localizedDescription, privacy: .public)"
                    )
                }
            },
            schedule: { delay, action in
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    MainActor.assumeIsolated { action() }
                }
            }
        )
    }
}

/// Turns the raw on-screen window list into what sits above each lock panel.
enum LockoutWindowList {
    /// Windows this transparent cannot hide the lock.
    private static let minimumAlpha = 0.1

    /// - Parameter windows: The on-screen list, ordered front to back.
    static func annotate(
        _ displays: [DisplayCoverageSnapshot],
        panelNumbers: [CGDirectDisplayID: CGWindowID],
        windows: [[String: Any]],
        bundleIdentifier: (pid_t) -> String?
    ) -> [DisplayCoverageSnapshot] {
        // An empty list means the read failed, not that the screen is empty.
        guard !windows.isEmpty else { return displays }
        let numbers = windows.map { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
        return displays.map { display in
            let panelIndex = panelNumbers[display.displayID].flatMap { numbers.firstIndex(of: $0) }
            // A panel missing from the on-screen list is on another Space, so
            // everything listed is in front of it.
            return DisplayCoverageSnapshot(
                displayID: display.displayID,
                frame: display.frame,
                isAwake: display.isAwake,
                isOnActiveSpace: display.isOnActiveSpace && panelIndex != nil,
                isOcclusionVisible: display.isOcclusionVisible,
                windowsAbove: windows[..<(panelIndex ?? windows.endIndex)].compactMap {
                    occluder($0, bundleIdentifier: bundleIdentifier)
                }
            )
        }
    }

    private static func occluder(
        _ window: [String: Any],
        bundleIdentifier: (pid_t) -> String?
    ) -> OccludingWindowInfo? {
        guard let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 >= minimumAlpha
        else { return nil }
        return OccludingWindowInfo(
            ownerPID: pid,
            ownerName: window[kCGWindowOwnerName as String] as? String ?? "",
            bundleIdentifier: bundleIdentifier(pid),
            frame: frame,
            layer: (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        )
    }
}

/// Moves an app out of the lock's way without quitting it, so no work is lost.
enum LockoutAppExit {
    private static let queue = DispatchQueue(label: "studio.hypertext.curfew.lockout-app-exit")
    private static let messagingTimeout: Float = 0.25

    /// Runs off the main thread because an app that is not responding would
    /// otherwise hold the lock's own drawing for the length of the timeout.
    static func leaveFullScreenOrHide(pid: pid_t) {
        queue.async {
            let left = leaveFullScreen(pid: pid)
            coverageLogger.notice("app \(pid) covered the lock, left full screen: \(left)")
            if !left {
                NSRunningApplication(processIdentifier: pid)?.hide()
            }
        }
    }

    private static func leaveFullScreen(pid: pid_t) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application, kAXWindowsAttribute as CFString, &value
        ) == .success, let windows = value as? [AXUIElement] else { return false }
        var left = false
        for window in windows {
            AXUIElementSetMessagingTimeout(window, messagingTimeout)
            var isFullScreen: CFTypeRef?
            guard AXUIElementCopyAttributeValue(
                window, "AXFullScreen" as CFString, &isFullScreen
            ) == .success, isFullScreen as? Bool == true else { continue }
            left = AXUIElementSetAttributeValue(
                window, "AXFullScreen" as CFString, kCFBooleanFalse
            ) == .success || left
        }
        return left
    }
}

/// Whether the password screen, the screen saver or another user has the display.
enum LockoutConsoleSession {
    @MainActor static var isOwnedBySystem: Bool {
        guard NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.ScreenSaver.Engine"
        ).isEmpty else { return true }
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        return isOwnedBySystem(session)
    }

    static func isOwnedBySystem(_ session: [String: Any]) -> Bool {
        let isLocked = session["CGSSessionScreenIsLocked"] as? Bool ?? false
        let isOnConsole = session[kCGSessionOnConsoleKey as String] as? Bool ?? true
        return isLocked || !isOnConsole
    }
}

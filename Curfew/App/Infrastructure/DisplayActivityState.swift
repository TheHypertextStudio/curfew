import AppKit
import Foundation
import Observation
import SwiftUI

/// Tracks whether macOS has put displays to sleep so ambient SwiftUI animations
/// (such as ``SundownSky``) pause while no display is lit or the system sleeps.
@MainActor
@Observable
final class DisplayActivityState {
    /// Shared process-wide state read by ambient sky views.
    static let shared = DisplayActivityState()

    /// `true` while displays are asleep or the system is entering sleep.
    private(set) var areDisplaysAsleep = false

    @ObservationIgnored private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    /// Registers `NSWorkspace` sleep/wake observers outside unit-test hosts.
    init(observeWorkspaceNotifications: Bool? = nil) {
        let shouldObserve = observeWorkspaceNotifications ?? !RuntimeEnvironment.isUnitTestHost
        guard shouldObserve else { return }
        let center = NSWorkspace.shared.notificationCenter
        let sleepNames: [Notification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification
        ]
        for name in sleepNames {
            let token = center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleDisplaySleep()
                }
            }
            observers.append(token)
        }

        let wakeNames: [Notification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification
        ]
        for name in wakeNames {
            let token = center.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleDisplayWake()
                }
            }
            observers.append(token)
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
    }

    /// Marks displays asleep, pausing ambient sky rendering.
    func handleDisplaySleep() {
        if !areDisplaysAsleep {
            areDisplaysAsleep = true
        }
    }

    /// Marks displays awake, resuming ambient sky rendering.
    func handleDisplayWake() {
        if areDisplaysAsleep {
            areDisplaysAsleep = false
        }
    }
}

private struct DisplayActivityStateKey: EnvironmentKey {
    static let defaultValue: DisplayActivityState? = nil
}

extension EnvironmentValues {
    /// Injects hardware display sleep/wake state through SwiftUI's environment
    /// so views can override or test sleep behavior without reading `.shared`.
    var displayActivityState: DisplayActivityState {
        get { self[DisplayActivityStateKey.self] ?? DisplayActivityState.shared }
        set { self[DisplayActivityStateKey.self] = newValue }
    }
}

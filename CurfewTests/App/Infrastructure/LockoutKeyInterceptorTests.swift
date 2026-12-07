import CoreGraphics
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Unit tests for the pure watchdog decision that drives
/// ``LockoutKeyInterceptor``'s self-healing loop.
///
/// The live event tap, OS re-enable, and timer firing cannot run headlessly,
/// so they are exercised only through manual QA on a signed build. What *is*
/// unit-testable — and what these tests pin down — is the pure mapping from the
/// tap's observable facts (installed? OS-enabled?) to the remediation the
/// watchdog should take.
struct TapWatchdogDecisionTests {
    @Test("An installed, OS-enabled tap is healthy and needs no action")
    func installedAndEnabledIsHealthy() {
        #expect(
            LockoutKeyInterceptor.TapWatchdogDecision.decide(
                installed: true,
                enabled: true
            ) == .healthy
        )
    }

    @Test("An installed but OS-disabled tap is re-enabled in place")
    func installedButDisabledReEnables() {
        #expect(
            LockoutKeyInterceptor.TapWatchdogDecision.decide(
                installed: true,
                enabled: false
            ) == .reEnable
        )
    }

    @Test("A vanished (uninstalled) tap is recreated from scratch")
    func uninstalledRecreates() {
        #expect(
            LockoutKeyInterceptor.TapWatchdogDecision.decide(
                installed: false,
                enabled: false
            ) == .recreate
        )
    }

    @Test("Recreation wins even if a stale enabled flag lingers on a vanished tap")
    func uninstalledRecreatesRegardlessOfEnabledFlag() {
        #expect(
            LockoutKeyInterceptor.TapWatchdogDecision.decide(
                installed: false,
                enabled: true
            ) == .recreate
        )
    }
}

/// Unit tests for trackpad gesture interception policy and the tap's event
/// mask during lockout.
struct LockoutGesturePolicyTests {
    @Test("Gesture event type raw value matches NSEvent.EventType.gesture (29)")
    func gestureEventTypeRawValueIs29() {
        #expect(LockoutGesturePolicy.gestureEventTypeRawValue == 29)
    }

    @Test("Gesture events (rawValue 29) are blocked during lockout")
    func blocksGestureEventType() {
        #expect(LockoutGesturePolicy.shouldBlockEventType(29) == true)
    }

    @Test("Scroll wheel, mouse clicks, mouse moves, and keyDown are not blocked as gestures")
    func allowsNonGestureEventTypes() {
        #expect(
            LockoutGesturePolicy.shouldBlockEventType(
                CGEventType.scrollWheel.rawValue
            ) == false
        )
        #expect(
            LockoutGesturePolicy.shouldBlockEventType(
                CGEventType.leftMouseDown.rawValue
            ) == false
        )
        #expect(
            LockoutGesturePolicy.shouldBlockEventType(
                CGEventType.mouseMoved.rawValue
            ) == false
        )
        #expect(
            LockoutGesturePolicy.shouldBlockEventType(
                CGEventType.keyDown.rawValue
            ) == false
        )
    }

    @Test("Lockout event mask covers keys and gestures without pointer or scroll")
    func lockoutEventMaskIncludesKeysAndGesturesOnly() {
        let mask = LockoutKeyInterceptor.lockoutEventMask
        let keyDownBit = CGEventMask(1) << CGEventType.keyDown.rawValue
        let flagsChangedBit = CGEventMask(1) << CGEventType.flagsChanged.rawValue
        let gestureBit = CGEventMask(1) << 29
        let mouseMovedBit = CGEventMask(1) << CGEventType.mouseMoved.rawValue
        let scrollWheelBit = CGEventMask(1) << CGEventType.scrollWheel.rawValue

        #expect((mask & keyDownBit) != 0)
        #expect((mask & flagsChangedBit) != 0)
        #expect((mask & gestureBit) != 0)
        #expect((mask & mouseMovedBit) == 0)
        #expect((mask & scrollWheelBit) == 0)
    }
}

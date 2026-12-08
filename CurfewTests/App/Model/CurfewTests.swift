import CoreGraphics
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct CurfewTests {
    @Test func example() {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

    @Test("Initial setup prompt is shown only once")
    func initialSetupPromptShownOnlyOnce() {
        let suiteName = "CurfewSettingsStoreTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Unable to create isolated UserDefaults suite.")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = CurfewSettingsStore(defaults: defaults)

        #expect(store.consumeShouldShowInitialSetup())
        #expect(!store.consumeShouldShowInitialSetup())
    }

    @Test("Default settings start with setup incomplete")
    func setupStartsIncompleteByDefault() {
        #expect(!CurfewSettings.default.hasCompletedInitialSetup)
    }

    @MainActor
    @Test("Enforcement does not start until setup is explicitly completed")
    func enforcementArmsOnlyAfterSetupCompletion() {
        let suiteName = "CurfewSettingsStoreTests.SetupArming.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Unable to create isolated UserDefaults suite.")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = CurfewSettingsStore(defaults: defaults)
        let deadlineURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-setup-deadline-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: deadlineURL) }
        let model = CurfewAppModel(
            settingsStore: store,
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: LockoutDeadlineStore(recordURL: deadlineURL),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true)
        )

        model.start()
        #expect(!model.isEnforcementRunning)
        #expect(!model.settings.hasCompletedInitialSetup)

        model.completeInitialSetup(choice: .remoteControlsOnly)
        #expect(model.settings.hasCompletedInitialSetup)
        #expect(model.isEnforcementRunning)
    }
}

struct WarningBehaviorTests {
    @Test("Snooze action is only offered in thirty and fifteen-minute warning stages")
    func snoozeActionAvailability() {
        #expect(WarningStage.thirtyMinutes.supportsSnooze)
        #expect(WarningStage.fifteenMinutes.supportsSnooze)
        #expect(!WarningStage.fiveMinutes.supportsSnooze)
        #expect(!WarningStage.twoMinutes.supportsSnooze)
        #expect(!WarningStage.oneMinute.supportsSnooze)
        #expect(!WarningStage.lockout.supportsSnooze)
    }

    @Test("Floating countdown timer is shown only during final five minutes")
    func floatingTimerStageAvailability() {
        #expect(WarningStage.fiveMinutes.showsFloatingTimer)
        #expect(WarningStage.twoMinutes.showsFloatingTimer)
        #expect(WarningStage.oneMinute.showsFloatingTimer)
        #expect(!WarningStage.fifteenMinutes.showsFloatingTimer)
        #expect(!WarningStage.lockout.showsFloatingTimer)
    }
}

struct LockoutShortcutPolicyTests {
    @Test("Policy blocks targeted lockout shortcut combinations")
    func blocksTargetedShortcuts() {
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 48, flags: [.maskCommand])) // Cmd+Tab
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 12, flags: [.maskCommand])) // Cmd+Q
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 49, flags: [.maskCommand])) // Cmd+Space
        #expect(LockoutShortcutPolicy.shouldBlock(
            keyCode: 53,
            flags: [.maskCommand, .maskAlternate]
        )) // Cmd+Opt+Esc
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 123, flags: [.maskControl])) // Ctrl+Left
        #expect(LockoutShortcutPolicy.shouldBlock(
            keyCode: 124,
            flags: [.maskControl]
        )) // Ctrl+Right
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 125, flags: [.maskControl])) // Ctrl+Down
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 126, flags: [.maskControl])) // Ctrl+Up
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 99, flags: [])) // F3 Mission Control
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 118, flags: [])) // F4 Launchpad
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 103, flags: [])) // F11 Show Desktop
        #expect(LockoutShortcutPolicy.shouldBlock(keyCode: 4, flags: [.maskSecondaryFn])) // Fn+H
        #expect(LockoutShortcutPolicy.shouldBlock(
            keyCode: 3,
            flags: [.maskControl, .maskCommand]
        )) // Ctrl+Cmd+F fullscreen toggle
        #expect(LockoutShortcutPolicy.shouldBlock(
            keyCode: 3,
            flags: [.maskSecondaryFn]
        )) // Fn+F fullscreen toggle
    }

    @Test("Policy allows unrelated keystrokes and VoiceOver navigation")
    func allowsUnrelatedShortcuts() {
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 0,
            flags: [.maskCommand]
        )) // Cmd+A should pass
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 49,
            flags: []
        )) // Space by itself should pass
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 53,
            flags: [.maskCommand]
        )) // Cmd+Esc should pass
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 123,
            flags: [.maskControl, .maskAlternate]
        )) // Ctrl+Option+Left VoiceOver should pass
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 124,
            flags: [.maskControl, .maskAlternate]
        )) // Ctrl+Option+Right VoiceOver should pass
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 125,
            flags: [.maskControl, .maskAlternate]
        )) // Ctrl+Option+Down VoiceOver should pass
        #expect(!LockoutShortcutPolicy.shouldBlock(
            keyCode: 126,
            flags: [.maskControl, .maskAlternate]
        )) // Ctrl+Option+Up VoiceOver should pass
    }

    @Test("Policy blocks Control-number shortcuts that jump to another desktop")
    func blocksDesktopNumberShortcuts() {
        for keyCode: CGKeyCode in [18, 19, 20, 21, 23, 22, 26, 28, 25, 29] {
            #expect(LockoutShortcutPolicy.shouldBlock(keyCode: keyCode, flags: [.maskControl]))
        }
        #expect(!LockoutShortcutPolicy.shouldBlock(keyCode: 18, flags: []))
    }

    @Test("Policy swallows the trackpad gestures that switch Spaces or open Mission Control")
    func blocksDockGestures() throws {
        for raw: UInt32 in [29, 30, 31] {
            #expect(try LockoutShortcutPolicy
                .shouldBlock(eventType: #require(CGEventType(rawValue: raw))))
        }
        for type: CGEventType in [.scrollWheel, .leftMouseDown, .mouseMoved, .keyDown] {
            #expect(!LockoutShortcutPolicy.shouldBlock(eventType: type))
        }
    }

    @Test("Lockout tap listens for the Dock gesture stream as well as keys")
    func tapListensForDockGestures() {
        let mask = LockoutKeyInterceptor.eventMask
        for raw: UInt64 in [29, 30, 31] {
            #expect(mask & (1 << raw) != 0)
        }
        #expect(mask & (1 << UInt64(CGEventType.keyDown.rawValue)) != 0)
        #expect(mask & (1 << UInt64(CGEventType.flagsChanged.rawValue)) != 0)
    }
}

struct AccessibilityConfigurationTests {
    @Test("Reduce motion disables lockout background animation")
    func reduceMotionConfiguration() {
        let animated = LockoutVisualConfiguration.resolve(
            reduceMotion: false,
            reduceTransparency: false
        )
        let reduced = LockoutVisualConfiguration.resolve(
            reduceMotion: true,
            reduceTransparency: false
        )

        #expect(animated.animateBackground)
        #expect(!reduced.animateBackground)
    }

    @Test("Reduce transparency switches to stronger solid panel treatment")
    func reduceTransparencyConfiguration() {
        let reducedTransparency = LockoutVisualConfiguration.resolve(
            reduceMotion: false,
            reduceTransparency: true
        )

        #expect(reducedTransparency.usesSolidPanels)
    }

    @Test("VoiceOver hears when this Mac unlocks")
    func voiceOverSummaryIncludesUnlockCopy() {
        let now = Date()
        let unlock = now.addingTimeInterval(8 * 3600)
        let summary = LockScreenContent.resolve(
            status: .lockedUntil(unlock), now: now, leadMinutes: 30, voice: .standard
        ).accessibilitySummary

        #expect(summary.hasPrefix("This Mac is locked until"))
        #expect(summary.contains(unlock.formatted(date: .omitted, time: .shortened)))
    }
}

struct ShutdownWorkflowTests {
    @Test("Workflow requests graceful termination before issuing shutdown command")
    func gracefulBeforeShutdown() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var workflow = ShutdownWorkflow()
        let spy = ShutdownControllerSpy(results: [true])

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 1),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(spy.callLog == ["graceful", "shutdown"])
        #expect(workflow.phase == .completed)
    }

    @Test("Workflow retries once after sixty seconds when first shutdown attempt fails")
    func retriesOnceAfterFailure() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var workflow = ShutdownWorkflow()
        let spy = ShutdownControllerSpy(results: [false, true])

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 1),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(workflow.phase == .retryScheduled(date: now.addingTimeInterval(10 * 60 + 1 + 60)))

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 62),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(workflow.phase == .completed)
    }

    @Test("Workflow remains failed and does not keep retrying after second failure")
    func failureAfterRetryKeepsLockoutState() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var workflow = ShutdownWorkflow()
        let spy = ShutdownControllerSpy(results: [false, false])

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 1),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 62),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(workflow.phase == .failed)

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 120),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(workflow.phase == .failed)
        #expect(spy.callLog == ["graceful", "shutdown", "graceful", "shutdown"])
    }

    @Test("Workflow stops retrying and shows recovery guidance when shutdown automation is denied")
    func permissionDeniedStopsRetrying() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var workflow = ShutdownWorkflow()
        let spy = ShutdownControllerSpy(outcomes: [.permissionDenied])

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 1),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(workflow.phase == .permissionDenied)
        #expect(spy.callLog == ["graceful", "shutdown"])

        workflow.update(
            now: now.addingTimeInterval(10 * 60 + 120),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        #expect(workflow.phase == .permissionDenied)
        #expect(spy.callLog == ["graceful", "shutdown"])

        let status = workflow.statusLine(now: now.addingTimeInterval(10 * 60 + 120))
        #expect(status?.contains("Automation") == true)
        #expect(status?.contains("System Events") == true)
    }
}

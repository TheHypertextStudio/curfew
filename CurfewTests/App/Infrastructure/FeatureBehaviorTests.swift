// Behavior tests for warning notifications, overlay window configuration,
// encouragement message rotation, auto-shutdown, and warning-interval
// persistence.
//
// These tests anchor the runtime behavior of the user-visible "curfew is
// approaching" signals. Related tests were split into
// `OverrideAndExtensionBehaviorTests`, `AppConfigurationBehaviorTests`, and
// `OnboardingAndUIBehaviorTests` so each file stays under the SwiftLint
// file-length threshold.

import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import SwiftUI
import Testing
import UserNotifications

@MainActor
struct WarningNotificationManagerTests {
    @Test("T-30 and T-15 notifications include snooze category without sound")
    func earlyWarningPayload() throws {
        let thirty = try #require(WarningNotificationManager.payload(for: .thirtyMinutes))
        let fifteen = try #require(WarningNotificationManager.payload(for: .fifteenMinutes))

        #expect(thirty.categoryIdentifier == WarningNotificationManager
            .warningSnoozeCategoryIdentifier)
        #expect(fifteen.categoryIdentifier == WarningNotificationManager
            .warningSnoozeCategoryIdentifier)
        #expect(!thirty.playsSound)
        #expect(!fifteen.playsSound)
        #expect(thirty.interruptionLevel == .active)
        #expect(fifteen.interruptionLevel == .active)
    }

    @Test("Warnings show as banners while Curfew is the front app")
    func foregroundPresentation() {
        #expect(WarningNotificationManager.foregroundPresentation == [.banner, .list, .sound])
    }

    @Test("Final warning notifications use standard category with sound")
    func finalWarningPayload() throws {
        let five = try #require(WarningNotificationManager.payload(for: .fiveMinutes))
        let two = try #require(WarningNotificationManager.payload(for: .twoMinutes))
        let one = try #require(WarningNotificationManager.payload(for: .oneMinute))

        #expect(five.categoryIdentifier == WarningNotificationManager.warningCategoryIdentifier)
        #expect(two.categoryIdentifier == WarningNotificationManager.warningCategoryIdentifier)
        #expect(one.categoryIdentifier == WarningNotificationManager.warningCategoryIdentifier)
        #expect([five, two, one].allSatisfy { $0.interruptionLevel == .timeSensitive })
        #expect(five.playsSound)
        #expect(two.playsSound)
        #expect(one.playsSound)
        #expect(WarningNotificationManager.payload(for: .lockout) == nil)
    }

    @Test("Notification category definitions expose snooze action only in snooze category")
    func categoryDefinitions() {
        let definitions = WarningNotificationManager.categoryDefinitions()
        let byIdentifier = Dictionary(uniqueKeysWithValues: definitions.map { ($0.identifier, $0) })

        let snoozeDefinition =
            byIdentifier[WarningNotificationManager.warningSnoozeCategoryIdentifier]
        let warningDefinition = byIdentifier[WarningNotificationManager.warningCategoryIdentifier]

        #expect(snoozeDefinition?
            .actionIdentifiers == [WarningNotificationManager.snoozeActionIdentifier])
        #expect(warningDefinition?.actionIdentifiers == [])
    }
}

@MainActor
struct OverlayWindowConfigurationTests {
    @Test("Early warning notices accept dismissal above fullscreen apps")
    func earlyNoticeWindowConfiguration() {
        let configuration = WarningNoticeCoordinator.windowConfiguration
        #expect(configuration.level == NSWindow.Level.screenSaver)
        #expect(!configuration.ignoresMouseEvents)
        // A window on every Space is hidden for the whole Space slide; one
        // window per Space slides in with the Space's content.
        #expect(!configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.canJoinAllSpaces))
        #expect(configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.fullScreenAuxiliary))
    }

    @Test("Warning overlay windows stay visible above fullscreen apps without capturing input")
    func warningWindowConfiguration() {
        let configuration = OverlayCoordinator.warningWindowConfiguration
        #expect(configuration.styleMask == [.borderless, .nonactivatingPanel])
        #expect(configuration.level == NSWindow.Level.screenSaver)
        #expect(configuration.ignoresMouseEvents)
        #expect(!configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.canJoinAllSpaces))
        #expect(configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.fullScreenAuxiliary))
        #expect(configuration.collectionBehavior.contains(NSWindow.CollectionBehavior.stationary))
        #expect(configuration.collectionBehavior.contains(NSWindow.CollectionBehavior.ignoresCycle))
    }

    @Test("The warning dim closes in from the edges as dusk gathers, with no color cast")
    func warningDimIsAVignette() {
        #expect(WarningDim.edgeOpacity(dusk: 0) == 0)
        #expect(WarningDim.centerOpacity(dusk: 0) == 0)
        #expect(WarningDim.centerOpacity(dusk: 1) < WarningDim.edgeOpacity(dusk: 1))
        #expect(WarningDim.edgeOpacity(dusk: 0.5) < WarningDim.edgeOpacity(dusk: 1))
        #expect(WarningDim.flatOpacity(dusk: 1) >= WarningDim.edgeOpacity(dusk: 1))
        #expect(WarningDim.flatOpacity(dusk: 0) == 0)
    }

    @Test("Notice windows appear without animation and cast their own shadow")
    func noticeWindowIsStill() {
        let window = WarningNoticeCoordinator.makeWindow(
            frame: NSRect(x: 0, y: 0, width: 32, height: 32), screen: nil,
            state: WarningNoticeState()
        )
        defer { window.orderOut(nil) }
        #expect(window.animationBehavior == .none)
        #expect(window.hasShadow)
        #expect(!window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(window.collectionBehavior.contains(.stationary))
    }

    @Test("Lockout windows sit above screenSaver level and capture input")
    func lockoutWindowConfiguration() {
        let configuration = OverlayCoordinator.lockoutWindowConfiguration
        #expect(configuration.styleMask == [.borderless, .nonactivatingPanel])
        #expect(configuration.level == OverlayCoordinator.lockoutWindowLevel)
        #expect(!configuration.ignoresMouseEvents)
        // A window on every Space is hidden for the whole Space slide, which
        // uncovered the desktop under the lock mid-swipe.
        #expect(!configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.canJoinAllSpaces))
        #expect(configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.fullScreenAuxiliary))
        #expect(configuration.collectionBehavior.contains(NSWindow.CollectionBehavior.stationary))
        #expect(configuration.collectionBehavior.contains(NSWindow.CollectionBehavior.ignoresCycle))
        #expect(!configuration.isMovable)
        #expect(!configuration.canHide)
    }

    @Test("The morning screen keeps one window per Space like the lock it replaces")
    func daybreakWindowConfiguration() {
        let configuration = OverlayCoordinator.daybreakWindowConfiguration
        #expect(configuration.level == OverlayCoordinator.lockoutWindowLevel)
        #expect(!configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.canJoinAllSpaces))
        #expect(configuration.collectionBehavior
            .contains(NSWindow.CollectionBehavior.fullScreenAuxiliary))
    }

    @Test("Applying the lockout configuration keeps the window visible when the app is hidden")
    func lockoutWindowCannotHide() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 32, height: 32),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        OverlayCoordinator().apply(
            configuration: OverlayCoordinator.lockoutWindowConfiguration, to: window
        )
        #expect(!window.canHide)
    }
}

struct WarningNoticeVisibilityTests {
    @Test("Dismissing an early warning leaves the next stage available")
    func dismissalAppliesOnlyToTheCurrentStage() {
        var visibility = WarningNoticeVisibility()
        #expect(visibility.shouldShow(.thirtyMinutes))
        visibility.dismiss(.thirtyMinutes)
        #expect(!visibility.shouldShow(.thirtyMinutes))
        #expect(visibility.shouldShow(.fifteenMinutes))
        #expect(visibility.shouldShow(.fiveMinutes))
        visibility.reset()
        #expect(visibility.shouldShow(.thirtyMinutes))
    }
}

struct LockHeadlineTests {
    @Test("The lock says one thing instead of rotating status reports")
    func headlineIsTheVoicePacks() {
        #expect(EncouragementMessageCatalog.next(after: nil) == "That's the day.")
        #expect(EncouragementMessageCatalog.next(after: "That's the day.") == "That's the day.")
        #expect(EncouragementMessageCatalog.postOverride == "Curfew's over. Welcome back.")
    }
}

struct AutoShutdownConfigurationTests {
    @Test("Default auto-shutdown delay is 10 minutes")
    func defaultAutoShutdownDelay() {
        #expect(CurfewSettings.default.autoShutdownDelayMinutes == 10)
    }

    @Test("Shutdown countdown status line appears while waiting")
    func shutdownCountdownStatusLine() {
        var workflow = ShutdownWorkflow()
        let spy = ShutdownControllerSpy(results: [])
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )

        let status = workflow.statusLine(now: now)
        #expect(status?.contains("10:00") == true)
        #expect(status?.contains("shut down") == true)
        #expect(status?.contains("sleep") == false)
    }

    @Test("Shutdown delay clamps to one minute minimum")
    func shutdownDelayMinimumClamp() {
        var workflow = ShutdownWorkflow()
        let spy = ShutdownControllerSpy(results: [])
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 0,
            controller: spy
        )

        let status = workflow.statusLine(now: now)
        #expect(status?.contains("1:00") == true)
    }

    @Test("Permission-denied shutdown status points users to Automation settings")
    func shutdownPermissionDeniedStatusLine() {
        var workflow = ShutdownWorkflow()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let spy = ShutdownControllerSpy(outcomes: [.permissionDenied])

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 1,
            controller: spy
        )
        workflow.update(
            now: now.addingTimeInterval(61),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 1,
            controller: spy
        )

        let status = workflow.statusLine(now: now.addingTimeInterval(61))
        #expect(status?.contains("Privacy & Security") == true)
        #expect(status?.contains("Automation") == true)
        #expect(status?.contains("Curfew") == true)
        #expect(status?.contains("System Events") == true)
    }
}

struct WarningIntervalsPersistenceTests {
    @Test("Warning intervals are normalized and persisted")
    func warningIntervalsPersistNormalized() {
        let suiteName = "CurfewSettingsStoreTests.WarningIntervals.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Unable to create isolated UserDefaults suite.")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.warningIntervals = WarningIntervals(
            thirtyMinutes: 10,
            fifteenMinutes: 9,
            fiveMinutes: 8,
            twoMinutes: 7,
            oneMinute: 6
        )
        store.save(settings)

        let loaded = store.load()
        #expect(loaded.warningIntervals == settings.warningIntervals.normalized)
    }
}

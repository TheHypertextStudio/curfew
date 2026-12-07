import AppKit
@testable import Curfew
@testable import CurfewKit
import SwiftUI
import Testing

@MainActor
struct WarningNoticeCoordinatorTests {
    @Test("Notice window configuration joins all Spaces and ignores window cycling")
    func windowConfigurationIncludesIgnoresCycle() {
        let behavior = WarningNoticeCoordinator.windowConfiguration.collectionBehavior
        #expect(behavior.contains(.ignoresCycle))
        #expect(behavior.contains(.canJoinAllSpaces))
        #expect(behavior.contains(.fullScreenAuxiliary))
        #expect(behavior.contains(.stationary))
    }

    @Test("Notice frame anchors to screenFrame below menu bar and notch across Space changes")
    func noticeFrameConsistentAcrossDesktopAndFullScreen() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let desktopVisible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let notchedVisible = CGRect(x: 0, y: 0, width: 1440, height: 868)
        let expectedX = screenFrame.maxX
            - WarningNoticeCoordinator.size.width
            - CurfewSpacing.xLarge
        let margin = CurfewSpacing.xLarge

        let desktopFrame = WarningNoticeCoordinator.noticeFrame(
            for: screenFrame,
            visibleFrame: desktopVisible,
            safeAreaTopInset: 0
        )
        let fullScreenNotchlessFrame = WarningNoticeCoordinator.noticeFrame(
            for: screenFrame,
            visibleFrame: screenFrame,
            safeAreaTopInset: 0
        )
        let fullScreenNotchedFrame = WarningNoticeCoordinator.noticeFrame(
            for: screenFrame,
            visibleFrame: notchedVisible,
            safeAreaTopInset: 32
        )
        let fullScreenInsetOnlyFrame = WarningNoticeCoordinator.noticeFrame(
            for: screenFrame,
            visibleFrame: screenFrame,
            safeAreaTopInset: 32
        )

        #expect(desktopFrame.origin.x == expectedX)
        #expect(desktopFrame.origin.y == 900 - 25 - WarningNoticeCoordinator.size.height - margin)
        #expect(desktopFrame.size == WarningNoticeCoordinator.size)

        #expect(fullScreenNotchlessFrame.origin.x == expectedX)
        #expect(fullScreenNotchlessFrame.origin.y ==
            900 - 24 - WarningNoticeCoordinator.size.height - margin)
        #expect(abs(desktopFrame.maxY - fullScreenNotchlessFrame.maxY) <= 1)

        #expect(fullScreenNotchedFrame.origin.x == expectedX)
        #expect(fullScreenNotchedFrame.origin.y ==
            900 - 32 - WarningNoticeCoordinator.size.height - margin)
        #expect(fullScreenInsetOnlyFrame == fullScreenNotchedFrame)
    }

    @Test("Active Space change re-attaches off-Space notices and stops after hide")
    func activeSpaceDidChangeReattachesOffSpaceNotices() throws {
        try #require(!NSScreen.screens.isEmpty)
        let center = NotificationCenter()
        var isOnActiveSpace = false
        var reattached: [NSPanel] = []

        let coordinator = WarningNoticeCoordinator(
            notificationCenter: center,
            isOnActiveSpace: { _ in isOnActiveSpace },
            reattachWindow: { window in reattached.append(window) }
        )
        defer { coordinator.reset() }

        coordinator.update(
            stage: .thirtyMinutes,
            curfew: Date().addingTimeInterval(1800),
            minutesRemaining: 30
        )

        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        #expect(reattached.count == NSScreen.screens.count)

        isOnActiveSpace = true
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        #expect(reattached.count == NSScreen.screens.count)

        isOnActiveSpace = false
        coordinator.reattachVisibleNotices()
        #expect(reattached.count == NSScreen.screens.count * 2)

        coordinator.hide()
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        #expect(reattached.count == NSScreen.screens.count * 2)
    }

    @Test("Inline extension visibility helper gates on dismissible stage, capability, and title")
    func inlineExtensionVisibilityPredicate() {
        let state = WarningNoticeState()
        state.canRequestExtension = true
        state.extensionRequestTitle = "15 more minutes"

        for stage in [WarningStage.thirtyMinutes, .fifteenMinutes] {
            state.stage = stage
            #expect(WarningNoticeView.showsInlineExtension(for: state))
        }

        for stage in [WarningStage.fiveMinutes, .twoMinutes, .oneMinute, .none, .lockout] {
            state.stage = stage
            #expect(!WarningNoticeView.showsInlineExtension(for: state))
        }

        state.stage = .thirtyMinutes
        state.canRequestExtension = false
        #expect(!WarningNoticeView.showsInlineExtension(for: state))

        state.canRequestExtension = true
        state.extensionRequestTitle = ""
        #expect(!WarningNoticeView.showsInlineExtension(for: state))
    }

    @Test("WarningNoticeView renders inline extension only on dismissible stages and fits 420x100")
    func inlineExtensionRenderedAndSizedCleanly() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let curfew = now.addingTimeInterval(1800)

        let earlyWithExtend = try renderNoticePNG(
            stage: .thirtyMinutes, now: now, curfew: curfew,
            canRequestExtension: true, title: "15 more minutes"
        )
        let earlyWithoutExtend = try renderNoticePNG(
            stage: .thirtyMinutes, now: now, curfew: curfew,
            canRequestExtension: false, title: "15 more minutes"
        )
        #expect(earlyWithExtend.png != earlyWithoutExtend.png)
        #expect(earlyWithExtend.fittingSize.width <= WarningNoticeCoordinator.size.width)
        #expect(earlyWithExtend.fittingSize.height <= WarningNoticeCoordinator.size.height)

        for stage in [WarningStage.fiveMinutes, .twoMinutes, .oneMinute] {
            let withExtend = try renderNoticePNG(
                stage: stage, now: now, curfew: curfew,
                canRequestExtension: true, title: "15 more minutes"
            )
            let withoutExtend = try renderNoticePNG(
                stage: stage, now: now, curfew: curfew,
                canRequestExtension: false, title: "15 more minutes"
            )
            #expect(withExtend.png == withoutExtend.png)
        }
    }

    @Test("Coordinator update forwards extension capability and callback")
    func coordinatorForwardsExtensionArguments() throws {
        try #require(!NSScreen.screens.isEmpty)
        let center = NotificationCenter()
        let coordinator = WarningNoticeCoordinator(notificationCenter: center)
        defer { coordinator.reset() }

        var extended = false
        coordinator.update(
            stage: .fifteenMinutes,
            curfew: Date().addingTimeInterval(900),
            minutesRemaining: 15,
            canRequestExtension: true,
            extensionRequestTitle: "15 more minutes",
            onRequestExtension: { extended = true }
        )
        coordinator.reattachVisibleNotices { _ in true }
        #expect(!extended)
    }

    private func renderNoticePNG(
        stage: WarningStage, now: Date, curfew: Date,
        canRequestExtension: Bool, title: String
    ) throws -> (png: Data, fittingSize: CGSize) {
        let state = WarningNoticeState()
        state.stage = stage
        state.curfew = curfew
        state.canRequestExtension = canRequestExtension
        state.extensionRequestTitle = title
        let frame = NSRect(origin: .zero, size: WarningNoticeCoordinator.size)
        let rootView = WarningNoticeView(state: state, now: now)
            .transaction { $0.disablesAnimations = true }
            .frame(width: frame.width, height: frame.height)
        let host = NSHostingView(rootView: rootView)
        let window = NSWindow(
            contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .darkAqua)
        host.appearance = window.appearance
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.displayIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        return (png, host.fittingSize)
    }
}

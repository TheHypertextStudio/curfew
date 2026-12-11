import AppKit
@testable import Curfew
@testable import CurfewKit
import Testing

@MainActor
struct DuskNoticeLayerTests {
    @Test("Notice windows live on one Space each and stay out of window cycling")
    func windowConfigurationIgnoresCycleWithoutJoiningAllSpaces() {
        let behavior = DuskNoticeLayer.windowConfiguration.collectionBehavior
        #expect(behavior.contains(.ignoresCycle))
        #expect(behavior.contains(.fullScreenAuxiliary))
        #expect(behavior.contains(.stationary))
        #expect(!behavior.contains(.canJoinAllSpaces))
    }

    @Test("Notice frame anchors to screenFrame below menu bar and notch across Space changes")
    func noticeFrameConsistentAcrossDesktopAndFullScreen() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let desktopVisible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let notchedVisible = CGRect(x: 0, y: 0, width: 1440, height: 868)
        let expectedX = screenFrame.maxX
            - DuskNoticeLayer.size.width
            - CurfewSpacing.xLarge
        let margin = CurfewSpacing.xLarge

        let desktopFrame = DuskNoticeLayer.noticeFrame(
            for: screenFrame,
            visibleFrame: desktopVisible,
            safeAreaTopInset: 0
        )
        let fullScreenNotchlessFrame = DuskNoticeLayer.noticeFrame(
            for: screenFrame,
            visibleFrame: screenFrame,
            safeAreaTopInset: 0
        )
        let fullScreenNotchedFrame = DuskNoticeLayer.noticeFrame(
            for: screenFrame,
            visibleFrame: notchedVisible,
            safeAreaTopInset: 32
        )
        let fullScreenInsetOnlyFrame = DuskNoticeLayer.noticeFrame(
            for: screenFrame,
            visibleFrame: screenFrame,
            safeAreaTopInset: 32
        )

        #expect(desktopFrame.origin.x == expectedX)
        #expect(desktopFrame.origin.y == 900 - 25 - DuskNoticeLayer.size.height - margin)
        #expect(desktopFrame.size == DuskNoticeLayer.size)

        #expect(fullScreenNotchlessFrame.origin.x == expectedX)
        #expect(fullScreenNotchlessFrame.origin.y ==
            900 - 24 - DuskNoticeLayer.size.height - margin)
        #expect(abs(desktopFrame.maxY - fullScreenNotchlessFrame.maxY) <= 1)

        #expect(fullScreenNotchedFrame.origin.x == expectedX)
        #expect(fullScreenNotchedFrame.origin.y ==
            900 - 32 - DuskNoticeLayer.size.height - margin)
        #expect(fullScreenInsetOnlyFrame == fullScreenNotchedFrame)
    }

    @Test("A notice with an action row keeps its top edge and grows downward")
    func noticeFrameTakesTheFittedHeight() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let plain = DuskNoticeLayer.noticeFrame(
            for: screenFrame, visibleFrame: visible, safeAreaTopInset: 0
        )
        let withActions = DuskNoticeLayer.noticeFrame(
            for: screenFrame, visibleFrame: visible, safeAreaTopInset: 0, height: 148
        )

        #expect(withActions.height == 148)
        #expect(withActions.width == DuskNoticeLayer.size.width)
        #expect(withActions.maxY == plain.maxY)
        #expect(withActions.minX == plain.minX)
    }
}

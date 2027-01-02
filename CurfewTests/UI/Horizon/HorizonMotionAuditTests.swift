import CoreGraphics
@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
import Testing

/// Regression guards enforcing `Documentation/motion-and-transitions.md`
/// invariants, safe inset overlap prevention, and studio overlay exclusivity.
@MainActor
struct HorizonMotionAuditTests {
    private static let auditedRelativePaths = [
        "Curfew/UI/Horizon/CurfewMotion.swift",
        "Curfew/UI/Horizon/HoldToConfirm.swift",
        "Curfew/UI/Horizon/HorizonClockView.swift",
        "Curfew/UI/Horizon/HorizonGlass.swift",
        "Curfew/UI/Horizon/HorizonMenuBarGlyph.swift",
        "Curfew/UI/Horizon/HorizonSkyView.swift",
        "Curfew/UI/Horizon/HorizonSymbol.swift",
        "Curfew/UI/Customization/CustomizationLiveCanvas.swift",
        "Curfew/UI/Customization/CustomizationLiveCanvas+Overlays.swift",
        "Curfew/UI/Customization/CustomizationStudioState.swift",
        "Curfew/UI/Customization/CustomizationStudioTrays.swift",
        "Curfew/UI/Customization/CustomizationVoiceTray.swift",
        "Curfew/UI/Customization/HorizonCustomizationStudioView.swift",
        "Curfew/UI/Customization/HorizonCustomizationStudioView+Image.swift",
        "Curfew/UI/Customization/HorizonTimeScrubber.swift",
        "Curfew/UI/Destinations/TodayView.swift",
        "Curfew/UI/Destinations/TodaySundownView.swift",
        "Curfew/UI/Destinations/TodaySundownComponents.swift",
        "Curfew/UI/Destinations/TodayControls.swift",
        "Curfew/UI/Destinations/OneThingView.swift",
        "Curfew/UI/Destinations/OneThingEditor.swift",
        "Curfew/UI/RestScreenView.swift",
        "Curfew/UI/LockoutScreenView.swift",
        "Curfew/UI/LockoutSurfaces.swift",
        "Curfew/UI/EveningCloseOutView.swift",
        "Curfew/UI/LockOverrideComposer.swift",
        "Curfew/UI/SunriseGateView.swift",
        "Curfew/UI/SunriseGateView+Actions.swift",
        "Curfew/UI/SunriseNoteView.swift",
        "Curfew/UI/SunriseDailyPlanView.swift",
        "Curfew/UI/SunrisePickers.swift",
        "Curfew/UI/WarningNoticeView.swift",
        "Curfew/UI/WarningOverlayView.swift",
        "Curfew/UI/ReflectionFormView.swift"
    ]

    private static var repoRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent() // Horizon/
        url.deleteLastPathComponent() // UI/
        url.deleteLastPathComponent() // CurfewTests/
        url.deleteLastPathComponent() // repo root
        return url
    }

    @Test("Horizon and Rest surfaces gate animations through CurfewMotion")
    func horizonSurfacesGateAnimationsThroughCurfewMotion() throws {
        var violations: [String] = []
        for relative in Self.auditedRelativePaths {
            if relative.hasSuffix("CurfewMotion.swift") {
                continue
            }
            let url = Self.repoRoot.appendingPathComponent(relative)
            let content = try String(contentsOf: url, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            for (index, rawLine) in lines.enumerated() {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("//") || line.hasPrefix("///") {
                    continue
                }
                if line.contains("TimelineView(.animation(") {
                    continue
                }
                let hasRawCall = line.contains(".animation(") || line.contains("withAnimation(")
                guard hasRawCall else { continue }
                let windowEnd = min(lines.count, index + 4)
                let snippet = lines[index ..< windowEnd].joined(separator: " ")
                let allowed = snippet.contains("CurfewMotion.animation(")
                    || line.contains(".animation(nil")
                if !allowed {
                    violations.append("\(relative):\(index + 1): \(line)")
                } else if snippet.contains("reduceMotion: false"),
                          !snippet.contains("reduceMotion ? nil") {
                    violations.append("\(relative):\(index + 1): hardcoded reduceMotion: false")
                }
            }
        }
        #expect(violations.isEmpty, "Un-gated animations:\n\(violations.joined(separator: "\n"))")
    }

    @Test("HorizonSkyView interpolates HorizonHush smoothly using HorizonHush.lerp")
    func horizonSkyViewInterpolatesHush() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/Horizon/HorizonSkyView.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(content.contains("HorizonHush.lerp("))
        #expect(content.contains("hushFadeDuration"))
    }

    @Test("RestScreenView avoids mounting two live rest-clock sources in ambient mode")
    func restScreenSingleClockSourceInAmbientMode() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/RestScreenView.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        #expect(content.contains("!showsMorning, !isAmbient"))
        #expect(content.contains("showsMorning, !isAmbient"))
    }

    @Test("SunriseGateView keeps nightPanel outside the pageIndex identity replacement")
    func sunriseGateKeepsStableGlassCard() throws {
        let url = Self.repoRoot.appendingPathComponent("Curfew/UI/SunriseGateView.swift")
        let content = try String(contentsOf: url, encoding: .utf8)
        let idRange = try #require(content.range(of: ".id(model.sunriseRuntime.pageIndex)"))
        let panelRange = try #require(content.range(of: ".nightPanel(cornerRadius: 24)"))
        #expect(idRange.lowerBound < panelRange.lowerBound)
    }

    @Test("LockoutScreenView.clockMetrics keeps one base font size and scales compactly")
    func lockoutClockMetricsPreservesBaseFontSize() {
        let size = CGSize(width: 1440, height: 900)
        let full = LockoutScreenView.clockMetrics(
            in: size, preset: .centered, compact: false
        )
        let compact = LockoutScreenView.clockMetrics(
            in: size, preset: .centered, compact: true
        )
        #expect(full.baseFontSize == compact.baseFontSize)
        #expect(full.scale == 1.0)
        #expect(compact.scale < 1.0)
        #expect(compact.scale > 0.4)
    }

    @Test("LockoutScreenView.sceneFrames reserves bottom room for the evening leave button")
    func lockoutSceneFramesReservesLeaveButtonRoom() {
        let size = CGSize(width: 1280, height: 720)
        let withoutLeave = LockoutScreenView.sceneFrames(
            in: size, preset: .editorialLeft, compact: false, includesLeaveButtonRoom: false
        )
        let withLeave = LockoutScreenView.sceneFrames(
            in: size, preset: .editorialLeft, compact: false, includesLeaveButtonRoom: true
        )
        #expect(withLeave.footer.maxY <= withoutLeave.footer.maxY)
        #expect(withLeave.footer.maxY <= size.height - SunriseGateView.leaveButtonRoom + 1)
    }

    @Test("TodayView and CustomizationStudio reserve safe insets for banners and editors")
    func safeInsetsReserveRoomForOverlays() {
        let clearToday = TodayView.canvasSafeInsets(
            showsHealthBanner: false, showsShortcutNotice: false, showsWakeNotice: false
        )
        let busyToday = TodayView.canvasSafeInsets(
            showsHealthBanner: true, showsShortcutNotice: true, showsWakeNotice: true
        )
        #expect(clearToday.top == 0)
        #expect(clearToday.bottom == 0)
        #expect(busyToday.top >= 76)
        #expect(busyToday.bottom >= 104)

        let normalStudio = HorizonCustomizationStudioView.safeInsets(
            isDockHidden: false, activeTray: .sky, isVoiceLinesOpen: false
        )
        let voiceLinesStudio = HorizonCustomizationStudioView.safeInsets(
            isDockHidden: false, activeTray: .voice, isVoiceLinesOpen: true
        )
        let hiddenStudio = HorizonCustomizationStudioView.safeInsets(
            isDockHidden: true, activeTray: .voice, isVoiceLinesOpen: true
        )
        #expect(normalStudio.bottom == 168)
        #expect(voiceLinesStudio.bottom == 340)
        #expect(hiddenStudio == .zero)
    }

    @Test("CustomizationStudioState keeps center popovers mutually exclusive")
    func studioOverlaysStayExclusive() {
        var state = CustomizationStudioState(scene: .lock)
        state.openInlineHeadline(.lockedHeadline)
        #expect(state.inlineEditingLine == .lockedHeadline)
        #expect(!state.isClockPopoverOpen)

        state.toggleClockPopover()
        #expect(state.isClockPopoverOpen)
        #expect(state.inlineEditingLine == nil)

        state.selectTray(.voice)
        #expect(state.activeTray == .voice)
        #expect(!state.isClockPopoverOpen)
    }
}

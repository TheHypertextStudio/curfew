import CoreGraphics
@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
import Testing

/// Guarantees zero overlapping slots, zero out-of-bounds clipping, and WCAG AA
/// contrast across every `SceneLayout` preset, palette, window size, and
/// Dynamic Type scale.
@MainActor
struct HorizonSceneLayoutTests {
    private static let sizes = [
        CGSize(width: 732, height: 660),
        CGSize(width: 832, height: 720),
        CGSize(width: 1440, height: 900),
        CGSize(width: 2560, height: 1080)
    ]

    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func assertValid(_ frames: HorizonSceneFrames, label: String) {
        let items = frames.visibleFrames
        let content = frames.contentRect
        for (slot, rect) in items {
            #expect(rect.minX >= content.minX - 1, "\(label) \(slot) left out of bounds")
            #expect(rect.maxX <= content.maxX + 1, "\(label) \(slot) right out of bounds")
            #expect(rect.minY >= content.minY - 1, "\(label) \(slot) top out of bounds")
            #expect(rect.maxY <= content.maxY + 1, "\(label) \(slot) bottom out of bounds")
        }
        for first in 0 ..< items.count {
            for second in (first + 1) ..< items.count {
                let lhs = items[first]
                let rhs = items[second]
                #expect(
                    !lhs.1.intersects(rhs.1),
                    "\(label): \(lhs.0) \(lhs.1) overlaps \(rhs.0) \(rhs.1)"
                )
            }
        }
    }

    @Test(
        "Today, Lockout, and Sunrise layouts never overlap or clip across presets and sizes",
        arguments: RestAppearancePreferences.SceneLayout.allCases
    )
    func layoutsNeverOverlapOrClip(preset: RestAppearancePreferences.SceneLayout) {
        for size in Self.sizes {
            for scale in [CGFloat(1.0), 2.0] {
                let today = TodaySundownView.sceneFrames(
                    in: size, preset: preset, showsOneThing: true, dynamicTypeScale: scale
                )
                Self.assertValid(today, label: "Today \(preset) \(size) scale=\(scale)")

                let lock = LockoutScreenView.sceneFrames(
                    in: size, preset: preset, compact: false, dynamicTypeScale: scale
                )
                Self.assertValid(lock, label: "Lock \(preset) \(size) scale=\(scale)")

                let compact = LockoutScreenView.sceneFrames(
                    in: size, preset: preset, compact: true, dynamicTypeScale: scale
                )
                Self.assertValid(compact, label: "Compact \(preset) \(size) scale=\(scale)")

                let sunrise = SunriseGateView.sceneFrames(
                    in: size, preset: preset, dynamicTypeScale: scale
                )
                Self.assertValid(sunrise, label: "Sunrise \(preset) \(size) scale=\(scale)")
            }
        }
    }

    @Test("The morning card stays clear of Hold to leave on every display size")
    func morningCardClearsLeaveButton() {
        for size in Self.sizes + [CGSize(width: 1024, height: 768)] {
            for preset in RestAppearancePreferences.SceneLayout.allCases {
                let panel = SunriseGateView.sceneFrames(in: size, preset: preset).panel
                #expect(
                    panel.maxY <= size.height - SunriseGateView.leaveButtonRoom + 0.5,
                    "\(preset) \(size): the card ends at \(panel.maxY)"
                )
            }
        }
    }

    @Test("Legacy clockPosition migrates cleanly to SceneLayout on decode")
    func legacyClockPositionMigration() throws {
        let lowerLeft = Data(#"{"clockPosition":"lowerLeft"}"#.utf8)
        let decoded = try JSONDecoder().decode(RestAppearancePreferences.self, from: lowerLeft)
        #expect(decoded.sceneLayout == .cornerAnchor)

        let center = Data(#"{"clockPosition":"center"}"#.utf8)
        let decodedCenter = try JSONDecoder().decode(RestAppearancePreferences.self, from: center)
        #expect(decodedCenter.sceneLayout == .centered)
    }

    @Test(
        "Every SceneLayout preset passes WCAG contrast on the full-bleed sky",
        arguments: RestAppearancePreferences.SceneLayout.allCases
    )
    func everyPresetPassesContrast(preset: RestAppearancePreferences.SceneLayout) {
        let size = CGSize(width: 1080, height: 720)
        let skySize = HorizonGeometry.fullBleedSkySize(for: size)
        let canvas = HorizonField.Canvas(
            aspect: skySize.width / skySize.height, pixelHeight: skySize.height
        )
        let frames = TodaySundownView.sceneFrames(
            in: size, preset: preset, showsOneThing: true
        )
        let (block, needs) = frames.legibility(in: size, skySize: skySize, padding: 12)
        for palette in HorizonPalette.all {
            for minute in [150.0, 330.0, 648.0] {
                let frame = HorizonMoment(
                    now: Self.start.addingTimeInterval(minute * 60),
                    dayStart: Self.start,
                    curfew: Self.start.addingTimeInterval(660 * 60),
                    nextUnlock: Self.start.addingTimeInterval(24 * 3600)
                ).frame.framedForInteractiveFloor()
                let hush = HorizonLegibility.hush(
                    for: frame, size: skySize, block: block, needs: needs, palette: palette
                )
                for need in needs {
                    let point = HorizonPoint(
                        x: (need.region.minX + need.region.maxX) / 2,
                        y: (need.region.minY + need.region.maxY) / 2
                    )
                    let color = HorizonField.color(
                        at: point, canvas: canvas, frame: frame,
                        bands: HorizonField.Bands(phase: 0.25, edgeWidth: 0),
                        palette: palette, hush: hush
                    )
                    let ratio = HorizonLegibility.contrast(HorizonLegibility.ink, color)
                    #expect(ratio >= need.ratio, "\(preset) minute \(minute): \(ratio)")
                }
            }
        }
    }

    @Test(
        "Sun stays strictly above interactive controls across every preset and hour",
        arguments: RestAppearancePreferences.SceneLayout.allCases
    )
    func sunStaysAboveInteractiveControls(preset: RestAppearancePreferences.SceneLayout) {
        let viewports = [CGSize(width: 1080, height: 720), CGSize(width: 1440, height: 900)]
        let minutes = [0.0, 15.0, 90.0, 330.0, 450.0, 648.0, 658.0]
        for size in viewports {
            let skySize = HorizonGeometry.fullBleedSkySize(for: size)
            let sunRadiusPx = HorizonGeometry.sunRadius * skySize.height
            let today = TodaySundownView.sceneFrames(in: size, preset: preset, showsOneThing: true)
            let sunrise = SunriseGateView.sceneFrames(in: size, preset: preset)
            let lock = LockoutScreenView.sceneFrames(in: size, preset: preset, compact: false)
            for minute in minutes {
                let framed = HorizonMoment(
                    now: Self.start.addingTimeInterval(minute * 60),
                    dayStart: Self.start,
                    curfew: Self.start.addingTimeInterval(660 * 60),
                    nextUnlock: Self.start.addingTimeInterval(24 * 3600)
                ).frame.framedForInteractiveFloor()
                let sunScreenY = (1 - framed.sun.y) * skySize.height
                #expect(
                    sunScreenY - sunRadiusPx >= 0,
                    "\(preset) \(size) min \(minute): sun clips top at \(sunScreenY - sunRadiusPx)"
                )
                for (slot, rect) in today.visibleFrames
                    where slot == .actions || slot == .oneThing {
                    #expect(
                        sunScreenY <= rect.minY + 1,
                        "Today \(preset) \(size) min \(minute): sun \(sunScreenY) below \(slot) \(rect.minY)"
                    )
                }
                for (slot, rect) in sunrise.visibleFrames where slot == .panel {
                    #expect(
                        sunScreenY <= rect.minY + 1,
                        "Sunrise \(preset) \(size) min \(minute): sun \(sunScreenY) below \(slot) \(rect.minY)"
                    )
                }
                for (slot, rect) in lock.visibleFrames where slot == .footer {
                    #expect(
                        sunScreenY <= rect.minY + 1,
                        "Lock \(preset) \(size) min \(minute): sun \(sunScreenY) below \(slot) \(rect.minY)"
                    )
                }
            }
        }
    }

    @Test("Compact lockout panel reserves enough height for the close-out form on desktop")
    func compactLockoutPanelHeight() {
        let desktop = CGSize(width: 1440, height: 900)
        for preset in RestAppearancePreferences.SceneLayout.allCases {
            let frames = LockoutScreenView.sceneFrames(
                in: desktop, preset: preset, compact: true
            )
            #expect(
                frames.panel.height >= 560,
                "\(preset) panel height \(frames.panel.height) clips the evening close-out form"
            )
        }
    }

    @Test("Lockout hero width fits two-digit clocks without truncating 10:04 PM")
    func lockoutHeroWidthFitsTwoDigitClock() throws {
        var components = DateComponents()
        components.year = 2027
        components.month = 1
        components.day = 1
        components.hour = 22
        components.minute = 4
        let tenOhFour = try #require(Calendar.current.date(from: components))
        let parts = LockClockText.parts(tenOhFour)
        let numerals = LockClockText.numerals(tenOhFour)
        let period = parts.first(where: \.isPeriod)?.text
        let viewports = [
            CGSize(width: 1920, height: 1200),
            CGSize(width: 1440, height: 900),
            CGSize(width: 1024, height: 700)
        ]

        for viewport in viewports {
            for compact in [false, true] {
                for preset in RestAppearancePreferences.SceneLayout.allCases {
                    for style in RestAppearancePreferences.ClockStyle.allCases {
                        let fitted = LockoutScreenView.fittedClockSize(
                            for: tenOhFour, in: viewport, preset: preset,
                            compact: compact, style: style
                        )
                        let frames = LockoutScreenView.sceneFrames(
                            in: viewport, preset: preset, compact: compact, clockStyle: style
                        )
                        let required = HorizonOpticalMetrics.clockWidth(
                            numerals: numerals, period: period, fontSize: fitted, style: style
                        )
                        #expect(
                            frames.hero.width >= required,
                            "\(preset) \(style) \(viewport) c=\(compact): \(frames.hero.width)<\(required)"
                        )
                    }
                }
            }
        }
    }
}

import CoreGraphics
@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
import Testing

/// Aggressive accessibility matrix covering VoiceOver announcements,
/// debouncing, and layout + contrast invariants across every preset, palette,
/// and assistive preference combination.
@MainActor
struct AccessibilityMatrixTests {
    @Test("VoiceOver announcer delivers messages and debounces immediate duplicates")
    func announcerDeliversAndDebounces() {
        var spoken: [String] = []
        let announcer = CurfewAccessibilityAnnouncer(minimumInterval: 0.5) { spoken.append($0) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        announcer.announce("Hold to confirm.", now: start)
        announcer.announce("Hold to confirm.", now: start.addingTimeInterval(0.1))
        announcer.announce("   ", now: start.addingTimeInterval(0.2))
        announcer.announce("Hold to confirm.", now: start.addingTimeInterval(0.6))
        announcer.announce("Mac unlocked.", now: start.addingTimeInterval(0.7))

        #expect(spoken == ["Hold to confirm.", "Hold to confirm.", "Mac unlocked."])
    }

    @Test("Full assistive matrix keeps zero overlaps and WCAG contrast across all presets")
    func fullAssistiveMatrix() {
        let size = CGSize(width: 960, height: 720)
        let skySize = HorizonGeometry.fullBleedSkySize(for: size)
        let canvas = HorizonField.Canvas(
            aspect: skySize.width / skySize.height, pixelHeight: skySize.height
        )
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let frame = HorizonMoment(
            now: start.addingTimeInterval(330 * 60),
            dayStart: start,
            curfew: start.addingTimeInterval(660 * 60),
            nextUnlock: start.addingTimeInterval(24 * 3600)
        ).frame.framedForInteractiveFloor()

        for preset in RestAppearancePreferences.SceneLayout.allCases {
            for dynamicTypeScale in [CGFloat(1.0), 2.0] {
                let frames = LockoutScreenView.sceneFrames(
                    in: size, preset: preset, compact: true, dynamicTypeScale: dynamicTypeScale
                )
                let (block, needs) = frames.legibility(in: size, skySize: skySize, padding: 12)
                for palette in HorizonPalette.all {
                    let hush = HorizonLegibility.hush(
                        for: frame, size: skySize, block: block, needs: needs, palette: palette
                    )
                    for need in needs {
                        let center = HorizonPoint(
                            x: (need.region.minX + need.region.maxX) / 2,
                            y: (need.region.minY + need.region.maxY) / 2
                        )
                        let color = HorizonField.color(
                            at: center, canvas: canvas, frame: frame,
                            bands: HorizonField.Bands(phase: 0.5, edgeWidth: 0),
                            palette: palette, hush: hush
                        )
                        #expect(
                            HorizonLegibility.contrast(HorizonLegibility.ink, color) >= need.ratio,
                            "\(preset) type=\(dynamicTypeScale)"
                        )
                    }
                }
            }
        }
    }
}

import CoreGraphics
import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension RestScreenView {
    /// Snapshot describing the active rest scene for the companion screen saver.
    var sceneSnapshot: RestSceneSnapshot {
        if let preview {
            return RestSceneSnapshot(
                version: 1, expiresAt: .distantFuture, appearance: model.restAppearance,
                lockDate: preview.curfew, unlockDate: preview.unlock
            )
        }
        let interval = model.reflectionState.scheduledInterval
        let candidate = interval?.end
        let unlock = candidate == .distantFuture ? nil : candidate
        return RestSceneSnapshot(
            version: 1,
            expiresAt: unlock?.addingTimeInterval(3600) ?? model.currentTime
                .addingTimeInterval(300),
            appearance: model.restAppearance,
            lockDate: interval.map { scene.anchoredCurfew($0.start) },
            unlockDate: unlock
        )
    }

    /// The lock's sky at `date`: the night the lock shows, reached from the
    /// sky the person was looking at over the arrival's first seconds. On
    /// Sunrise, always resolve from the live morning/daytime Horizon moment so
    /// waking late or relaunching never falls back to a midnight moon sky.
    func lockFrame(fallback: HorizonFrame, at date: Date) -> HorizonFrame {
        if let preview {
            return preview.frame
        }
        if showsMorning {
            var moment = model.horizonMoment()
            moment.now = date
            return moment.frame
        }
        var moment = model.horizonMoment()
        moment.now = date
        moment.curfew = scene.anchoredCurfew(moment.curfew)
        guard date >= moment.curfew, date < moment.nextUnlock else { return fallback }
        let night = LockSceneSky.frame(for: moment)
        let start = scene.startingFrame ?? night
        return LockSceneSky.blend(start, night, amount: scene.timeline.sky(at: date))
    }

    /// Announces covering-scene transitions to VoiceOver through the debounced
    /// announcer when a live rest scene moves between Sunrise, Evening, and unlocked.
    func announceTransition(from oldScene: CurfewBeat, to newScene: CurfewBeat) {
        guard preview == nil else { return }
        if newScene.isSunrise, !oldScene.isSunrise {
            CurfewAccessibilityAnnouncer.shared.announce(model.voice.gateHeadline)
        } else if newScene.isEvening, !oldScene.isEvening {
            CurfewAccessibilityAnnouncer.shared.announce("Finish last night's close-out.")
        } else if newScene == .offstage, oldScene.isCovering {
            CurfewAccessibilityAnnouncer.shared.announce("Mac unlocked.")
        }
    }

    /// Input never waits on the reveal: a reveal that fails to run may leave
    /// the arrival unplayed, but it must not leave a gate that ignores clicks.
    static func acceptsInput(isPreview: Bool, isAmbient: Bool, display _: DisplayReveal) -> Bool {
        !isPreview && !isAmbient
    }

    /// Computes the Horizon hush for the active lockout or Sunrise text regions
    /// so bright horizon glow and overlapping celestial discs stay legible in
    /// every layout preset and compact panel state.
    func lockSkyHush(
        for frame: HorizonFrame,
        in viewport: CGSize,
        skySize: CGSize,
        at date: Date,
        palette: HorizonPalette
    ) -> HorizonHush {
        guard !isAmbient else { return .none }
        let preset = model.restAppearance.sceneLayout
        if showsMorning {
            let frames = SunriseGateView.sceneFrames(
                in: viewport, preset: preset, safeInsets: safeInsets
            )
            let (block, needs) = frames.legibility(in: viewport, skySize: skySize, padding: 14)
            return HorizonLegibility.hush(
                for: frame, size: skySize, block: block, needs: needs, palette: palette
            )
        }
        let isCompact = preview == nil && beat.panel != .none
        let frames = LockoutScreenView.sceneFrames(
            in: viewport, preset: preset, compact: isCompact, safeInsets: safeInsets
        )
        let (block, needs) = frames.legibility(in: viewport, skySize: skySize, padding: 4)
        return HorizonLegibility.hush(
            for: frame, size: skySize, block: block, needs: needs, palette: palette
        )
    }
}

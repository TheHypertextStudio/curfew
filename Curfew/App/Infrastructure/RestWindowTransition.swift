import AppKit
import QuartzCore

/// Display-local geometry describing the open `Today` main window that a
/// covering Lockout or Sunrise window morphs from or into.
struct RestWindowMorphTarget: Equatable, Sendable {
    var displayID: CGDirectDisplayID
    var localRect: NSRect
    var cornerRadius: CGFloat = 16
}

/// Snapshot of the main workspace window's eligibility for a morph transition.
struct RestWindowCandidate: Equatable, Sendable {
    var frame: NSRect?
    var isVisible: Bool
    var isMiniaturized: Bool
    var isOnActiveSpace: Bool
    var isShowingToday: Bool
    var reduceMotion: Bool
}

/// GPU-composited mask transition between Curfew's open `Today` main window
/// and the full-screen covering window. Uses `CAShapeLayer` masking rather
/// than `NSWindow.setFrame` so SwiftUI never relayouts mid-animation.
@MainActor
enum RestWindowTransition {
    static let arriveDuration: TimeInterval = 0.38
    static let maxLeaveDuration: TimeInterval = 0.42

    /// Returns the morph target for `candidate` if and only if it is visible,
    /// unminimized, on the active Space, showing `Today`, Reduce Motion is off,
    /// and its frame overlaps a connected display.
    static func resolveTarget(
        _ candidate: RestWindowCandidate,
        displays: [RestDisplay],
        cornerRadius: CGFloat = 16
    ) -> RestWindowMorphTarget? {
        guard !candidate.reduceMotion,
              candidate.isVisible,
              !candidate.isMiniaturized,
              candidate.isOnActiveSpace,
              candidate.isShowingToday,
              let mainWindowFrame = candidate.frame,
              !mainWindowFrame.isEmpty,
              let display = bestDisplay(for: mainWindowFrame, in: displays) else {
            return nil
        }
        let intersection = mainWindowFrame.intersection(display.frame)
        guard !intersection.isNull, !intersection.isEmpty else { return nil }
        let localRect = NSRect(
            x: intersection.origin.x - display.frame.origin.x,
            y: intersection.origin.y - display.frame.origin.y,
            width: intersection.width,
            height: intersection.height
        )
        return RestWindowMorphTarget(
            displayID: display.id,
            localRect: localRect,
            cornerRadius: cornerRadius
        )
    }

    /// Shrinks and crossfades the departing covering window down into
    /// `target.localRect`, then restores opaque window state and invokes
    /// `completion`.
    static func animateLeave(
        _ window: NSWindow,
        to target: RestWindowMorphTarget,
        duration: TimeInterval,
        completion: @escaping @MainActor () -> Void
    ) {
        guard let layer = ensuredLayer(for: window), !layer.bounds.isEmpty else {
            RestWindowStore.animateAlpha(window, duration: duration, completion: completion)
            return
        }
        let fullBounds = layer.bounds
        let morphDuration = max(0.18, min(duration, maxLeaveDuration))
        let startPath = roundedPath(fullBounds, radius: 0)
        let endPath = roundedPath(target.localRect, radius: target.cornerRadius)
        window.isOpaque = false
        window.backgroundColor = .clear

        let mask = makeMask(bounds: fullBounds, path: endPath)
        layer.mask = mask

        let pathAnimation = makePathAnimation(
            from: startPath, to: endPath, duration: morphDuration
        )
        let opacityAnimation = CAKeyframeAnimation(keyPath: "opacity")
        opacityAnimation.values = [1.0, 1.0, 0.0]
        opacityAnimation.keyTimes = [0.0, 0.58, 1.0]
        opacityAnimation.duration = morphDuration
        opacityAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            Task { @MainActor in
                layer.mask = nil
                layer.opacity = 1
                window.isOpaque = true
                window.backgroundColor = .black
                completion()
            }
        }
        mask.add(pathAnimation, forKey: "rest-window-morph-leave-path")
        layer.opacity = 0
        layer.add(opacityAnimation, forKey: "rest-window-morph-leave-opacity")
        CATransaction.commit()
    }

    /// Expands a freshly created covering window outward from
    /// `target.localRect` to fill its display, then restores opaque `.black`.
    static func animateArrive(
        _ window: NSWindow,
        from target: RestWindowMorphTarget,
        duration: TimeInterval = arriveDuration
    ) {
        guard let layer = ensuredLayer(for: window), !layer.bounds.isEmpty else { return }
        let fullBounds = layer.bounds
        let startPath = roundedPath(target.localRect, radius: target.cornerRadius)
        let endPath = roundedPath(fullBounds, radius: 0)
        window.isOpaque = false
        window.backgroundColor = .clear

        let mask = makeMask(bounds: fullBounds, path: endPath)
        layer.mask = mask
        let pathAnimation = makePathAnimation(
            from: startPath, to: endPath, duration: max(0.18, duration)
        )

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            Task { @MainActor in
                layer.mask = nil
                window.isOpaque = true
                window.backgroundColor = .black
            }
        }
        mask.add(pathAnimation, forKey: "rest-window-morph-arrive-path")
        CATransaction.commit()
    }

    /// Locates Curfew's open main workspace window and resolves its morph
    /// target on the connected displays.
    static func liveMainWindowTarget(
        isShowingToday: Bool,
        reduceMotion: Bool,
        displays: [RestDisplay]
    ) -> RestWindowMorphTarget? {
        guard let window = NSApp.windows.first(where: {
            ($0.identifier?.rawValue.hasPrefix(MainWorkspaceSection.windowID) ?? false)
                && !($0 is NSPanel)
        }) else {
            return nil
        }
        return resolveTarget(
            RestWindowCandidate(
                frame: window.frame,
                isVisible: window.isVisible,
                isMiniaturized: window.isMiniaturized,
                isOnActiveSpace: window.isOnActiveSpace,
                isShowingToday: isShowingToday,
                reduceMotion: reduceMotion
            ),
            displays: displays
        )
    }

    private static func bestDisplay(
        for frame: NSRect, in displays: [RestDisplay]
    ) -> RestDisplay? {
        displays
            .compactMap { display -> (RestDisplay, CGFloat)? in
                let area = frame.intersection(display.frame)
                let score: CGFloat = area.isNull ? 0 : area.width * area.height
                return score > 0 ? (display, score) : nil
            }
            .max { lhs, rhs in lhs.1 < rhs.1 }?
            .0
    }

    private static func ensuredLayer(for window: NSWindow) -> CALayer? {
        guard let contentView = window.contentView else { return nil }
        contentView.wantsLayer = true
        return contentView.layer
    }

    private static func roundedPath(_ rect: NSRect, radius: CGFloat) -> CGPath {
        CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private static func makeMask(bounds: NSRect, path: CGPath) -> CAShapeLayer {
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = path
        return mask
    }

    private static func makePathAnimation(
        from startPath: CGPath, to endPath: CGPath, duration: TimeInterval
    ) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = startPath
        animation.toValue = endPath
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        return animation
    }
}

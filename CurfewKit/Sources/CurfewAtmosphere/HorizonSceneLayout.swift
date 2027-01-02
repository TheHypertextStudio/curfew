import CoreGraphics
import CurfewKit
import Foundation

/// Measured or intrinsic dimensions of each semantic slot a Horizon scene places.
/// Unused slots pass `.zero` so the constraint solver compacts around only what
/// is visible on screen.
public struct HorizonSceneSlots: Equatable, Sendable {
    public var hero: CGSize
    public var supporting: CGSize
    public var actions: CGSize
    public var oneThing: CGSize
    public var panel: CGSize
    public var footer: CGSize

    public init(
        hero: CGSize = .zero,
        supporting: CGSize = .zero,
        actions: CGSize = .zero,
        oneThing: CGSize = .zero,
        panel: CGSize = .zero,
        footer: CGSize = .zero
    ) {
        self.hero = hero
        self.supporting = supporting
        self.actions = actions
        self.oneThing = oneThing
        self.panel = panel
        self.footer = footer
    }
}

/// Resolved non-overlapping frames for every slot in a Horizon scene, plus the
/// unit-frame legibility regions derived straight from those exact frames so
/// ``HorizonLegibility`` protects the real rendered pixels.
public struct HorizonSceneFrames: Equatable, Sendable {
    public enum Slot: String, CaseIterable, Sendable {
        case hero, supporting, actions, oneThing, panel, footer
    }

    public var preset: RestAppearancePreferences.SceneLayout
    public var effectivePreset: RestAppearancePreferences.SceneLayout
    public var contentRect: CGRect
    public var hero: CGRect
    public var supporting: CGRect
    public var actions: CGRect
    public var oneThing: CGRect
    public var panel: CGRect
    public var footer: CGRect

    public var visibleFrames: [(Slot, CGRect)] {
        [
            (.hero, hero), (.supporting, supporting), (.actions, actions),
            (.oneThing, oneThing), (.panel, panel), (.footer, footer)
        ].filter { $0.1.width > 0.5 && $0.1.height > 0.5 }
    }

    /// Exports unbacked sky-text slots (`.hero`, `.supporting`, `.oneThing`)
    /// into ``HorizonLegibility/Need`` entries inside `skySize`. Glass-backed
    /// slots (`.actions`, `.panel`, `.footer`) guarantee their own contrast
    /// and are excluded so they never stretch the hush dome over the moon.
    public func legibility(
        in viewport: CGSize, skySize: CGSize? = nil, padding: CGFloat = 12
    ) -> (block: HorizonUnitRegion, needs: [HorizonLegibility.Need]) {
        let sky = skySize ?? HorizonGeometry.fullBleedSkySize(for: viewport)
        let skyWidth = max(Double(sky.width), 1)
        let skyHeight = max(Double(sky.height), 1)
        let skyTextSlots: Set<Slot> = [.hero, .supporting, .oneThing]
        let needs = visibleFrames.compactMap { slot, rect -> HorizonLegibility.Need? in
            guard skyTextSlots.contains(slot) else { return nil }
            let padded = rect.insetBy(dx: -padding, dy: -padding)
            let region = HorizonUnitRegion(
                minX: min(max(Double(padded.minX) / skyWidth, 0), 1),
                maxX: min(max(Double(padded.maxX) / skyWidth, 0), 1),
                minY: min(max(1 - Double(padded.maxY) / skyHeight, HorizonGeometry.horizon), 1),
                maxY: min(max(1 - Double(padded.minY) / skyHeight, HorizonGeometry.horizon), 1)
            )
            let ratio = (slot == .hero)
                ? HorizonLegibility.largeTextRatio
                : HorizonLegibility.textRatio
            return HorizonLegibility.Need(region: region, ratio: ratio)
        }
        guard !needs.isEmpty else {
            return (HorizonUnitRegion(minX: 0.5, maxX: 0.5, minY: 0.5, maxY: 0.5), [])
        }
        let block = HorizonUnitRegion(
            minX: needs.map(\.region.minX).min() ?? 0,
            maxX: needs.map(\.region.maxX).max() ?? 1,
            minY: needs.map(\.region.minY).min() ?? HorizonGeometry.horizon,
            maxY: needs.map(\.region.maxY).max() ?? 1
        )
        return (block, needs)
    }
}

/// Pure constraint-based layout solver shared by Today, Lockout, and Sunrise.
public enum HorizonSceneLayout {
    public struct Insets: Equatable, Sendable {
        public var top: CGFloat
        public var leading: CGFloat
        public var bottom: CGFloat
        public var trailing: CGFloat

        public init(
            top: CGFloat = 0, leading: CGFloat = 0,
            bottom: CGFloat = 0, trailing: CGFloat = 0
        ) {
            self.top = top
            self.leading = leading
            self.bottom = bottom
            self.trailing = trailing
        }

        public static let zero = Insets()
    }

    public struct Constraints: Equatable, Sendable {
        public var viewport: CGSize
        public var safeInsets: Insets
        public var dynamicTypeScale: CGFloat
        public var preset: RestAppearancePreferences.SceneLayout
        public var displayGap: CGFloat?
        public var slots: HorizonSceneSlots

        public init(
            viewport: CGSize,
            safeInsets: Insets = .zero,
            dynamicTypeScale: CGFloat = 1.0,
            preset: RestAppearancePreferences.SceneLayout = .centered,
            displayGap: CGFloat? = nil,
            slots: HorizonSceneSlots
        ) {
            self.viewport = viewport
            self.safeInsets = safeInsets
            self.dynamicTypeScale = dynamicTypeScale
            self.preset = preset
            self.displayGap = displayGap
            self.slots = slots
        }
    }

    /// The space kept clear inside the safe insets on every side.
    public static func baseMargin(for viewport: CGSize) -> CGFloat {
        max(24, min(viewport.width, viewport.height) * 0.055)
    }

    /// Resolves a non-overlapping layout for `constraints`.
    public static func solve(_ constraints: Constraints) -> HorizonSceneFrames {
        let width = max(constraints.viewport.width, 1)
        let height = max(constraints.viewport.height, 1)
        let baseMargin = Self.baseMargin(for: CGSize(width: width, height: height))
        let horiz = constraints.safeInsets.leading + constraints.safeInsets
            .trailing + baseMargin * 2
        let vert = constraints.safeInsets.top + constraints.safeInsets.bottom + baseMargin * 2
        let content = CGRect(
            x: constraints.safeInsets.leading + baseMargin,
            y: constraints.safeInsets.top + baseMargin,
            width: max(width - horiz, 1),
            height: max(height - vert, 1)
        )
        let effective = resolvedPreset(
            constraints.preset, contentWidth: content.width,
            dynamicTypeScale: constraints.dynamicTypeScale
        )
        let gap = max(12, min(28, content.height * 0.032))
        let displayGap = constraints.displayGap ?? min(16, gap * 0.55)
        let clamped = clampedSlots(constraints.slots, maxWidth: content.width)
        var frames = switch effective {
        case .centered:
            solveCentered(
                in: content, slots: clamped, gap: gap,
                displayGap: displayGap, requested: constraints.preset
            )
        case .editorialLeft:
            solveEditorialLeft(in: content, slots: clamped, gap: gap, displayGap: displayGap)
        case .cornerAnchor:
            solveCornerAnchor(in: content, slots: clamped, gap: gap, displayGap: displayGap)
        case .quietSplit:
            solveQuietSplit(in: content, slots: clamped, gap: gap, displayGap: displayGap)
        }
        enforceVerticalBounds(&frames, in: content)
        return frames
    }

    static func resolvedPreset(
        _ requested: RestAppearancePreferences.SceneLayout,
        contentWidth: CGFloat,
        dynamicTypeScale: CGFloat
    ) -> RestAppearancePreferences.SceneLayout {
        if requested == .quietSplit || requested == .cornerAnchor,
           contentWidth < 680 || dynamicTypeScale >= 1.5 {
            return .centered
        }
        if requested == .editorialLeft, contentWidth < 520 {
            return .centered
        }
        return requested
    }

    private static func clampedSlots(
        _ slots: HorizonSceneSlots, maxWidth: CGFloat
    ) -> HorizonSceneSlots {
        func clamp(_ size: CGSize) -> CGSize {
            CGSize(width: min(max(size.width, 0), maxWidth), height: max(size.height, 0))
        }
        return HorizonSceneSlots(
            hero: clamp(slots.hero), supporting: clamp(slots.supporting),
            actions: clamp(slots.actions), oneThing: clamp(slots.oneThing),
            panel: clamp(slots.panel), footer: clamp(slots.footer)
        )
    }

    private static func enforceVerticalBounds(
        _ frames: inout HorizonSceneFrames, in content: CGRect
    ) {
        let hasOverlap = framesOverlap(frames.visibleFrames)
        let outOfBounds = frames.visibleFrames.contains { _, rect in
            rect.minY < content.minY - 0.5 || rect.maxY > content.maxY + 0.5
        }
        guard hasOverlap || outOfBounds else { return }
        let ordered = frames.visibleFrames
        guard !ordered.isEmpty else { return }
        let minGap: CGFloat = 8
        let totalHeight = ordered.map(\.1.height).reduce(0, +)
        let available = max(content.height - CGFloat(max(0, ordered.count - 1)) * minGap, 1)
        let scale = min(1, max(0.45, available / max(totalHeight, 1)))
        let totalScaled = totalHeight * scale + CGFloat(max(0, ordered.count - 1)) * minGap
        var cursorY = content.minY + max(0, (content.height - totalScaled) * 0.44)
        for (slot, rect) in ordered {
            let scaledHeight = rect.height * scale
            let next = CGRect(
                x: content.midX - rect.width / 2, y: cursorY,
                width: rect.width, height: scaledHeight
            )
            assign(next, to: slot, in: &frames)
            cursorY = next.maxY + minGap
        }
        frames.effectivePreset = .centered
    }

    private static func framesOverlap(_ items: [(HorizonSceneFrames.Slot, CGRect)]) -> Bool {
        for first in 0 ..< items.count {
            for second in (first + 1) ..< items.count
                where items[first].1.intersects(items[second].1) {
                return true
            }
        }
        return false
    }
}

import CoreGraphics
import CurfewKit
import Foundation

/// Layout preset solvers for ``HorizonSceneLayout``.
extension HorizonSceneLayout {
    static func solveCentered(
        in content: CGRect, slots: HorizonSceneSlots, gap: CGFloat,
        requested: RestAppearancePreferences.SceneLayout
    ) -> HorizonSceneFrames {
        let display: [(HorizonSceneFrames.Slot, CGSize)] = [
            (.hero, slots.hero), (.supporting, slots.supporting)
        ].filter { $0.1.width > 0 && $0.1.height > 0 }
        let interactive: [(HorizonSceneFrames.Slot, CGSize)] = [
            (.actions, slots.actions), (.oneThing, slots.oneThing),
            (.panel, slots.panel), (.footer, slots.footer)
        ].filter { $0.1.width > 0 && $0.1.height > 0 }
        var frames = emptyFrames(requested, content: content)
        frames.effectivePreset = .centered
        var interactiveCursorY = content.maxY
        for (slot, size) in interactive.reversed() {
            let originY = interactiveCursorY - size.height
            let rect = CGRect(
                x: content.midX - size.width / 2, y: originY,
                width: size.width, height: size.height
            )
            assign(rect, to: slot, in: &frames)
            interactiveCursorY = rect.minY - gap
        }
        let skyBottom = interactive.isEmpty ? content.maxY : interactiveCursorY
        let displayHeight = display.map(\.1.height).reduce(0, +)
            + CGFloat(max(0, display.count - 1)) * gap
        let availableSky = max(skyBottom - content.minY - displayHeight, 0)
        var displayY = content.minY + availableSky * 0.45
        for (slot, size) in display {
            let rect = CGRect(
                x: content.midX - size.width / 2, y: displayY,
                width: size.width, height: size.height
            )
            assign(rect, to: slot, in: &frames)
            displayY = rect.maxY + gap
        }
        return frames
    }

    static func solveEditorialLeft(
        in content: CGRect, slots: HorizonSceneSlots, gap: CGFloat
    ) -> HorizonSceneFrames {
        let leftMax = content.width * 0.68
        let display: [(HorizonSceneFrames.Slot, CGSize)] = [
            (.hero, slots.hero), (.supporting, slots.supporting)
        ].filter { $0.1.width > 0 && $0.1.height > 0 }
        let interactive: [(HorizonSceneFrames.Slot, CGSize)] = [
            (.actions, slots.actions), (.oneThing, slots.oneThing),
            (.panel, slots.panel), (.footer, slots.footer)
        ].filter { $0.1.width > 0 && $0.1.height > 0 }
        var frames = emptyFrames(.editorialLeft, content: content)
        var interactiveCursorY = content.maxY
        for (slot, size) in interactive.reversed() {
            let width = min(size.width, leftMax)
            let rect = CGRect(
                x: content.minX, y: interactiveCursorY - size.height,
                width: width, height: size.height
            )
            assign(rect, to: slot, in: &frames)
            interactiveCursorY = rect.minY - gap
        }
        let skyBottom = interactive.isEmpty ? content.maxY : interactiveCursorY
        let displayHeight = display.map(\.1.height).reduce(0, +)
            + CGFloat(max(0, display.count - 1)) * gap
        let openSky = max(skyBottom - content.minY - displayHeight, 0)
        var displayY = content.minY + openSky * 0.28
        for (slot, size) in display {
            let width = min(size.width, leftMax)
            let rect = CGRect(x: content.minX, y: displayY, width: width, height: size.height)
            assign(rect, to: slot, in: &frames)
            displayY = rect.maxY + gap
        }
        return frames
    }

    static func solveCornerAnchor(
        in content: CGRect, slots: HorizonSceneSlots, gap: CGFloat
    ) -> HorizonSceneFrames {
        var frames = emptyFrames(.cornerAnchor, content: content)
        _ = placeCornerHeader(in: content, slots: slots, gap: gap, frames: &frames)
        let bottomRowHeight = max(slots.oneThing.height, slots.actions.height, slots.footer.height)
        let bottomY = content.maxY - bottomRowHeight
        placeCornerFooter(
            in: content, slots: slots, bottomY: bottomY,
            rowHeight: bottomRowHeight, frames: &frames
        )
        if slots.panel.width > 0 {
            let panelX = slots.panel.width <= content.width * 0.78
                ? content.maxX - slots.panel.width
                : content.midX - slots.panel.width / 2
            frames.panel = CGRect(
                x: panelX,
                y: content.maxY - slots.panel.height,
                width: slots.panel.width,
                height: slots.panel.height
            )
        }
        return frames
    }

    static func solveQuietSplit(
        in content: CGRect, slots: HorizonSceneSlots, gap: CGFloat
    ) -> HorizonSceneFrames {
        let columnGap = max(gap * 1.5, 32)
        let leftWidth = content.width * 0.44
        let rightWidth = max(content.width - leftWidth - columnGap, 240)
        var frames = emptyFrames(.quietSplit, content: content)
        let leftItems: [(HorizonSceneFrames.Slot, CGSize)] = [
            (.hero, slots.hero), (.supporting, slots.supporting)
        ].filter { $0.1.width > 0 && $0.1.height > 0 }
        let leftHeight = leftItems.map(\.1.height).reduce(0, +)
            + CGFloat(max(0, leftItems.count - 1)) * gap
        var leftY = content.minY + max(content.height - leftHeight, 0) * 0.30
        for (slot, size) in leftItems {
            let rect = CGRect(
                x: content.minX, y: leftY,
                width: min(size.width, leftWidth), height: size.height
            )
            assign(rect, to: slot, in: &frames)
            leftY = rect.maxY + gap
        }
        let rightItems: [(HorizonSceneFrames.Slot, CGSize)] = [
            (.oneThing, slots.oneThing), (.panel, slots.panel),
            (.actions, slots.actions), (.footer, slots.footer)
        ].filter { $0.1.width > 0 && $0.1.height > 0 }
        let rightOriginX = content.maxX - rightWidth
        var rightCursorY = content.maxY
        for (slot, size) in rightItems.reversed() {
            let width = min(size.width, rightWidth)
            let rect = CGRect(
                x: rightOriginX + (rightWidth - width) / 2,
                y: rightCursorY - size.height,
                width: width, height: size.height
            )
            assign(rect, to: slot, in: &frames)
            rightCursorY = rect.minY - gap
        }
        return frames
    }

    private static func placeCornerHeader(
        in content: CGRect, slots: HorizonSceneSlots, gap: CGFloat,
        frames: inout HorizonSceneFrames
    ) -> CGFloat {
        var topY = content.minY
        if slots.hero.height > 0 {
            frames.hero = CGRect(
                x: content.minX, y: topY, width: slots.hero.width, height: slots.hero.height
            )
            topY = frames.hero.maxY + gap * 0.5
        }
        if slots.supporting.height > 0 {
            frames.supporting = CGRect(
                x: content.minX, y: topY,
                width: slots.supporting.width, height: slots.supporting.height
            )
            topY = frames.supporting.maxY + gap
        }
        return topY
    }

    private static func placeCornerFooter(
        in content: CGRect, slots: HorizonSceneSlots, bottomY: CGFloat, rowHeight: CGFloat,
        frames: inout HorizonSceneFrames
    ) {
        if slots.oneThing.width > 0 {
            frames.oneThing = CGRect(
                x: content.minX,
                y: bottomY + (rowHeight - slots.oneThing.height) / 2,
                width: min(slots.oneThing.width, content.width * 0.58),
                height: slots.oneThing.height
            )
        }
        let trailingSize = slots.actions.width > 0 ? slots.actions : slots.footer
        guard trailingSize.width > 0 else { return }
        let maxTrailing = slots.oneThing.width > 0 ? content.width * 0.38 : content.width
        let width = min(trailingSize.width, maxTrailing)
        let rect = CGRect(
            x: content.maxX - width,
            y: bottomY + (rowHeight - trailingSize.height) / 2,
            width: width, height: trailingSize.height
        )
        if slots.actions.width > 0 {
            frames.actions = rect
        } else {
            frames.footer = rect
        }
    }

    static func emptyFrames(
        _ preset: RestAppearancePreferences.SceneLayout, content: CGRect
    ) -> HorizonSceneFrames {
        HorizonSceneFrames(
            preset: preset, effectivePreset: preset, contentRect: content,
            hero: .zero, supporting: .zero, actions: .zero,
            oneThing: .zero, panel: .zero, footer: .zero
        )
    }

    static func assign(
        _ rect: CGRect, to slot: HorizonSceneFrames.Slot, in frames: inout HorizonSceneFrames
    ) {
        switch slot {
        case .hero: frames.hero = rect
        case .supporting: frames.supporting = rect
        case .actions: frames.actions = rect
        case .oneThing: frames.oneThing = rect
        case .panel: frames.panel = rect
        case .footer: frames.footer = rect
        }
    }
}

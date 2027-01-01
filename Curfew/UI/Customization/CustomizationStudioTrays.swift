import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Shared translucent option card used inside customization trays. Deliberately
/// uses subtle flat fills rather than nested `.glassEffect()` so Liquid Glass
/// stays strictly one floating layer above the sky.
struct StudioTrayCard<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var content: Content

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: HorizonOpticalMetrics.concentricRadius(outer: 22, inset: 10),
            style: .continuous
        )
        Button(action: action) {
            content
                .padding(.horizontal, CurfewSpacing.medium)
                .padding(.vertical, CurfewSpacing.small + 2)
                .background(
                    SundownPalette.warmWhite.opacity(
                        isSelected ? 0.18 : (isHovered ? 0.12 : 0.06)
                    ),
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(
                        SundownPalette.warmWhite.opacity(
                            isSelected ? 0.85 : (isHovered ? 0.30 : 0.14)
                        ),
                        lineWidth: isSelected ? 1.5 : 0.75
                    )
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isSelected
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isHovered
        )
        .onHover { isHovered = $0 }
    }
}

/// Sky palette, backdrop mode, and motion controls inside the Sky tray.
struct CustomizationSkyTray: View {
    @Environment(CurfewAppModel.self) private var model
    let scene: CustomizationScene
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void
    let onChooseImage: () -> Void
    let onRemoveImage: () -> Void
    let onSwitchScene: (CustomizationScene) -> Void

    var body: some View {
        HStack(spacing: CurfewSpacing.medium) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: CurfewSpacing.small) {
                    ForEach(RestAppearancePreferences.Palette.allCases, id: \.self) { palette in
                        paletteCard(palette)
                    }
                }
            }
            .frame(maxWidth: 460)
            Divider()
                .frame(height: 44)
                .overlay(SundownPalette.warmWhite.opacity(0.16))
            backdropControls
        }
    }

    private func paletteCard(_ palette: RestAppearancePreferences.Palette) -> some View {
        StudioTrayCard(isSelected: model.restAppearance.palette == palette) {
            onUpdate { $0.palette = palette }
            if model.restAppearance.background != .atmosphere,
               scene == .lock || scene == .screenSaver {
                onSwitchScene(.today)
            }
            CurfewAccessibilityAnnouncer.shared.announce(
                "\(RestAppearanceCopy.paletteName(palette)) sky"
            )
        } content: {
            VStack(spacing: 5) {
                RestPaletteSwatch(palette: palette)
                Text(RestAppearanceCopy.paletteName(palette))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SundownPalette.warmWhite)
            }
        }
        .accessibilityLabel("\(RestAppearanceCopy.paletteName(palette)) sky")
        .accessibilityAddTraits(
            model.restAppearance.palette == palette ? [.isButton, .isSelected] : .isButton
        )
    }

    private var backdropControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                backdropChip(.atmosphere, label: "Sky")
                backdropChip(.solid, label: "Color")
                backdropChip(.image, label: "Photo")
            }
            HStack(spacing: CurfewSpacing.small) {
                if model.restAppearance.background == .solid {
                    ColorPicker("Color", selection: solidColor, supportsOpacity: false)
                        .labelsHidden()
                }
                if model.restAppearance.background == .image,
                   model.restAppearance.ownedImageFilename != nil {
                    Button("Change…", action: onChooseImage)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SundownPalette.warmWhite)
                    Button("Remove", role: .destructive, action: onRemoveImage)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(SundownPalette.supportingText)
                    Text("Drag to frame")
                        .font(.system(size: 11))
                        .foregroundStyle(SundownPalette.supportingText)
                }
                Toggle("Still sky", isOn: Binding(
                    get: { model.restAppearance.staticBackground },
                    set: { value in onUpdate { $0.staticBackground = value } }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.88))
            }
        }
    }

    @Namespace private var backdropPill
    @Namespace private var positionPill

    private func backdropChip(
        _ choice: RestAppearancePreferences.Background, label: String
    ) -> some View {
        let selected = model.restAppearance.background == choice
        return Button {
            if choice == .image, model.restAppearance.ownedImageFilename == nil {
                onChooseImage()
                return
            }
            onUpdate { $0.background = choice }
            if choice != .atmosphere {
                onSwitchScene(.lock)
            }
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    SundownPalette.warmWhite.opacity(selected ? 1.0 : 0.72)
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background {
                    if selected {
                        Capsule()
                            .fill(SundownPalette.warmWhite.opacity(0.28))
                            .overlay {
                                Capsule().strokeBorder(
                                    SundownPalette.warmWhite.opacity(0.55), lineWidth: 0.75
                                )
                            }
                            .matchedGeometryEffect(id: "backdrop-pill", in: backdropPill)
                    } else {
                        Capsule().fill(SundownPalette.warmWhite.opacity(0.06))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private var solidColor: Binding<Color> {
        Binding(
            get: {
                let value = model.restAppearance
                return AtmospherePalette.solidBackground(
                    red: value.solidRed, green: value.solidGreen, blue: value.solidBlue
                )
            },
            set: { color in
                guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                onUpdate {
                    $0.solidRed = Double(srgb.redComponent)
                    $0.solidGreen = Double(srgb.greenComponent)
                    $0.solidBlue = Double(srgb.blueComponent)
                }
            }
        )
    }
}

/// Schematic wireframe cards for the four `SceneLayout` presets plus the
/// resting unlock-time toggle and screen-saver clock position.
struct CustomizationLayoutTray: View {
    @Environment(CurfewAppModel.self) private var model
    let scene: CustomizationScene
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void
    let onSwitchScene: (CustomizationScene) -> Void

    var body: some View {
        HStack(spacing: CurfewSpacing.medium) {
            ForEach(RestAppearancePreferences.SceneLayout.allCases, id: \.self) { layout in
                let selected = model.restAppearance.sceneLayout == layout
                StudioTrayCard(isSelected: selected) {
                    onUpdate { $0.sceneLayout = layout }
                    CurfewAccessibilityAnnouncer.shared.announce(
                        "\(RestAppearanceCopy.layoutName(layout)) layout"
                    )
                } content: {
                    VStack(spacing: 5) {
                        LayoutWireframe(preset: layout)
                        Text(RestAppearanceCopy.layoutName(layout))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(SundownPalette.warmWhite)
                    }
                }
                .accessibilityLabel("\(RestAppearanceCopy.layoutName(layout)) layout")
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
            Divider()
                .frame(height: 44)
                .overlay(SundownPalette.warmWhite.opacity(0.16))
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Unlock time", isOn: Binding(
                    get: { model.restAppearance.showsUnlockTimeAtRest },
                    set: { value in
                        onUpdate { $0.showsUnlockTimeAtRest = value }
                        if scene != .lock {
                            onSwitchScene(.lock)
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SundownPalette.warmWhite)
                if scene == .screenSaver {
                    HStack(spacing: 4) {
                        ForEach(
                            RestAppearancePreferences.ClockPosition.allCases,
                            id: \.self
                        ) { pos in
                            positionChip(pos)
                        }
                    }
                } else {
                    Text("Shows at rest on Lock")
                        .font(.system(size: 11))
                        .foregroundStyle(SundownPalette.supportingText)
                }
            }
        }
    }

    @Namespace private var posPill

    private func positionChip(_ position: RestAppearancePreferences.ClockPosition) -> some View {
        let selected = model.restAppearance.clockPosition == position
        return Button {
            onUpdate { $0.clockPosition = position }
        } label: {
            Text(RestAppearanceCopy.positionName(position))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite.opacity(selected ? 1 : 0.72))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background {
                    if selected {
                        Capsule()
                            .fill(SundownPalette.warmWhite.opacity(0.28))
                            .overlay {
                                Capsule().strokeBorder(
                                    SundownPalette.warmWhite.opacity(0.55), lineWidth: 0.75
                                )
                            }
                            .matchedGeometryEffect(id: "pos-pill", in: posPill)
                    } else {
                        Capsule().fill(SundownPalette.warmWhite.opacity(0.06))
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

/// Miniature vector wireframe previewing each `SceneLayout` geometry.
struct LayoutWireframe: View {
    let preset: RestAppearancePreferences.SceneLayout

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(SundownPalette.warmWhite.opacity(0.06))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(SundownPalette.warmWhite.opacity(0.18), lineWidth: 0.75)
                }
            switch preset {
            case .centered:
                VStack(spacing: 5) {
                    block(width: 26, height: 8)
                    block(width: 18, height: 3, opacity: 0.5)
                    block(width: 30, height: 5, opacity: 0.65)
                }
            case .editorialLeft:
                VStack(alignment: .leading, spacing: 5) {
                    block(width: 26, height: 8)
                    block(width: 20, height: 3, opacity: 0.5)
                    Spacer(minLength: 0)
                    block(width: 32, height: 5, opacity: 0.65)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            case .cornerAnchor:
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        block(width: 22, height: 8)
                        block(width: 14, height: 3, opacity: 0.5)
                    }
                    Spacer(minLength: 0)
                    block(width: 18, height: 5, opacity: 0.65)
                }
                .padding(6)
            case .quietSplit:
                HStack(alignment: .top) {
                    block(width: 22, height: 8)
                    Spacer(minLength: 0)
                    VStack {
                        Spacer(minLength: 0)
                        block(width: 18, height: 5, opacity: 0.65)
                    }
                }
                .padding(6)
            }
        }
        .frame(width: 74, height: 42)
        .accessibilityHidden(true)
    }

    private func block(width: CGFloat, height: CGFloat, opacity: Double = 0.9) -> some View {
        Capsule()
            .fill(SundownPalette.warmWhite.opacity(opacity))
            .frame(width: width, height: height)
    }
}

/// Clock typeface selector rendered live in each font design.
struct CustomizationTypeTray: View {
    @Environment(CurfewAppModel.self) private var model
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void

    var body: some View {
        HStack(spacing: CurfewSpacing.medium) {
            ForEach(RestAppearancePreferences.ClockStyle.allCases, id: \.self) { style in
                let selected = model.restAppearance.clockStyle == style
                StudioTrayCard(isSelected: selected) {
                    onUpdate { $0.clockStyle = style }
                    CurfewAccessibilityAnnouncer.shared.announce(
                        "\(RestAppearanceCopy.clockName(style)) clock"
                    )
                } content: {
                    VStack(spacing: 3) {
                        Text("9:41")
                            .font(.system(size: 24, weight: .semibold, design: style.fontDesign))
                            .monospacedDigit()
                            .foregroundStyle(SundownPalette.warmWhite)
                        Text(RestAppearanceCopy.clockName(style))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(SundownPalette.warmWhite.opacity(0.82))
                    }
                    .frame(width: 78)
                }
                .accessibilityLabel("\(RestAppearanceCopy.clockName(style)) clock")
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

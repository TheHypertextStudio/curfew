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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let scene: CustomizationScene
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void
    let onChooseImage: () -> Void
    let onRemoveImage: () -> Void
    let onSwitchScene: (CustomizationScene) -> Void
    @State private var lockedPalettePrompt: RestAppearancePreferences.Palette?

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
        let locked = palette.requiresPlus
            && !model.licenseGate.isPlusUnlocked
            && !model.isDemoSession
        let isPopoverPresented = Binding(
            get: { lockedPalettePrompt == palette },
            set: { if !$0, lockedPalettePrompt == palette { lockedPalettePrompt = nil } }
        )
        return StudioTrayCard(isSelected: model.restAppearance.palette == palette) {
            selectPalette(palette, locked: locked)
        } content: {
            paletteCardContent(palette, locked: locked)
        }
        .popover(isPresented: isPopoverPresented, arrowEdge: .top) {
            lockedPalettePopover(palette)
        }
        .accessibilityLabel(
            locked
                ? "\(RestAppearanceCopy.paletteName(palette)) sky, Curfew Plus"
                : "\(RestAppearanceCopy.paletteName(palette)) sky"
        )
        .accessibilityAddTraits(
            model.restAppearance.palette == palette ? [.isButton, .isSelected] : .isButton
        )
    }

    private func selectPalette(_ palette: RestAppearancePreferences.Palette, locked: Bool) {
        if locked {
            lockedPalettePrompt = palette
            return
        }
        onUpdate { $0.palette = palette }
        if model.restAppearance.background != .atmosphere,
           scene == .lock || scene == .screenSaver {
            onSwitchScene(.today)
        }
        CurfewAccessibilityAnnouncer.shared.announce(
            "\(RestAppearanceCopy.paletteName(palette)) sky"
        )
    }

    private func paletteCardContent(
        _ palette: RestAppearancePreferences.Palette,
        locked: Bool
    ) -> some View {
        VStack(spacing: 5) {
            RestPaletteSwatch(palette: palette)
                .overlay(alignment: .topTrailing) {
                    if locked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(SundownPalette.warmWhite.opacity(0.95))
                            .padding(4)
                            .background(Color.black.opacity(0.45), in: Circle())
                            .padding(4)
                            .accessibilityHidden(true)
                    }
                }
            Text(RestAppearanceCopy.paletteName(palette))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite)
        }
    }

    private func lockedPalettePopover(_ palette: RestAppearancePreferences.Palette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(RestAppearanceCopy.paletteName(palette)) sky")
                .font(CurfewTypography.bodyEmphasis(13))
            Text(
                "Unlock Kyoto, Coast, Forest, Eclipse, and Aurora skies "
                    + "and alternate desktop widget faces with Curfew Plus."
            )
            .font(CurfewTypography.body(12))
            .foregroundStyle(CurfewTheme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
            Link("Get Curfew Plus", destination: LicensePurchase.pricingURL)
                .font(CurfewTypography.bodyEmphasis(12))
                .foregroundStyle(CurfewTheme.accent)
        }
        .padding(12)
        .frame(width: 240)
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
                            .modifier(OptionalMatchedGeometryEffect(
                                id: "backdrop-pill",
                                namespace: backdropPill,
                                active: !reduceMotion
                            ))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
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
                            .modifier(OptionalMatchedGeometryEffect(
                                id: "pos-pill",
                                namespace: posPill,
                                active: !reduceMotion
                            ))
                    } else {
                        Capsule().fill(SundownPalette.warmWhite.opacity(0.06))
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

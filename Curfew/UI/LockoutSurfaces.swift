import CurfewAtmosphere
import SwiftUI

/// The surface under panels that float over the sky or the desktop: system
/// glass tinted toward night so warm white text reads over any wallpaper,
/// a solid night panel under Reduce Transparency, and an outline under
/// Increase Contrast.
struct NightPanelSurface: ViewModifier {
    var cornerRadius = CurfewRadius.panel
    var glassID: String?
    var glassNamespace: Namespace.ID?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.horizonPalette) private var palette
    @Environment(\.horizonElevation) private var elevation

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fill = HorizonGlassLook.surfaceFill(palette, elevation: elevation)
        Group {
            if reduceTransparency {
                content.background(fill.opacity(0.92), in: shape)
            } else {
                // The glass sits behind the panel rather than around it, so
                // a click still reaches the close-out's text field and gives
                // it keyboard focus.
                content.background {
                    glassBackdrop(shape: shape, fill: fill)
                }
            }
        }
        .overlay {
            if contrast == .increased {
                shape.stroke(HorizonGlassLook.outline, lineWidth: 1)
            }
        }
    }

    @ViewBuilder
    private func glassBackdrop(shape: RoundedRectangle, fill: Color) -> some View {
        if let glassID, let glassNamespace, !reduceMotion {
            Color.clear
                .glassEffect(.regular.tint(fill.opacity(0.38)), in: shape)
                .glassEffectID(glassID, in: glassNamespace)
        } else {
            Color.clear
                .glassEffect(.regular.tint(fill.opacity(0.38)), in: shape)
        }
    }
}

extension View {
    /// Applies the night glass panel surface, optionally linked to a
    /// `GlassEffectContainer` namespace so a triggering button morphs into
    /// the dialog.
    func nightPanel(
        cornerRadius: CGFloat = CurfewRadius.panel,
        glassID: String? = nil,
        glassNamespace: Namespace.ID? = nil
    ) -> some View {
        modifier(NightPanelSurface(
            cornerRadius: cornerRadius, glassID: glassID, glassNamespace: glassNamespace
        ))
    }
}

/// Applies ``NightPanelSurface`` only when the caller owns the panel backdrop.
/// `LockoutScreenView` places the surface outside the panel's `ScrollView` so
/// rounded corners stay intact and Liquid Glass stays behind the content.
struct OptionalNightPanel: ViewModifier {
    var enabled: Bool
    var cornerRadius = CurfewRadius.panel
    var glassID: String?
    var glassNamespace: Namespace.ID?

    func body(content: Content) -> some View {
        if enabled {
            content.nightPanel(
                cornerRadius: cornerRadius, glassID: glassID, glassNamespace: glassNamespace
            )
        } else {
            content
        }
    }
}

/// The lock's secondary control: a quiet Liquid Glass capsule at the bottom
/// edge that stays subordinate to the clock while feeling tactile on hover.
struct QuietLockButton: View {
    let title: String
    let symbol: HorizonSymbol
    var glassID: String?
    var glassNamespace: Namespace.ID?
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.horizonPalette) private var palette
    @Environment(\.horizonElevation) private var elevation

    var body: some View {
        let look = HorizonGlassLook.resolve(
            reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
        )
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                symbol.image
            }
            .sundownFont(.button, size: 13)
            .padding(.horizontal, CurfewSpacing.large)
            .padding(.vertical, CurfewSpacing.small)
        }
        .buttonStyle(.plain)
        .foregroundStyle(SundownPalette.warmWhite.opacity(isHovered ? 1.0 : 0.92))
        .background {
            backdrop(look: look)
        }
        .overlay {
            if contrast != .increased {
                Capsule()
                    .strokeBorder(
                        SundownPalette.warmWhite.opacity(isHovered ? 0.36 : 0.18),
                        lineWidth: 0.75
                    )
            }
        }
        .contentShape(Capsule())
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isHovered
        )
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private func backdrop(look: HorizonGlassLook) -> some View {
        if look.usesSystemGlass {
            if let glassID, let glassNamespace, !reduceMotion {
                Color.clear
                    .horizonGlassBackground(in: Capsule(), look: look, interactive: true)
                    .glassEffectID(glassID, in: glassNamespace)
            } else {
                Color.clear
                    .horizonGlassBackground(in: Capsule(), look: look, interactive: true)
            }
        } else {
            Capsule()
                .fill(HorizonGlassLook.surfaceFill(palette, elevation: elevation).opacity(0.86))
                .overlay {
                    if look.drawsOutline {
                        Capsule().stroke(HorizonGlassLook.outline, lineWidth: 1)
                    }
                }
        }
    }
}

import CurfewAtmosphere
import SwiftUI

extension EnvironmentValues {
    /// Active sky elevation so glass tints and Reduce Transparency fills
    /// harmonize with the current hour instead of stamping midnight navy
    /// onto noon and dawn skies.
    @Entry var horizonElevation: Double = -0.5
}

/// How a glass surface draws for the current accessibility settings. System
/// Liquid Glass by default; Reduce Transparency gives a solid panel; Increase
/// Contrast adds an outline either way.
struct HorizonGlassLook: Equatable {
    let usesSystemGlass: Bool
    let drawsOutline: Bool

    static func resolve(reduceTransparency: Bool, increaseContrast: Bool) -> HorizonGlassLook {
        HorizonGlassLook(usesSystemGlass: !reduceTransparency, drawsOutline: increaseContrast)
    }

    /// The solid stand-in for glass over the sky: the night ramp's second stop,
    /// dark enough for warm white text at any time of day. Sundown's; views
    /// use ``solidFill(_:)`` with the theme's palette.
    static let solidFill = SundownPalette.nightPanel

    /// The solid stand-in for glass in `palette`: its night's second stop.
    static func solidFill(_ palette: HorizonPalette) -> Color {
        let stop = palette.night[1]
        return AtmospherePalette.solidBackground(red: stop.red, green: stop.green, blue: stop.blue)
    }

    /// Opacity of the dark palette-derived tint applied to Liquid Glass
    /// controls so warm-white labels stay legible at rest, over bright dusk
    /// bands, and in inactive windows on macOS 27.2.
    static let glassTintOpacity: Double = 0.64

    /// Darkened palette stop that clears 7:1 AAA contrast against `warmWhite`.
    static func surfaceStop(_ palette: HorizonPalette, elevation: Double) -> HorizonRGB {
        var stop = palette.ramp(0.08, elevation: elevation)
        for _ in 0 ..< 16 {
            if HorizonLegibility.contrast(HorizonLegibility.ink, stop) >= 7.0 {
                break
            }
            stop = HorizonRGB(stop.red * 0.86, stop.green * 0.86, stop.blue * 0.86)
        }
        return stop
    }

    /// Sky-harmonized glass/panel tint sampled from `palette` at `elevation`,
    /// darkened iteratively until `warmWhite` clears 7:1 AAA contrast.
    static func surfaceFill(_ palette: HorizonPalette, elevation: Double) -> Color {
        let stop = surfaceStop(palette, elevation: elevation)
        return AtmospherePalette.solidBackground(red: stop.red, green: stop.green, blue: stop.blue)
    }

    /// Sky-harmonized dark tint for Liquid Glass controls floating over the sky.
    static func glassTint(_ palette: HorizonPalette, elevation: Double) -> Color {
        surfaceFill(palette, elevation: elevation).opacity(glassTintOpacity)
    }

    static let outline = SundownPalette.warmWhite.opacity(0.7)
}

extension View {
    /// Glass behind this view in `shape`, resolved for accessibility. Used by
    /// the Horizon controls; `prominent` tints the glass ember.
    func horizonGlassBackground(
        in shape: some Shape, look: HorizonGlassLook, prominent: Bool = false,
        interactive: Bool = true
    ) -> some View {
        modifier(HorizonGlassBackgroundModifier(
            shape: shape, look: look, prominent: prominent, interactive: interactive
        ))
    }

    /// A glass panel for content that floats over the sky. Solid under Reduce
    /// Transparency, outlined under Increase Contrast.
    func horizonGlassPanel(cornerRadius: CGFloat = CurfewRadius.panel) -> some View {
        horizonGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Non-interactive glass in any shape, resolved from the environment's
    /// accessibility settings.
    func horizonGlass(in shape: some Shape) -> some View {
        modifier(HorizonGlassSurface(shape: shape))
    }
}

private struct HorizonGlassBackgroundModifier<S: Shape>: ViewModifier {
    let shape: S
    let look: HorizonGlassLook
    let prominent: Bool
    let interactive: Bool
    @Environment(\.horizonPalette) private var palette
    @Environment(\.horizonElevation) private var elevation

    func body(content: Content) -> some View {
        let tint = prominent
            ? SundownPalette.emberDeep
            : HorizonGlassLook.glassTint(palette, elevation: elevation)
        Group {
            if look.usesSystemGlass {
                content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
            } else if prominent {
                content.background(SundownPalette.emberDeep, in: shape)
            } else {
                content.background { HorizonSolidPanel(shape: shape) }
            }
        }
        .overlay {
            if look.drawsOutline {
                shape.stroke(HorizonGlassLook.outline, lineWidth: 1)
            }
        }
        .foregroundStyle(SundownPalette.warmWhite)
        .environment(\.colorScheme, .dark)
    }
}

/// The solid panel under Reduce Transparency, harmonized to the active sky.
private struct HorizonSolidPanel<S: Shape>: View {
    let shape: S
    @Environment(\.horizonPalette) private var palette
    @Environment(\.horizonElevation) private var elevation

    var body: some View {
        shape.fill(HorizonGlassLook.surfaceFill(palette, elevation: elevation))
    }
}

private struct HorizonGlassSurface<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.horizonGlassBackground(
            in: shape,
            look: HorizonGlassLook.resolve(
                reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
            ),
            interactive: false
        )
    }
}

/// The system glass button styles, with Curfew's type and the defined
/// Reduce Transparency and Increase Contrast behaviour. Floating buttons are
/// capsules. Uses `.glassEffect` behind a `.plain` button with an explicit
/// inner warm-white foreground because `.buttonStyle(.glass)` and
/// `.buttonStyle(.glassProminent)` dim labels to low-contrast grey whenever a
/// window is inactive on macOS 27.2.
struct HorizonGlassButtonStyle: PrimitiveButtonStyle {
    var prominent = false
    /// The menu card's smaller control.
    var compact = false
    @Environment(\.horizonPalette) private var palette
    @Environment(\.horizonElevation) private var elevation
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let look = HorizonGlassLook.resolve(
            reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
        )
        let glassTint = HorizonGlassLook.glassTint(palette, elevation: elevation)
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label
                .sundownFont(.button, size: compact ? 13 : 15)
                .foregroundStyle(SundownPalette.warmWhite)
                .padding(.horizontal, compact ? CurfewSpacing.medium : CurfewSpacing.large)
                .padding(.vertical, compact ? 6 : CurfewSpacing.small)
        }
        .buttonStyle(.plain)
        .background {
            if look.usesSystemGlass {
                if prominent {
                    Capsule()
                        .fill(CurfewTheme.accentFill.opacity(0.88))
                        .glassEffect(.regular.interactive(true), in: Capsule())
                } else {
                    Color.clear
                        .glassEffect(.regular.tint(glassTint).interactive(true), in: Capsule())
                }
            } else {
                Capsule().fill(
                    prominent ? CurfewTheme.accentFill : HorizonGlassLook.solidFill(palette)
                )
            }
        }
        .overlay {
            if look.drawsOutline {
                Capsule().stroke(HorizonGlassLook.outline, lineWidth: 1)
            } else {
                Capsule().strokeBorder(SundownPalette.warmWhite.opacity(0.22), lineWidth: 0.75)
            }
        }
        .contentShape(Capsule())
        .environment(\.colorScheme, .dark)
    }
}

extension PrimitiveButtonStyle where Self == HorizonGlassButtonStyle {
    /// A glass capsule floating over the sky.
    static var horizonGlass: HorizonGlassButtonStyle {
        HorizonGlassButtonStyle()
    }

    /// The one primary glass action, tinted ember.
    static var horizonGlassProminent: HorizonGlassButtonStyle {
        HorizonGlassButtonStyle(prominent: true)
    }

    /// The primary glass action at the menu card's size.
    static var horizonGlassProminentCompact: HorizonGlassButtonStyle {
        HorizonGlassButtonStyle(prominent: true, compact: true)
    }
}

import CurfewAtmosphere
import SwiftUI

/// Sidebar icons sit on small coloured tiles, the way System Settings does it.
/// The colours are stops from the Sundown sky, so Settings carries the same
/// dusk, night and dawn as the rest of Curfew without decorating its rows.
extension SettingsSection {
    var tileTint: Color {
        let sky = HorizonPalette.standard
        return switch self {
        case .general: CurfewTheme.accentFill
        case .enforcement: Self.color(sky.dusk[3])
        case .restScreen: Self.color(sky.night[3])
        case .sunrise: SundownPalette.Tile.sunrise
        case .commitments: Self.color(sky.lastHour[0])
        case .presence: Self.color(sky.lastHour[1])
        case .shutdown: Self.color(sky.dusk[2])
        case .protectedWork: Self.color(sky.day[1])
        case .workBlocks: Self.color(sky.dusk[1])
        case .account: Self.color(sky.day[0])
        case .integrations: Self.color(sky.lastHour[2])
        case .advanced, .about: SundownPalette.Tile.neutral
        }
    }

    private static func color(_ rgb: HorizonRGB) -> Color {
        SundownPalette.sky(rgb)
    }
}

/// A white SF Symbol on a rounded square of one colour or a short gradient.
struct SettingsTile: View {
    let systemImage: String
    let fill: AnyShapeStyle
    var size: CGFloat = 22

    init(systemImage: String, tint: Color, size: CGFloat = 22) {
        self.systemImage = systemImage
        self.fill = AnyShapeStyle(tint.gradient)
        self.size = size
    }

    init(systemImage: String, gradient: LinearGradient, size: CGFloat) {
        self.systemImage = systemImage
        self.fill = AnyShapeStyle(gradient)
        self.size = size
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(fill)
            .frame(width: size, height: size)
            .overlay {
                // A fixed glyph box keeps wide and tall symbols on one optical
                // size and baseline, the way System Settings draws its rows.
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.55, weight: .medium))
                    .foregroundStyle(.white)
                    .symbolRenderingMode(.monochrome)
                    .frame(width: size * 0.7, height: size * 0.7)
            }
            .accessibilityHidden(true)
    }
}

/// The line at the top of Protection: one tile and one sentence that say
/// whether this Mac is ready for curfew. A night sky when it is, dusk when the
/// person still has something to do.
struct ProtectionVerdictCard: View {
    let verdict: ProtectionPage.Verdict
    /// Set when setup is finished: the way back into the walkthrough.
    var reviewSetup: (() -> Void)?

    private var gradient: LinearGradient {
        let sky = HorizonPalette.standard
        let stops = verdict.isSettled
            ? [sky.night[4], sky.night[2]]
            : [sky.dusk[3], sky.dusk[1]]
        return LinearGradient(
            colors: stops.map(SundownPalette.sky),
            startPoint: .bottom, endPoint: .top
        )
    }

    var body: some View {
        Section {
            HStack(spacing: CurfewSpacing.medium) {
                SettingsTile(
                    systemImage: verdict.isSettled
                        ? "moon.stars.fill" : "exclamationmark.shield.fill",
                    gradient: gradient, size: 40
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(verdict.title)
                        .font(CurfewTypography.title(15))
                        .foregroundStyle(CurfewTheme.ink)
                    Text(verdict.detail)
                        .font(CurfewTypography.body(12))
                        .foregroundStyle(CurfewTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("protection-verdict")
                if let reviewSetup {
                    Button("Review setup…", action: reviewSetup)
                        .buttonStyle(CurfewSecondaryButtonStyle(size: SettingsActionRow.buttonSize))
                }
            }
            .padding(.vertical, CurfewSpacing.xSmall)
            // Without this the Form folds the row into one element and the
            // review button disappears from VoiceOver.
            .accessibilityElement(children: .contain)
        }
    }
}

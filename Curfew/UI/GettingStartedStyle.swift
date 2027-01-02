import CurfewAtmosphere
import SwiftUI

/// Sizes and spacing for setup. The radii and spacing steps follow the launch
/// spec (8 for controls, 20 for panels, capsule for floating buttons; spacing
/// 4, 8, 12, 16, 24, 40, 64).
enum GettingStartedLayout {
    static let controlRadius: CGFloat = 8
    static let panelRadius: CGFloat = 20
    /// Round ends made of plain arcs. The default, continuous ends leave a
    /// short upright line at each side when their edge is stroked.
    static let buttonShape = Capsule(style: .circular)
    static let spacing4: CGFloat = 4
    static let spacing8: CGFloat = 8
    static let spacing12: CGFloat = 12
    static let spacing16: CGFloat = 16
    static let spacing24: CGFloat = 24
    static let spacing40: CGFloat = 40

    /// The smallest frame every screen fits in at the default text size.
    static let contentMinimum = CGSize(width: 820, height: 600)
    /// A roomy modern setup window, matching the main workspace proportions.
    static let windowSize = CGSize(width: 920, height: 660)
}

/// Colours setup uses over the sky.
enum GettingStartedPalette {
    /// The floating drag panel and the lock preview sit over other apps, so
    /// they keep the night palette in both appearances.
    static let panelSurface = Color.black.opacity(0.88)
    static let panelText = AtmospherePalette.warmWhite

    /// Warm white, the one ink over setup's sky.
    static let ink = AtmospherePalette.warmWhite
    /// The same ink for text that matters less, at the strength
    /// `SetupSkyContrastTests` checks.
    static let quietInk = ink.opacity(SetupSky.quietOpacity)
    /// The primary button's fill, dark enough for its own label
    /// (`SetupSkyContrastTests` checks the same value, `SetupSky.primaryFill`).
    static let primaryFill = SundownPalette.emberDeep
}

/// Sizes for one setup window. The whole layout is drawn for a window of
/// ``GettingStartedLayout/windowSize`` and scales with whichever side is
/// tighter, so nothing outgrows its place in a wide or a tall one.
struct SetupMetrics: Equatable {
    /// Window points for each point of the design.
    var unit: CGFloat
    /// The opening's heading.
    var opening: CGFloat
    var headline: CGFloat
    var body: CGFloat
    var small: CGFloat
    var button: CGFloat

    static func window(_ size: CGSize) -> SetupMetrics {
        let design = GettingStartedLayout.windowSize
        let unit = min(size.width / design.width, size.height / design.height)
        return SetupMetrics(
            unit: unit,
            opening: 44 * unit,
            headline: 34 * unit,
            body: max(14, 15 * unit),
            small: max(12, 14 * unit),
            button: max(14, 15 * unit)
        )
    }
}

extension EnvironmentValues {
    @Entry var setupMetrics = SetupMetrics.window(GettingStartedLayout.windowSize)
}

/// A screen leaving: quickly up and out of focus.
private struct SetupLeave: ViewModifier {
    var isLeaving: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isLeaving ? 0 : 1)
            .offset(y: isLeaving ? -12 : 0)
            .blur(radius: isLeaving ? 5 : 0)
    }
}

/// A screen arriving: up from below, into focus.
private struct SetupRise: ViewModifier {
    var isBelow: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isBelow ? 0 : 1)
            .offset(y: isBelow ? 14 : 0)
            .blur(radius: isBelow ? 6 : 0)
    }
}

extension AnyTransition {
    /// Something arriving in one of the scaffold's places: the old content
    /// leaves at once, the new rises in after `delay`.
    static func setupArrival(delay: Double, animates: Bool) -> AnyTransition {
        guard animates else { return .opacity }
        return .asymmetric(
            insertion: .modifier(
                active: SetupRise(isBelow: true), identity: SetupRise(isBelow: false)
            )
            .animation(
                CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)
                    .delay(delay)
            ),
            removal: .modifier(
                active: SetupLeave(isLeaving: true), identity: SetupLeave(isLeaving: false)
            )
            .animation(CurfewMotion.animation(.microFeedback, reduceMotion: !animates))
        )
    }
}

/// The sky and the ground behind every setup screen, drawn from the story. It
/// is always the standard palette: the contrast of setup's text is proven
/// against it.
struct SetupSkyBackdrop: View {
    var story: SetupSkyStory
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { context in
            let moon = story.moon(at: context.date)
            let frame = SetupSky.frame(
                at: story.minute(at: context.date), moon: moon,
                moonDate: context.date
            )
            GeometryReader { proxy in
                // The moon and the stars leave the week's part of the sky together.
                HorizonSkyView(frame: frame, isDayRunning: true) { size in
                    SetupSky.weekHush(
                        strength: 1 - moon, aspect: size.width / max(size.height, 1)
                    )
                }
                .frame(
                    width: proxy.size.width, height: proxy.size.height * SetupSky.heightScale
                )
                // The sky's own ground carries on to the bottom of the window.
                Rectangle()
                    .fill(SundownPalette.sky(
                        HorizonPalette.standard.ground(elevation: frame.elevation)
                    ))
                    .padding(.top, proxy.size.height * SetupSky.horizon)
            }
        }
        .environment(\.horizonPalette, .standard)
        .accessibilityHidden(true)
    }
}

/// The one primary action on a screen: an ember capsule.
struct GettingStartedPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .sundownFont(.button, size: metrics.button)
            .padding(.horizontal, GettingStartedLayout.spacing24)
            .frame(minHeight: 44)
            .foregroundStyle(GettingStartedPalette.ink)
            .background(GettingStartedPalette.primaryFill, in: GettingStartedLayout.buttonShape)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
            .contentShape(GettingStartedLayout.buttonShape)
    }
}

/// Every other action: a capsule of darkened sky with a fine edge. The fill
/// only ever darkens what is behind the label, so the label keeps the contrast
/// the sky already gives it.
struct GettingStartedSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .sundownFont(.button, size: compact ? metrics.small : metrics.button)
            .padding(
                .horizontal,
                compact ? GettingStartedLayout.spacing12 : GettingStartedLayout.spacing24
            )
            .frame(minHeight: compact ? 30 : 44)
            .foregroundStyle(GettingStartedPalette.ink)
            .background(
                .black.opacity(configuration.isPressed ? 0.42 : 0.26),
                in: GettingStartedLayout.buttonShape
            )
            .overlay(GettingStartedLayout.buttonShape.strokeBorder(
                GettingStartedPalette.ink.opacity(0.32),
                lineWidth: 1
            ))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
            .contentShape(GettingStartedLayout.buttonShape)
    }
}

/// A chip: a toggle drawn as a small rounded control.
struct GettingStartedChipStyle: ToggleStyle {
    @Environment(\.setupMetrics) private var metrics

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: GettingStartedLayout.controlRadius)
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .sundownFont(.button, size: metrics.small)
                .lineLimit(1)
                .frame(minWidth: 40, minHeight: 34)
                .foregroundStyle(
                    configuration.isOn ? SundownPalette.nightSky : GettingStartedPalette.ink
                )
                .background(configuration.isOn ? GettingStartedPalette.ink : .clear, in: shape)
                .overlay(shape.strokeBorder(
                    GettingStartedPalette.ink.opacity(configuration.isOn ? 0 : 0.55),
                    lineWidth: 1.5
                ))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A switch whose track shows on setup's ground in every window. The system's
/// fades to the ground's own color once another app is in front, and then on and
/// off look the same.
struct SetupSwitchStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)) {
                configuration.isOn.toggle()
            }
        } label: {
            Capsule()
                .fill(
                    configuration.isOn
                        ? GettingStartedPalette.primaryFill : GettingStartedPalette.ink
                        .opacity(0.22)
                )
                .frame(width: 44, height: 24)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(GettingStartedPalette.ink).padding(2)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

/// Back: a round button in the corner across from the main one.
struct GettingStartedBackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .sundownFont(.button, size: 15)
            .frame(width: 44, height: 44)
            .foregroundStyle(GettingStartedPalette.ink)
            .background(
                GettingStartedPalette.ink.opacity(configuration.isPressed ? 0.2 : 0), in: Circle()
            )
            .overlay(Circle().strokeBorder(GettingStartedPalette.ink.opacity(0.55), lineWidth: 1.5))
            .contentShape(Circle())
    }
}

/// A row's or screen's live state, in words with a symbol so colour is never
/// the signal.
struct GettingStartedStatus: View {
    let text: String
    let done: Bool
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        Label {
            Text(text)
        } icon: {
            if done {
                Image(systemName: "checkmark")
            }
        }
        .sundownFont(.button, size: metrics.small)
        .foregroundStyle(GettingStartedPalette.ink)
    }
}

extension View {
    /// A screen's heading.
    func setupHeadline(size: CGFloat) -> some View {
        sundownFont(.headline, size: size)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    /// A sentence beside a heading.
    func setupBody(_ size: CGFloat) -> some View {
        sundownFont(.body, size: size)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
